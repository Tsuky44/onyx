@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/push_offer.dart';
import 'package:onyx/services/notifications/onyx_notifications.dart';
import 'package:onyx/services/push/live_downloads.dart';

/// Ce que le module natif des notifications instantanées partage avec le Dart
/// (ADR 2026-12-24). Rien ne casse un build quand ça diverge : Android jette
/// en silence un message dont le canal ou l'icône n'existe pas, et l'iPhone
/// n'affiche plus que le texte neutre du relais.
void main() {
  group('Android', _android);
  group('iPhone', _iphone);

  // Sans lui, un téléphone déconnecté perdrait ses clés, ou montrerait encore
  // les films de qui l'a quitté.
  test('les deux savent garder un compte déconnecté pour un mot de passe', () {
    const android = '../packages/onyx_push/android/src/main/kotlin/com/'
        'projectplayer/onyx_push';
    const iphone = '../packages/onyx_push/ios/onyx_push/Sources/onyx_push';
    for (final (file, needle) in [
      ('$android/OnyxPushPlugin.kt', '"signOut" ->'),
      ('$android/Notice.kt', 'KIND_PASSWORD_RESET = "password_reset"'),
      ('$iphone/OnyxPushPlugin.swift', 'case "signOut":'),
      ('$iphone/PushNotice.swift', 'passwordReset = "password_reset"'),
      (
        '../server/push/subscriptions.go',
        'KindPasswordReset Kind = "password_reset"'
      ),
    ]) {
      expect(File(file).readAsStringSync(), contains(needle), reason: file);
    }
  });
}

Map<String, dynamic> _message() =>
    jsonDecode(File('../contract/push_message.json').readAsStringSync())
        as Map<String, dynamic>;

/// Ce que `OnyxPush.takeTap` lit de la notification touchée.
Iterable<String> _tapKeys() {
  final bridge =
      File('../packages/onyx_push/lib/onyx_push.dart').readAsStringSync();
  final take = bridge.substring(bridge.indexOf('Future<PushTap?> takeTap'));
  final keys = RegExp(r"(?:text\(|raw\[)'(\w+)'")
      .allMatches(take.substring(0, take.indexOf('\n  }')))
      .map((match) => match.group(1)!)
      .toSet();
  expect(keys, hasLength(8));
  return keys;
}

