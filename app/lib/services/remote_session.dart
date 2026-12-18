import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/tr.dart';
import '../models/remote_control.dart';
import '../models/remote_state.dart';
import '../models/server_capabilities.dart';
import '../models/user.dart' show AccountRef;
import '../providers/auth_provider.dart';
import '../utils/screen_time_refusal.dart';
import 'api_client.dart';

/// La télé que ce téléphone pilote, retenue par compte : à la réouverture de
/// l'app, il s'y reconnecte si elle est allumée.
abstract interface class RemoteSessionMemory {
  Future<int?> read(String account);
  Future<void> write(String account, int? deviceId);
}

/// [RemoteSessionMemory] sur les préférences de l'appareil : la télé du salon
/// est celle de ce téléphone, pas celle du compte partout.
class PreferencesRemoteSessionMemory implements RemoteSessionMemory {
  const PreferencesRemoteSessionMemory();

  static const String _prefix = 'remote_session_tv:';

  @override
  Future<int?> read(String account) async {
    try {
      return (await SharedPreferences.getInstance()).getInt('$_prefix$account');
    } catch (e) {
      // Des préférences illisibles : pas de reconnexion, rien d'autre.
      debugPrint('RemoteSession: memory: $e');
      return null;
    }
  }

  @override
  Future<void> write(String account, int? deviceId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (deviceId == null) {
        await prefs.remove('$_prefix$account');
      } else {
        await prefs.setInt('$_prefix$account', deviceId);
      }
    } catch (e) {
      // Au pire, la télé ne sera pas retrouvée au prochain lancement.
      debugPrint('RemoteSession: memory: $e');
    }
  }
}

