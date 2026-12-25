import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:onyx_push/onyx_push.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../l10n/app_language.dart';
import '../../l10n/tr.dart';
import '../../models/push_offer.dart';
import '../../utils/app_platform.dart';
import '../api_client.dart';
import '../new_episodes/new_episode_alerts.dart';
import '../notifications/onyx_notifications.dart';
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
  static const OnyxPush _bridge = OnyxPush();

  /// Le sort de ses propres demandes. Vrai par défaut, comme les autres.
  static final ValueNotifier<bool> myRequestsEnabled =
      ValueNotifier<bool>(true);

  /// L'idée du soir. Faux par défaut, à l'inverse des autres : elle n'annonce
  /// rien qu'on attende, et une notification par jour se demande.
  static final ValueNotifier<bool> tonightEnabled = ValueNotifier<bool>(false);

  /// Ce qu'au moins un serveur de l'appareil peut annoncer : les réglages ne
  /// montrent pas d'interrupteur pour le reste.
  static final ValueNotifier<Set<String>> offered =
      ValueNotifier<Set<String>>(const {});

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
  static Future<void> start(ApiClient api) => _starting ??= _start(api);

  static Future<void> _start(ApiClient api) async {
    if (!supported) return;
    _api = api;
    await NewEpisodeAlerts.start();
    final prefs = await SharedPreferences.getInstance();
    myRequestsEnabled.value = prefs.getBool(_myRequestsKey) ?? true;
    tonightEnabled.value = prefs.getBool(_tonightKey) ?? false;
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
    // Le jeton en fait partie : une nouvelle session du même compte n'est pas
    // abonnée.
    final state = [
      language,
      ...kinds,
      for (final account in api.servers.accounts)
        '${account.id}|${account.url}|${account.displayName}|'
            '${await api.servers.tokenFor(account.id)}',
    ].join('\n');
    if (state == _applied || !await _bridge.isAvailable()) return;

    await _ensureChannels();
    final result = await PushSync(
      accounts: () => api.servers.accounts,
      offer: (account) => api.pushOfferOf(account.id),
      save: (account, address, kinds) => api.savePushSubscription(
        account.id,
        endpoint: address.url,
        p256dh: address.p256dh,
        auth: address.auth,
        language: language,
        kinds: kinds,
      ),
      delete: (account) => api.deletePushSubscription(account.id),
    ).run(kinds);
    if (result.complete) {
      _applied = state;
      offered.value = result.offered;
    } else {
      offered.value = {...offered.value, ...result.offered};
    }
  }

  /// Les canaux existent avant le premier message, que le natif affiche sans
  /// pouvoir les nommer dans la langue de l'app.
  static Future<void> _ensureChannels() async {
    await _bridge.ensureChannel(
      id: OnyxNotifications.requestsChannelId,
      name: tr('Nouvelles demandes'),
      description: tr('Un compte de votre serveur vient de demander un film '
          'ou une série.'),
    );
    await _bridge.ensureChannel(
      id: OnyxNotifications.myRequestsChannelId,
      name: tr('Mes demandes'),
      description: tr('Votre demande est acceptée, refusée ou disponible.'),
    );
    await _bridge.ensureChannel(
      id: OnyxNotifications.tonightChannelId,
      name: tr('Idée pour ce soir'),
      description: tr('Un film de votre serveur à regarder ce soir.'),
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