void _android() {
  const native = '../packages/onyx_push/android/src/main';
  final notifier = File('$native/kotlin/com/projectplayer/onyx_push/'
          'PushNotifier.kt')
      .readAsStringSync();

  test('les canaux sont ceux que l’app crée', () {
    expect(
        notifier,
        contains('CHANNEL_NEW_REQUESTS = '
            '"${OnyxNotifications.requestsChannelId}"'));
    expect(
        notifier,
        contains('CHANNEL_MY_REQUESTS = '
            '"${OnyxNotifications.myRequestsChannelId}"'));
    expect(
        notifier,
        contains('CHANNEL_TONIGHT = '
            '"${OnyxNotifications.tonightChannelId}"'));
    for (final (name, id) in [
      ('TOGETHER', OnyxNotifications.togetherChannelId),
      ('ACCOUNT', OnyxNotifications.accountChannelId),
      ('FAMILY', OnyxNotifications.familyChannelId),
      ('PROGRESS', OnyxNotifications.progressChannelId),
    ]) {
      expect(notifier, contains('CHANNEL_$name = "$id"'));
    }
    // Tous ceux que le natif emploie existent : un message sur un canal
    // inconnu disparaît sans un mot.
    final created = {
      for (final (id, _, _) in OnyxNotifications.pushChannels()) id,
      OnyxNotifications.progressChannelId,
    };
    for (final used in RegExp(r'CHANNEL_\w+ = "(\w+)"').allMatches(notifier)) {
      expect(created, contains(used.group(1)));
    }
  });

  test('l’idée du soir a son canal des deux côtés', () {
    final notice = File('$native/kotlin/com/projectplayer/onyx_push/Notice.kt')
        .readAsStringSync();
    expect(notice, contains('KIND_TONIGHT = "${PushOffer.tonightIdea}"'));
  });

  test('le téléchargement porte le nom que le serveur lui donne', () {
    final kind = RegExp(r'KIND_PROGRESS = "(\w+)"')
        .firstMatch(File('$native/kotlin/com/projectplayer/onyx_push/Notice.kt')
            .readAsStringSync())!
        .group(1)!;
    expect(File('../server/notify/catalog.go').readAsStringSync(),
        matches(RegExp('RequestProgress\\s+Kind = "$kind"')));
  });

  // Android rend celle de `setProgress` repliée comme dépliée : une seconde,
  // dessinée dans l'image, faisait doublon.
  test('un téléchargement n’a qu’une barre, celle d’Android', () {
    final card =
        File('$native/kotlin/com/projectplayer/onyx_push/NoticeCard.kt')
            .readAsStringSync();
    expect(notifier, contains('setProgress('));
    expect(card, isNot(contains('drawProgress')));
  });

  test('l’icône est celle que le build release garde', () {
    final icon =
        RegExp(r'SMALL_ICON = "(\w+)"').firstMatch(notifier)!.group(1)!;
    expect(File('android/app/src/main/res/raw/keep.xml').readAsStringSync(),
        contains('@drawable/$icon'));
  });

  test('le natif lit chaque champ du message que le serveur écrit', () {
    final notice = File('$native/kotlin/com/projectplayer/onyx_push/Notice.kt')
        .readAsStringSync();
    for (final field in _message().keys.where((key) => key != 'v')) {
      expect(notice, contains('"$field"'));
    }
  });

  test('une notification touchée rend les clés que l’app lit', () {
    final tap = File('$native/kotlin/com/projectplayer/onyx_push/PushTap.kt')
        .readAsStringSync();
    for (final key in _tapKeys()) {
      expect(tap, contains('"$key" to'));
    }
  });

  // Un champ de travers, et la barre retombe à un palier toutes les vingt
  // secondes sans que rien ne le dise.
  test('le serveur sait qu’Android suit chaque pourcentage', () {
    expect(File('../server/handlers/push.go').readAsStringSync(),
        contains('`json:"live_progress"`'));
    expect(File('lib/services/api/push.dart').readAsStringSync(),
        contains("'live_progress': liveProgress"));
    expect(File('lib/services/push/push_notifications.dart').readAsStringSync(),
        contains('liveProgress: AppPlatform.isAndroid'));
    expect(notifier, contains('if (wasSwept('));
  });

  // Sans ce nom, deux comptes d'un téléphone annoncent chacun la même demande.
  test('le serveur sait quels comptes partagent un téléphone', () {
    expect(File('../server/handlers/push.go').readAsStringSync(),
        contains('`json:"phone"`'));
    expect(File('lib/services/api/push.dart').readAsStringSync(),
        contains("'phone': phone"));
    expect(File('lib/services/push/push_notifications.dart').readAsStringSync(),
        contains('phone: address.phone'));
    expect(File('../packages/onyx_push/lib/onyx_push.dart').readAsStringSync(),
        contains("raw['phone']"));
    expect(
        File('$native/kotlin/com/projectplayer/onyx_push/OnyxPushPlugin.kt')
            .readAsStringSync(),
        contains('"phone" to'));
    expect(
        File('../packages/onyx_push/ios/onyx_push/Sources/onyx_push/OnyxPushPlugin.swift')
            .readAsStringSync(),
        contains('address["phone"]'));
  });

  test('Android sait à qui remettre les messages', () {
    expect(File('$native/AndroidManifest.xml').readAsStringSync(),
        contains('org.unifiedpush.android.connector.PUSH_EVENT'));
  });
}