/// Une connexion refusée, avec la phrase à montrer.
class RemoteSessionException implements Exception {
  const RemoteSessionException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// L'appareil est celui de [child], et ce titre lui est caché. Un parent peut le
/// lui ajouter, puis relancer (`offerTitleToChild`).
class RemoteTitleHiddenException extends RemoteSessionException {
  const RemoteTitleHiddenException(this.child, super.message);
  final AccountRef child;
}

/// La télé que ce téléphone pilote : laquelle, ce qu'elle montre, et les
/// ordres qu'on lui envoie.
///
/// Tant que l'app est vue et qu'une télé est connectée, la session attend son
/// état en long-polling (`GET /api/me/remote/devices/:id/state`) ; la position
/// avance seule entre deux réponses, au rythme annoncé. Une télé qui ne répond
/// plus pendant [lostAfter] est lâchée, avec un message : les lectures
/// reviennent sur ce téléphone. Voir docs/telecommande-telephone.md, 3.3, et
/// docs/adr/2026-12-03-tsuky-le-telephone-pilote-la-tele.md.
class RemoteSession extends ChangeNotifier {
  RemoteSession({
    required Future<ApiClient?> Function() api,
    required String? Function() account,
    RemoteSessionMemory memory = const PreferencesRemoteSessionMemory(),
    this.lostAfter = const Duration(seconds: 30),
    this.absentRetry = const Duration(seconds: 3),
    this.settle = const Duration(milliseconds: 2500),
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        _api = api,
        _account = account,
        _memory = memory;

  /// L'instance de l'app, posée au démarrage. Nulle sur une télé et dans un
  /// test qui n'en monte pas.
  static RemoteSession? instance;

  static RemoteSession install(AuthProvider auth) {
    final session = RemoteSession(
      api: () async {
        final id = auth.activeServer?.id;
        if (id == null) return null;
        try {
          return await auth.apiClient.pinToAccount(id);
        } on StateError {
          // Retiré du carnet entre-temps : plus de télé à piloter pour lui.
          return null;
        }
      },
      account: () => auth.isAuthenticated &&
              !auth.needsUserChoice &&
              !auth.needsServerChoice &&
              auth.currentUser != null
          ? auth.activeServer?.id
          : null,
    );
    instance = session;
    auth.addListener(session.accountChanged);
    AppLifecycleListener(
      onShow: session.resume,
      onResume: session.resume,
      onHide: session.pause,
      onDetach: session.pause,
    );
    session.accountChanged();
    return session;
  }

  final Future<ApiClient?> Function() _api;
  final String? Function() _account;

  /// L'heure : un test la fait avancer avec son horloge factice.
  final DateTime Function() _now;
  final RemoteSessionMemory _memory;

  /// Sans nouvelles de la télé pendant ce temps, la session la lâche.
  final Duration lostAfter;

  /// L'attente entre deux questions quand la télé n'a pas de boîte ouverte :
  /// le serveur répond alors tout de suite, il ne faut pas boucler.
  final Duration absentRetry;

  /// Le temps qu'un ordre atteigne la télé et qu'elle publie son effet :
  /// d'ici là, l'affichage suit l'ordre plutôt que l'état d'avant.
  final Duration settle;

  String? _accountKey;
  RemoteDevice? _device;
  ApiClient? _client;
  RemoteStateUpdate? _update;
  DateTime? _receivedAt;
  DateTime? _unreachableSince;

  RemotePlayerState? _optimistic;
  int _optimisticOver = 0;
  DateTime? _optimisticUntil;

  bool _visible = true;
  int _generation = 0;
  CancelToken? _cancel;
  final StreamController<String> _messages = StreamController.broadcast();

  /// La télé connectée, nulle sinon.
  RemoteDevice? get device => _device;

  /// Le client du compte qui la pilote, pour la télécommande plein écran
  /// d'avant cette session (la phase 5 du plan la fait passer par ici).
  ApiClient? get api => _client;
  bool get isConnected => _device != null;

  /// La télé est ouverte et attend les ordres.
  bool get reachable => _update?.reachable ?? _device?.reachable ?? false;

  /// La télé affiche une autre personne : son état ne se dit pas, et lancer un
  /// titre la fera passer sur ce compte.
  bool get otherProfile =>
      _update?.otherProfile ?? _device?.otherProfile ?? false;

  /// Ce que la télé montre, ordre en cours compris ; nul tant qu'on n'en sait
  /// rien.
  RemotePlayerState? get state {
    final optimistic = _optimistic;
    if (optimistic != null) {
      final until = _optimisticUntil;
      final newer = (_update?.version ?? 0) > _optimisticOver;
      if (!newer && until != null && _now().isBefore(until)) {
        return optimistic;
      }
    }
    return _update?.state;
  }

  /// La position de la télé maintenant : celle publiée, avancée du temps
  /// écoulé au rythme annoncé.
  Duration get position {
    final s = state;
    if (s == null) return Duration.zero;
    if (identical(s, _optimistic) || s.rate <= 0) return s.position;
    final received = _receivedAt;
    final elapsed = (_update?.age ?? Duration.zero) +
        (received == null ? Duration.zero : _now().difference(received));
    final moved = s.position + elapsed * s.rate;
    return s.duration > Duration.zero && moved > s.duration
        ? s.duration
        : moved;
  }

  /// Les messages à montrer : télé perdue, télé retirée du compte.
  Stream<String> get messages => _messages.stream;

  /// Connecte cette télé, et la retient pour ce compte. L'appareil d'un enfant
  /// ne se retient pas : le soir, le film du parent ne doit pas partir tout seul
  /// sur la tablette pilotée l'après-midi.
  Future<void> connect(RemoteDevice device) async {
    final account = _account();
    final api = await _api();
    if (account == null || api == null) {
      throw RemoteSessionException(
          tr('Connectez-vous pour piloter un appareil.'));
    }
    final caps = await api.remoteCapabilities();
    if (caps == null || !caps.supports(ServerCapabilities.remoteState)) {
      throw RemoteSessionException(
          tr('Mettez à jour le serveur Onyx pour piloter un appareil.'));
    }
    _accountKey = account;
    _attach(device, api);
    if (device.child == null) unawaited(_memory.write(account, device.id));
  }

  /// Lâche la télé, et l'oublie : elle ne reviendra pas d'elle-même.
  void disconnect() {
    final account = _accountKey;
    final device = _device;
    if (device == null) return;
    _detach();
    if (account != null && device.child == null) {
      unawaited(_memory.write(account, null));
    }
    notifyListeners();
  }

  /// Lance [mediaId] sur la télé. [resumeAtSeconds] nul : là où en est le
  /// compte ; 0 : depuis le début.
  Future<void> play(int mediaId, {int? resumeAtSeconds}) => send(
        RemoteAction.play,
        mediaId: mediaId,
        position: Duration(seconds: resumeAtSeconds ?? 0),
        fromStart: resumeAtSeconds == 0,
      );

  /// Envoie un ordre à la télé connectée. Pause, reprise et recherche
  /// changent l'affichage tout de suite ; l'état de la télé confirme ou
  /// corrige.
  Future<void> send(
    RemoteAction action, {
    int mediaId = 0,
    Duration position = Duration.zero,
    bool fromStart = false,
    Duration delta = Duration.zero,
    String track = '',
    RemoteSettingKey? setting,
    RemotePrompt? prompt,
    bool accept = false,
  }) async {
    final device = _device;
    final api = _client;
    if (device == null || api == null) {
      throw RemoteSessionException(tr('Aucun appareil connecté.'));
    }
    _guess(action,
        position: position, delta: delta, setting: setting, choice: track);
    try {
      await api.sendRemoteCommand(
        device.id,
        action: action,
        mediaId: mediaId,
        position: position,
        fromStart: fromStart,
        delta: delta,
        track: track,
        setting: setting,
        prompt: prompt,
        accept: accept,
      );
    } on DioException catch (e) {
      _optimistic = null;
      notifyListeners();
      final status = e.response?.statusCode;
      if (device.child case final child? when status == 403) {
        throw RemoteTitleHiddenException(
            child, tr('Ce titre est caché à {0}', [child.username]));
      }
      if (screenTimeRefusal(e, child: device.child) case final refusal?) {
        throw RemoteSessionException(refusal);
      }
      final name = device.name.isEmpty ? device.client : device.name;
      throw RemoteSessionException(switch (status) {
        409 => tr('Onyx n’est plus ouvert sur {0}.', [name]),
        404 => tr('L’appareil {0} n’est plus connecté à ce compte.', [name]),
        _ => tr('{0} ne répond pas. Réessayez.', [name]),
      });
    }
  }

  /// Ce que l'ordre va faire, montré avant que la télé ne le confirme.
  void _guess(
    RemoteAction action, {
    required Duration position,
    required Duration delta,
    required RemoteSettingKey? setting,
    required String choice,
  }) {
    final now = state;
    if (now == null || now.media == null) return;
    final RemotePlayerState? guess = switch (action) {
      RemoteAction.pause => _with(now, RemotePlayerPhase.paused, this.position),
      RemoteAction.resume =>
        _with(now, RemotePlayerPhase.playing, this.position),
      RemoteAction.seek => _with(now, now.playback, position),
      RemoteAction.seekBy => _with(now, now.playback, this.position + delta),
      // Le choix coché tout de suite, sans attendre l'aller-retour.
      RemoteAction.setSetting when setting != null => _with(
          now, now.playback, this.position,
          settings: _choose(now.settings, setting, choice)),
      _ => null,
    };
    if (guess == null) return;
    _optimistic = guess;
    _optimisticOver = _update?.version ?? 0;
    _optimisticUntil = _now().add(settle);
    notifyListeners();
  }

  static List<RemoteSetting> _choose(
          List<RemoteSetting> settings, RemoteSettingKey key, String id) =>
      [
        for (final setting in settings)
          setting.key != key
              ? setting
              : RemoteSetting(key: key, choices: [
                  for (final c in setting.choices)
                    RemoteTrack(
                        id: c.id,
                        label: c.label,
                        detail: c.detail,
                        selected: c.id == id),
                ]),
      ];

  static RemotePlayerState _with(
      RemotePlayerState s, RemotePlayerPhase phase, Duration position,
      {List<RemoteSetting>? settings}) {
    final clamped = position.isNegative
        ? Duration.zero
        : (s.duration > Duration.zero && position > s.duration
            ? s.duration
            : position);
    return RemotePlayerState(
      playback: phase,
      media: s.media,
      position: clamped,
      duration: s.duration,
      // Figé jusqu'à la confirmation : la barre ne court pas sur une supposition.
      rate: 0,
      skipIntro: s.skipIntro,
      skipRecap: s.skipRecap,
      nextEpisode: s.nextEpisode,
      previousEpisode: s.previousEpisode,
      audio: s.audio,
      subtitles: s.subtitles,
      prompt: s.prompt,
      promptSeconds: s.promptSeconds,
      settings: settings ?? s.settings,
    );
  }

  /// La personne affichée a changé : la télé de l'une n'est pas celle de
  /// l'autre. Celle du nouveau compte revient si elle est allumée.
  @visibleForTesting
  void accountChanged() {
    final account = _account();
    if (account == _accountKey) return;
    if (_device != null) {
      _detach();
      notifyListeners();
    }
    _accountKey = account;
    if (account != null && _visible) unawaited(restore());
  }

  /// L'app revient au premier plan.
  @visibleForTesting
  void resume() {
    if (_visible) return;
    _visible = true;
    if (_device != null) {
      _follow();
    } else {
      unawaited(restore());
    }
  }

  /// L'app passe en arrière-plan : plus d'attente, la télé reste retenue.
  @visibleForTesting
  void pause() {
    _visible = false;
    _stopFollowing();
  }

  /// Se reconnecte à la télé retenue pour ce compte, si elle est allumée.
  /// Éteinte, rien ne se passe : elle sera retentée au retour de l'app.
  Future<void> restore() async {
    final account = _accountKey;
    if (account == null || _device != null) return;
    final id = await _memory.read(account);
    if (id == null || account != _accountKey || _device != null) return;
    final api = await _api();
    if (api == null) return;
    try {
      final caps = await api.remoteCapabilities();
      if (caps == null || !caps.supports(ServerCapabilities.remoteState)) {
        return;
      }
      final device = await api.getRemoteDevice(id);
      if (!device.reachable || account != _accountKey || _device != null) {
        return;
      }
      _attach(device, api);
    } on DioException catch (e) {
      // Retirée du compte : elle ne reviendra pas.
      if (e.response?.statusCode == 404) {
        await _memory.write(account, null);
      } else {
        debugPrint('RemoteSession: restore: $e');
      }
    }
  }

  void _attach(RemoteDevice device, ApiClient api) {
    _stopFollowing();
    _device = device;
    _client = api;
    _update = null;
    _optimistic = null;
    _unreachableSince = null;
    notifyListeners();
    if (_visible) _follow();
  }

  void _detach() {
    _stopFollowing();
    _device = null;
    _client = null;
    _update = null;
    _optimistic = null;
    _unreachableSince = null;
  }

  void _stopFollowing() {
    _generation++;
    _cancel?.cancel();
    _cancel = null;
  }

  void _follow() {
    _stopFollowing();
    unawaited(_loop(_generation));
  }

  Future<void> _loop(int generation) async {
    var backoff = absentRetry;
    int? since;
    while (generation == _generation) {
      final device = _device;
      final api = _client;
      if (device == null || api == null) return;
      final cancel = CancelToken();
      _cancel = cancel;
      try {
        final update = await api.waitRemoteDeviceState(device.id,
            since: since, cancelToken: cancel);
        if (generation != _generation) return;
        backoff = absentRetry;
        since = update.version;
        _receive(update);
        if (generation != _generation) return;
        // Pas de boîte ouverte : le serveur a répondu sans attendre.
        if (!update.reachable && update.version == 0) {
          await Future<void>.delayed(absentRetry);
        }
      } on DioException catch (e) {
        if (generation != _generation || CancelToken.isCancel(e)) return;
        if (e.response?.statusCode == 404) {
          _lose(
              tr('L’appareil {0} n’est plus connecté à ce compte.',
                  [_nameOf(device)]),
              forget: true);
          return;
        }
        _noteUnreachable();
        if (generation != _generation) return;
        await Future<void>.delayed(backoff);
        backoff = backoff * 2 > const Duration(seconds: 15)
            ? const Duration(seconds: 15)
            : backoff * 2;
      } catch (e) {
        if (generation != _generation) return;
        // Une réponse illisible ne doit pas faire tourner la boucle à vide.
        debugPrint('RemoteSession: state: $e');
        await Future<void>.delayed(backoff);
      }
    }
  }

  void _receive(RemoteStateUpdate update) {
    _update = update;
    _receivedAt = _now();
    if (update.reachable) {
      _unreachableSince = null;
    } else {
      _noteUnreachable();
    }
    notifyListeners();
  }

  void _noteUnreachable() {
    final since = _unreachableSince ??= _now();
    final device = _device;
    if (device != null && _now().difference(since) >= lostAfter) {
      _lose(tr('{0} ne répond plus. Les lectures reviennent sur cet appareil.',
          [_nameOf(device)]));
    }
  }

  /// Lâche la télé. Retenue, elle reviendra à la prochaine ouverture si elle
  /// est allumée ; [forget] l'oublie.
  void _lose(String message, {bool forget = false}) {
    final account = _accountKey;
    _detach();
    if (forget && account != null) unawaited(_memory.write(account, null));
    _messages.add(message);
    notifyListeners();
  }

  static String _nameOf(RemoteDevice device) =>
      device.name.isNotEmpty ? device.name : device.client;

  @override
  void dispose() {
    _stopFollowing();
    unawaited(_messages.close());
    super.dispose();
  }
}
