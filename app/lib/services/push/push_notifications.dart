import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:onyx_push/onyx_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_language.dart';
import '../../l10n/tr.dart';
import '../../models/push_offer.dart';
import '../../navigation/notice_opener.dart';
import '../../utils/app_platform.dart';
import '../api_client.dart';
import '../new_episodes/new_episode_alerts.dart';
import '../notifications/onyx_notifications.dart';
import '../signed_out_accounts.dart';
import 'live_downloads.dart';
import 'push_sync.dart';

/// Les notifications instantanées, sur Android et iPhone (ADR
/// 2026-12-24-tsuky-notifications-web-push-et-relais-iphone).
///
/// Ici se décide quand s'abonner ; [PushSync] fait le tour des serveurs, et le
/// natif affiche les messages sans passer par le Dart. Le relevé périodique de
/// [NewEpisodeAlerts] reste le filet : téléphone sans services Google, relais
/// en panne, serveur ancien, message perdu.
abstract final class PushNotifications {
  static const String _myRequestsKey = 'my_request_alerts_enabled';
  static const String _tonightKey = 'tonight_alerts_enabled';
  static const String _followingKey = 'push_following_accounts';
  static const OnyxPush _bridge = OnyxPush();

  /// Le sort de ses propres demandes. Vrai par défaut, comme les autres.
  static final ValueNotifier<bool> myRequestsEnabled =
      ValueNotifier<bool>(true);

  /// L'idée du soir. Faux par défaut, à l'inverse des autres : elle n'annonce
  /// rien qu'on attende.
  static final ValueNotifier<bool> tonightEnabled = ValueNotifier<bool>(false);

  /// Ce qu'au moins un serveur de l'appareil peut annoncer : les réglages ne
  /// montrent pas d'interrupteur pour le reste.
  static final ValueNotifier<Set<String>> offered =
      ValueNotifier<Set<String>>(const {});

  /// Les comptes dont le serveur tient les réglages et joint cet appareil :
  /// rien n'est plus relevé pour eux, et leurs interrupteurs sont sur la page
  /// « Notifications ».
  static final ValueNotifier<Set<String>> following =
      ValueNotifier<Set<String>>(const {});

