@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/push_offer.dart';
import 'package:onyx/services/notifications/onyx_notifications.dart';

/// Ce que le module natif des notifications instantanées partage avec le Dart
/// (ADR 2026-12-24). Rien ne casse un build quand ça diverge : Android jette
/// en silence un message dont le canal ou l'icône n'existe pas, et l'iPhone
/// n'affiche plus que le texte neutre du relais.
void main() {
  group('Android', _android);
  group('iPhone', _iphone);
}

Map<String, dynamic> _message() =>
    jsonDecode(File('../contract/push_message.json').readAsStringSync())
        as Map<String, dynamic>;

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
  });

  test('l’idée du soir a son canal des deux côtés', () {
    final notice = File('$native/kotlin/com/projectplayer/onyx_push/Notice.kt')
        .readAsStringSync();
    expect(notice, contains('KIND_TONIGHT = "${PushOffer.tonightIdea}"'));
  });

  test('l’icône est celle que le build release garde', () {
    final icon =
        RegExp(r'SMALL_ICON = "(\w+)"').firstMatch(notifier)!.group(1)!;
    expect(File('android/app/src/main/res/raw/keep.xml').readAsStringSync(),
        contains('@drawable/$icon'));
  });

  test('le natif lit chaque champ du message que le serveur écrit', () {
    final service = File('$native/kotlin/com/projectplayer/onyx_push/'
            'OnyxPushService.kt')
        .readAsStringSync();
    for (final field in _message().keys.where((key) => key != 'v')) {
      expect(service, contains('"$field"'));
    }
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

  test('l’extension lit ce que le relais ajoute', () {
    final notice = File('$shared/PushNotice.swift').readAsStringSync();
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
        RegExp(r'<array>\s*<string>([^<]*)</string>').firstMatch(app)!.group(1),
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
      'PushKeychain',
      'NotificationService',
    ]) {
      expect(project, contains('/* $name.swift in Sources */,'));
    }
    for (final target in ['Runner', 'NotificationService']) {
      expect(
          'CODE_SIGN_ENTITLEMENTS = $target/$target.entitlements;'
              .allMatches(project),
          hasLength(3));
    }
    expect(project,
        contains('NotificationService.appex in Embed Foundation Extensions'));
  });

  test('le texte neutre du relais existe dans les deux langues', () {
    final key = RegExp(r'"loc-key": "(\w+)"')
        .firstMatch(File('../relay/src/apns.ts').readAsStringSync())!
        .group(1)!;
    for (final language in ['fr', 'en']) {
      expect(
          File('ios/Runner/$language.lproj/Localizable.strings')
              .readAsStringSync(),
          matches(RegExp('"$key" = ".+";')));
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