void _iphone() {
  const shared = '../packages/onyx_push/ios/onyx_push/Sources/onyx_push';
  final info = File('ios/Runner/Info.plist').readAsStringSync();
  final extensionInfo =
      File('ios/NotificationService/Info.plist').readAsStringSync();

  String? value(String plist, String key) =>
      RegExp('<key>$key</key>\\s*<string>([^<]*)</string>')
          .firstMatch(plist)
          ?.group(1);

  test('l’app, le serveur et le relais disent la même adresse', () {
    final relay = Uri.parse(value(info, 'OnyxPushRelay')!);
    expect(relay.scheme, 'https');
    expect(File('../server/push/subscriptions.go').readAsStringSync(),
        contains('RelayHost = "${relay.host}"'));
    expect(File('../relay/wrangler.jsonc').readAsStringSync(),
        contains('"pattern": "${relay.host}"'));
  });

  test('l’extension lit chaque champ du message que le serveur écrit', () {
    final notice = File('$shared/PushNotice.swift').readAsStringSync();
    for (final field in _message().keys.where((key) => key != 'v')) {
      expect(notice, contains('= "$field"'));
    }
  });

  test('une notification touchée rend les clés que l’app lit', () {
    final plugin = File('$shared/OnyxPushPlugin.swift').readAsStringSync();
    for (final key in _tapKeys()) {
      expect(plugin, anyOf(contains('"$key": '), contains('tap["$key"]')));
    }
  });

  test('la carte de l’appui long s’ouvre pour nos notifications', () {
    final category = RegExp(r'static let category = "(\w+)"')
        .firstMatch(File('$shared/PushNotice.swift').readAsStringSync())!
        .group(1)!;
    expect(
        value(File('ios/NoticeContent/Info.plist').readAsStringSync(),
            'UNNotificationExtensionCategory'),
        category);
    expect(File('../relay/src/apns.ts').readAsStringSync(),
        contains('category: "$category"'));
  });

  test('la catégorie de l’appui long est déclarée dès le lancement', () {
    // Déclarée par la seule extension, elle arrivait parfois après la
    // notification, qu'iOS montrait alors sans notre carte.
    for (final file in [
      '$shared/OnyxPushPlugin.swift',
      'ios/NotificationService/NotificationService.swift',
    ]) {
      expect(File(file).readAsStringSync(),
          contains('await PushCategory.register()'));
    }
  });

  test('les deux extensions gardent l’affiche, et la même', () {
    // Retéléchargée à chaque étape, elle manquait à une sur deux.
    for (final file in [
      'ios/NotificationService/NotificationService.swift',
      'ios/NoticeContent/NoticeContentController.swift',
    ]) {
      expect(File(file).readAsStringSync(), contains('PushPoster.load(url)'));
    }
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    expect(
        '/* PushPoster.swift in Sources */,'.allMatches(project), hasLength(2));
    // L'image du parcours est jointe en premier : la carte prend l'affiche.
    expect(
        File('ios/NotificationService/NotificationService.swift')
            .readAsStringSync(),
        contains('attachment("poster", poster'));
    expect(
        File('ios/NoticeContent/NoticeContentController.swift')
            .readAsStringSync(),
        contains(r'$0.identifier == "poster"'));
  });

  test('une étape met la notification à jour sans la retirer', () {
    expect(File('../relay/src/apns.ts').readAsStringSync(),
        contains('"apns-collapse-id": options.replaces'));
    expect(
        File('ios/NotificationService/NotificationService.swift')
            .readAsStringSync(),
        contains('keeping: request.identifier'));
  });

  test('l’extension de l’appui long garde son lien vers UserNotificationsUI',
      () {
    // Swift ne le garde pas seul : sans lui, iOS arrête l'extension au
    // lancement et l'appui long ne montre qu'un cadre noir.
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    final settings = RegExp(r'buildSettings = \{(.*?)\n\t\t\t\};', dotAll: true)
        .allMatches(project)
        .map((m) => m.group(1)!)
        .where((s) => s.contains('INFOPLIST_FILE = NoticeContent/Info.plist;'));
    expect(settings, hasLength(3));
    for (final configuration in settings) {
      expect(configuration,
          matches(RegExp(r'"-framework",\s*UserNotificationsUI,')));
    }
  });

  test('l’activité en direct lit l’état que le relais laisse passer', () {
    final activity = File('$shared/OnyxLiveActivity.swift').readAsStringSync();
    final relay = File('../relay/src/apns.ts').readAsStringSync();
    final state = File('../server/push/live.go').readAsStringSync();
    for (final field in ['progress', 'step', 'eta']) {
      expect(activity, contains('var $field: '));
      expect(relay, contains('$field: value.$field'));
    }
    final items = File('../server/push/live_board.go').readAsStringSync();
    for (final field in ['id', 'progress', 'step', 'eta', 'card']) {
      expect(items, matches(RegExp('json:"$field[,"]')));
      expect(activity, contains('var $field: '));
    }
    for (final field in ['items', 'more']) {
      expect(state, matches(RegExp('json:"$field[,"]')));
      expect(activity, contains('var $field: '));
      expect(relay, contains('$field?: '));
    }
    final server = File('../server/handlers/notices.go').readAsStringSync();
    for (final step in ['download', 'stalled', 'import', 'ready', 'failed']) {
      expect(server, contains('"$step"'));
      expect(activity, contains('`$step`'));
    }
    expect(info, contains('<key>NSSupportsLiveActivities</key>'));
  });

  test('le serveur lance une activité que l’extension sait ouvrir', () {
    final relay = File('../relay/src/apns.ts').readAsStringSync();
    final card = File('$shared/PushLiveCard.swift').readAsStringSync();
    final server = File('../server/push/live_start.go').readAsStringSync();
    // Un nom ou un champ de travers, et iOS jette le lancement sans rien dire.
    expect(relay, contains('"attributes-type": "OnyxLiveActivity"'));
    expect(relay, contains('attributes: { sealed: { s: '));
    expect(File('$shared/OnyxLiveActivity.swift').readAsStringSync(),
        contains('var sealed: SealedLiveCard?'));
    for (final field in [
      'thread',
      'title',
      'poster_path',
      'backdrop_path',
      'steps',
      'code',
    ]) {
      expect(server, matches(RegExp('json:"$field[,"]')));
      expect(card, contains('let $field: '));
    }
    // iOS réveille l'app sans moteur Flutter : le guet part du natif, et la
    // réponse va à une route sans session.
    expect(File('ios/Runner/AppDelegate.swift').readAsStringSync(),
        contains('OnyxPushPlugin.watchLiveActivities()'));
    expect(File('$shared/LiveActivities.swift').readAsStringSync(),
        contains('"api/push/live"'));
    expect(File('../server/notice_routes.go').readAsStringSync(),
        contains('router.POST("/api/push/live"'));
  });

  test('l’extension qui dessine ouvre les titres sans le trousseau', () {
    // iOS le lui refuse pendant qu'elle dessine : la carte n'affichait que
    // « Onyx ». Tout passe par un dossier commun, app signée avec son groupe.
    final group = value(info, 'OnyxAppGroup')!;
    expect(group, startsWith('group.'));
    for (final target in ['Runner', 'NotificationService', 'OnyxLive']) {
      expect(
          value(File('ios/$target/Info.plist').readAsStringSync(),
              'OnyxAppGroup'),
          group);
      expect(File('ios/$target/$target.entitlements').readAsStringSync(),
          contains('<string>$group</string>'));
    }
    for (final file in ['OnyxLiveWidget', 'LiveCardView']) {
      expect(File('ios/OnyxLive/$file.swift').readAsStringSync(),
          isNot(contains('PushKeychain')));
    }
    // Les deux tirent la même clé et le même nom de l'abonnement.
    final shelf = File('$shared/LiveShelf.swift').readAsStringSync();
    final board = File('../server/push/live_board.go').readAsStringSync();
    final title = File('../server/push/live_title.go').readAsStringSync();
    expect(shelf, contains('derived("live:" + request'));
    expect(board, contains('[]byte("live:" + thread)'));
    expect(shelf, contains('derived("live card"'));
    expect(title, contains('[]byte("live card")'));
    // Les mots de l'app et ceux de secours ont les mêmes noms.
    final widget = File('ios/OnyxLive/OnyxLiveWidget.swift').readAsStringSync();
    for (final word in LiveDownloads.words().keys) {
      expect('"$word": '.allMatches(widget), hasLength(2), reason: word);
    }
    expect(
        File('ios/OnyxLive/OnyxLive.entitlements').readAsStringSync(),
        File('ios/NotificationService/NotificationService.entitlements')
            .readAsStringSync());
  });

  test('l’extension lit ce que le relais ajoute', () {
    final notice = File('$shared/PushAnnouncement.swift').readAsStringSync();
    final relay = File('../relay/src/apns.ts').readAsStringSync();
    for (final name in ['subscription', 'message']) {
      final field =
          RegExp('${name}Field = "(\\w+)"').firstMatch(notice)!.group(1)!;
      expect(relay, matches(RegExp('\\b$field: ')));
    }
  });

  test('l’app et l’extension partagent un trousseau', () {
    final group = value(info, 'OnyxPushKeychainGroup')!;
    expect(value(extensionInfo, 'OnyxPushKeychainGroup'), group);
    final entitled =
        group.replaceFirst(r'$(DEVELOPMENT_TEAM).', r'$(AppIdentifierPrefix)');
    final app = File('ios/Runner/Runner.entitlements').readAsStringSync();
    expect(
        File('ios/NotificationService/NotificationService.entitlements')
            .readAsStringSync(),
        contains('<string>$entitled</string>'));
    expect(app, contains('<string>$entitled</string>'));
    // Le premier groupe est celui où flutter_secure_storage range les
    // sessions : un autre en tête déconnecterait tout le monde.
    expect(
        RegExp(r'<key>keychain-access-groups</key>\s*<array>\s*'
                r'<string>([^<]*)</string>')
            .firstMatch(app)!
            .group(1),
        r'$(AppIdentifierPrefix)com.tsuky.onyx');
    expect(app, contains('<key>aps-environment</key>'));
  });

  test('Xcode construit l’extension avec tout ce qu’elle utilise', () {
    final project =
        File('ios/Runner.xcodeproj/project.pbxproj').readAsStringSync();
    for (final name in [
      'PushKeys',
      'PushStore',
      'PushNotice',
      'PushAnnouncement',
      'PushKeychain',
      'PushCategory',
      'NotificationService',
      'NoticeContentController',
      'NoticeCard',
      'OnyxLiveWidget',
      'OnyxLiveActivity',
      'LiveCardView',
      'LivePictures',
      'NoticePicture',
    ]) {
      expect(project, contains('/* $name.swift in Sources */,'));
    }
    // Compilés aussi par OnyxLive, qui dessine la carte.
    for (final (name, targets) in [
      ('LiveShelf', 2),
      ('PushLiveCard', 2),
      ('PushKeys', 2),
      ('PushStore', 2),
      ('PushKeychain', 2),
      ('PushNotice', 3),
    ]) {
      expect('/* $name.swift in Sources */,'.allMatches(project),
          hasLength(targets));
    }
    for (final target in ['Runner', 'NotificationService', 'OnyxLive']) {
      expect(
          'CODE_SIGN_ENTITLEMENTS = $target/$target.entitlements;'
              .allMatches(project),
          hasLength(3));
    }
    final signing =
        File('../scripts/ci/embed-ios-entitlements.sh').readAsStringSync();
    for (final name in ['NotificationService', 'NoticeContent', 'OnyxLive']) {
      expect(project,
          contains('/* $name.appex in Embed Foundation Extensions */,'));
      // Une extension oubliée à la signature fait refuser l'app entière.
      expect(signing, contains(name));
    }
  });

  test('les textes neutres du relais existent dans les deux langues', () {
    final keys = RegExp(r'"loc-key": "(\w+)"')
        .allMatches(File('../relay/src/apns.ts').readAsStringSync())
        .map((match) => match.group(1)!)
        .toSet();
    expect(keys, hasLength(7));
    for (final language in ['fr', 'en']) {
      final strings = File('ios/Runner/$language.lproj/Localizable.strings')
          .readAsStringSync();
      for (final key in keys) {
        expect(strings, matches(RegExp('"$key" = ".+";')));
      }
    }
  });

  test('la release inscrit les droits avant l’envoi', () {
    final release = File('../.github/workflows/release.yml').readAsStringSync();
    final entitled = release.indexOf('scripts/ci/embed-ios-entitlements.sh');
    expect(entitled, greaterThan(0));
    expect(
        entitled,
        lessThan(release.indexOf(
            'testflight-upload.sh app/build/ios/archive/Runner.xcarchive')));
  });
}