  /// [following], lisible aussi depuis la tâche de fond.
  static Future<Set<String>> followingAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_followingKey) ?? const []).toSet();
  }

  static bool get supported => _hasBridge && NewEpisodeAlerts.supported;

  static bool get _hasBridge => AppPlatform.isAndroid || AppPlatform.isIOS;

  static ApiClient? _api;
  static Future<void>? _starting;
  static Future<void>? _syncing;
  static bool _again = false;

  /// L'état qu'un passage complet a déjà mis en place.
  static String? _applied;

  /// À appeler une fois au démarrage. S'abonne, puis suit les comptes, les
  /// réglages et la langue de l'app.
  /// [opener] reçoit les notifications touchées.
  static Future<void> start(ApiClient api, {NoticeOpener? opener}) =>
      _starting ??= _start(api, opener);

  static Future<void> _start(ApiClient api, NoticeOpener? opener) async {
    if (!supported) return;
    if (opener != null) {
      _bridge.listen(() => unawaited(opener.takeTap(_bridge)));
      unawaited(opener.takeTap(_bridge));
    }
    _api = api;
    await NewEpisodeAlerts.start();
    final prefs = await SharedPreferences.getInstance();
    myRequestsEnabled.value = prefs.getBool(_myRequestsKey) ?? true;
    tonightEnabled.value = prefs.getBool(_tonightKey) ?? false;
    following.value = await followingAccounts();
    for (final source in <Listenable>[
      api.servers,
      NewEpisodeAlerts.requestsEnabled,
      myRequestsEnabled,
      tonightEnabled,
      AppLanguage.notifier,
    ]) {
      source.addListener(() => unawaited(refresh()));
    }
    await refresh();
    // Après l'abonnement : le serveur signe avec lui ses envois au relais.
    LiveDownloads.start(api);
  }

  /// Remet les abonnements d'accord avec l'état de l'appareil. Ne fait rien
  /// quand rien n'a changé depuis le dernier passage complet.
  static Future<void> refresh() async {
    if (_api == null) return;
    // Un seul passage à la fois ; ce qui change pendant qu'il tourne en
    // déclenche un autre derrière.
    if (_syncing != null) {
      _again = true;
      return _syncing;
    }
    return _syncing = _run().whenComplete(() => _syncing = null);
  }

  static Future<void> _run() async {
    do {
      _again = false;
      try {
        await _syncOnce(_api!);
      } on Object catch (error) {
        debugPrint('PushNotifications: abonnement impossible ($error)');
      }
    } while (_again);
  }

  static Future<void> _syncOnce(ApiClient api) async {
    await api.servers.load();
    final kinds = {
      if (NewEpisodeAlerts.requestsEnabled.value) PushOffer.newRequest,
      if (myRequestsEnabled.value) PushOffer.requestUpdate,
      if (tonightEnabled.value) PushOffer.tonightIdea,
    };
    final language = AppLanguage.current.code;
    final signedOut = {
      for (final account in await SignedOutAccounts.load()) account.id,
    };
    final current = api.servers.active?.id;
    // Le jeton en fait partie : une nouvelle session du même compte n'est pas
    // abonnée.
    final state = [
      language,
      ...kinds,
      ...signedOut,
      'ouvert: $current',
      for (final account in api.servers.accounts)
        '${account.id}|${account.url}|${account.displayName}|'
            '${await api.servers.tokenFor(account.id)}',
    ].join('\n');
    if (state == _applied || !await _bridge.isAvailable()) return;

    await _ensureChannels();
    final result = await PushSync(
      accounts: () => api.servers.accounts,
      current: current,
      offer: (account) => api.pushOfferOf(account.id),
      save: (account, address, kinds, follows, {required isCurrent}) =>
          api.savePushSubscription(
        account.id,
        endpoint: address.url,
        p256dh: address.p256dh,
        auth: address.auth,
        language: language,
        kinds: kinds,
        followsAccount: follows,
        isCurrent: isCurrent,
        liveStart: address.liveStart,
        // L'iPhone fait glisser la barre de son activité en direct tout seul.
        liveProgress: AppPlatform.isAndroid,
        phone: address.phone,
      ),
      delete: (account) => api.deletePushSubscription(account.id),
      signedOut: signedOut,
    ).run(kinds);
    if (result.complete) {
      _applied = state;
      offered.value = result.offered;
    } else {
      offered.value = {...offered.value, ...result.offered};
    }
    // Un serveur muet garde ce qu'on savait de lui.
    following.value = {
      ...result.following,
      if (!result.complete) ...following.value,
    }.intersection({for (final account in api.servers.accounts) account.id});
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_followingKey, following.value.toList());
  }

  /// Les canaux existent avant le premier message, que le natif affiche sans
  /// pouvoir les nommer dans la langue de l'app.
  static Future<void> _ensureChannels() async {
    for (final (id, name, description) in OnyxNotifications.pushChannels()) {
      await _bridge.ensureChannel(id: id, name: name, description: description);
    }
    await _bridge.ensureChannel(
      id: OnyxNotifications.progressChannelId,
      name: tr('Avancement d’une demande'),
      description: tr('Le téléchargement qui avance, sans sonner.'),
      silent: true,
    );
  }

  /// Le réglage « Mes demandes », qui se comporte comme
  /// [NewEpisodeAlerts.setRequestsEnabled].
  static Future<bool> setMyRequestsEnabled(bool value) =>
      _set(myRequestsEnabled, _myRequestsKey, value);

  /// Le réglage « Idée pour ce soir ». Voir [setMyRequestsEnabled].
  static Future<bool> setTonightEnabled(bool value) =>
      _set(tonightEnabled, _tonightKey, value);

  static Future<bool> _set(
    ValueNotifier<bool> setting,
    String key,
    bool value,
  ) async {
    setting.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
    if (!value) return true;
    return OnyxNotifications.requestPermission();
  }

  /// Les demandes du compte déjà annoncées par un message, que le relevé
  /// périodique ne redit pas. Lu aussi depuis la tâche de fond.
  static Future<Set<int>> announced(String accountId) async {
    if (!_hasBridge) return const {};
    try {
      return await _bridge.announced(accountId);
    } on Object catch (error) {
      // Au pire, une demande est annoncée deux fois.
      debugPrint('PushNotifications: annonces illisibles ($error)');
      return const {};
    }
  }
}
