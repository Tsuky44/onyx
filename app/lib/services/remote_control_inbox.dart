import 'dart:async';

import 'package:flutter/widgets.dart';

import '../l10n/tr.dart';
import '../models/models.dart';
import '../models/remote_control.dart';
import '../models/remote_state.dart';
import '../models/server_capabilities.dart';
import '../providers/auth_provider.dart';
import 'api_client.dart';
import 'remote_inbox_loop.dart';
import 'remote_state_publisher.dart';

export 'remote_inbox_loop.dart' show RemoteListener;

/// Le lecteur, tel que la télécommande le pilote. Chaque ordre fait le même
/// geste que la touche du lecteur qui porte ce nom.
abstract interface class RemoteControlledPlayer {
  int get mediaId;
  void applyPlaying(bool playing);
  void applySeek(Duration position);
  void applySeekBy(Duration delta);
  void skipIntro();
  void nextEpisode();
  void previousEpisode();

  /// [track] : un identifiant de [RemotePlayerState.audio].
  void selectAudio(String track);

  /// [track] : un identifiant de [RemotePlayerState.subtitles] ; vide les
  /// désactive.
  void selectSubtitle(String track);

  /// Répond à [prompt] s'il est à l'écran ; ignoré sinon.
  void answer(RemotePrompt prompt, {required bool accept});

  /// [choice] : un identifiant des choix que [RemotePlayerState.settings]
  /// annonce pour [key] ; un choix qui n'y est plus est ignoré.
  void selectSetting(RemoteSettingKey key, String choice);

  /// Un message bref par-dessus l'image.
  void notice(String message);
  void stop();

  /// Remplace ce qu'il lit par [media]. [position] nulle : là où en est le
  /// compte ; [Duration.zero] : depuis le début.
  void openMedia(HomeMediaItem media, Duration? position);

  /// Ce que la télécommande doit montrer de lui en ce moment.
  RemotePlayerState snapshot();
}

/// La boîte des ordres envoyés à cet appareil depuis un autre appareil du
/// compte (« Lire sur un autre appareil », la télécommande du téléphone).
///
/// Tant que l'app est vue, elle attend en long-polling pour chaque compte de
/// son carnet sur le serveur actif : celui qu'elle affiche, et les autres,
/// pour qu'un de leurs téléphones puisse la faire passer sur eux. C'est aussi
/// ce qui la fait apparaître chez eux. En arrière-plan, les attentes
/// s'arrêtent, et l'appareil sort de leur liste. Voir
/// docs/adr/2026-12-03-tsuky-le-telephone-pilote-la-tele.md.
///
/// Un lecteur ouvert s'annonce par [attach] et reçoit les ordres. Sans lui,
/// seul « lire » a un sens, et [openPlayer] ouvre un lecteur. L'état du
/// lecteur part vers les télécommandes par un [RemoteStatePublisher].
class RemoteControlInbox {
  RemoteControlInbox({
    required List<RemoteListener> Function() listeners,
    required this.openPlayer,
    Future<bool> Function(String accountId)? switchTo,
  })  : _listeners = listeners,
        _switchTo = switchTo {
    _publisher = RemoteStatePublisher(
      publish: _publish,
      sample: () =>
          _players.isEmpty ? RemotePlayerState.idle : _players.last.snapshot(),
    );
  }

  /// L'instance de l'app, posée au démarrage. Nulle dans un test qui n'en
  /// monte pas.
  static RemoteControlInbox? instance;

  static RemoteControlInbox install(
    AuthProvider auth, {
    required void Function(HomeMediaItem media, Duration? position) openPlayer,
  }) {
    final inbox = RemoteControlInbox(
      listeners: () => _listenersOf(auth),
      openPlayer: openPlayer,
      // Sans code de profil : l'ordre vient d'un téléphone déjà connecté à ce
      // compte (décision du 2026-12-03, voir l'ADR).
      switchTo: (accountId) => auth.needsUserChoice
          ? auth.chooseUser(accountId).then((_) => auth.isAuthenticated)
          : auth.switchServer(accountId),
    );
    instance = inbox;
    auth.addListener(inbox.refresh);
    AppLifecycleListener(
      onShow: inbox.refresh,
      onResume: inbox.refresh,
      onHide: inbox.stop,
      onDetach: inbox.stop,
    );
    inbox.refresh();
    return inbox;
  }

  /// Chaque compte du carnet sur le serveur actif. Devant « Qui regarde ? »,
  /// aucun n'est affiché : un téléphone peut alors choisir le sien.
  static List<RemoteListener> _listenersOf(AuthProvider auth) {
    final active = auth.activeServer;
    if (active == null || auth.needsServerChoice) return const [];
    final choosing = auth.needsUserChoice ||
        !auth.isAuthenticated ||
        auth.currentUser == null;
    Future<ApiClient?> pinned(String id) async {
      try {
        return await auth.apiClient.pinToAccount(id);
      } on StateError {
        // Retiré du carnet entre-temps : plus rien à écouter pour lui.
        return null;
      }
    }

    return [
      for (final account in auth.usersOnActiveServer)
        if (!choosing && account.id == active.id)
          RemoteListener(
              key: account.id, shown: true, api: () => pinned(account.id))
        else
          RemoteListener(
            key: account.id,
            shown: false,
            accountId: account.id,
            api: () => pinned(account.id),
          ),
    ];
  }

  final List<RemoteListener> Function() _listeners;
  final Future<bool> Function(String accountId)? _switchTo;
  final void Function(HomeMediaItem media, Duration? position) openPlayer;
  late final RemoteStatePublisher _publisher;

  /// Le dernier en date commande : pendant le passage à un épisode suivant,
  /// l'ancien lecteur et le nouveau vivent un instant ensemble.
  final List<RemoteControlledPlayer> _players = [];

  /// Les attentes en cours, par compte et selon qu'il est affiché.
  final Map<String, RemoteInboxLoop> _loops = {};

  /// Le dernier numéro lu, par compte : chaque compte a sa boîte.
  final Map<String, int> _since = {};

  /// Le client du compte affiché, pour publier l'état.
  Future<ApiClient?>? _shownApi;
  String? _shownKey;

  /// L'appareil qui commande en dernier, pour ne l'annoncer qu'une fois.
  String? _lastFrom;
  String? _pendingNotice;
  bool _switching = false;

  void attach(RemoteControlledPlayer player) {
    _players.add(player);
    final notice = _pendingNotice;
    _pendingNotice = null;
    if (notice != null) player.notice(notice);
  }

  void detach(RemoteControlledPlayer player) => _players.remove(player);

  static String _loopKey(RemoteListener l) => '${l.key}|${l.shown}';

  void refresh() {
    final wanted = {for (final l in _listeners()) _loopKey(l): l};
    for (final key in _loops.keys.toList()) {
      if (!wanted.containsKey(key) || !_loops[key]!.isRunning) {
        _loops.remove(key)!.stop();
      }
    }
    RemoteListener? shown;
    for (final entry in wanted.entries) {
      final listener = entry.value;
      if (listener.shown) shown = listener;
      if (_loops.containsKey(entry.key)) continue;
      final loop = RemoteInboxLoop(
        listener: listener,
        since: () => _since[listener.key] ?? 0,
        onCommands: _onCommands,
        onCapabilities: listener.shown ? _onShownCapabilities : null,
      );
      _loops[entry.key] = loop;
      loop.start();
    }
    if (shown?.key != _shownKey) {
      _publisher.stop();
      _shownKey = shown?.key;
      _shownApi = shown?.api();
    }
  }

  void stop() {
    for (final loop in _loops.values) {
      loop.stop();
    }
    _loops.clear();
    _publisher.stop();
    _shownKey = null;
    _shownApi = null;
    _lastFrom = null;
  }

  void _onShownCapabilities(ServerCapabilities caps) {
    if (caps.supports(ServerCapabilities.remoteState)) _publisher.start();
  }

  Future<void> _publish(RemotePlayerState state) async {
    final api = await _shownApi;
    await api?.publishRemoteState(state);
  }

  void _onCommands(RemoteInboxLoop loop, List<RemoteCommand> commands) {
    final l = loop.listener;
    for (final command in commands) {
      receive(command, key: l.key, shown: l.shown, accountId: l.accountId);
    }
  }

  /// Un ordre reçu pour le compte [key]. Un numéro déjà vu est ignoré : le
  /// serveur peut le redonner si la réponse précédente s'est perdue en route.
  ///
  /// Pour un compte que l'appareil n'affiche pas ([shown] faux), seul « lire »
  /// compte : l'appareil passe sur ce compte, puis lit. Le reste viserait le
  /// lecteur de quelqu'un d'autre.
  @visibleForTesting
  void receive(
    RemoteCommand command, {
    String key = '',
    bool shown = true,
    String? accountId,
  }) {
    if (command.seq <= (_since[key] ?? 0)) return;
    _since[key] = command.seq;
    if (shown) {
      _apply(command);
    } else if (command.action == RemoteAction.play && accountId != null) {
      unawaited(_switchThenPlay(accountId, command));
    }
  }

  /// [Duration.zero] pour « depuis le début », null pour reprendre où en est
  /// le compte.
  static Duration? _startOf(RemoteCommand command) {
    if (command.fromStart) return Duration.zero;
    return command.position > Duration.zero ? command.position : null;
  }

  void _announce(String from) {
    if (from.isEmpty || from == _lastFrom) return;
    _lastFrom = from;
    final message = tr('Piloté depuis {0}', [from]);
    if (_players.isEmpty) {
      _pendingNotice = message;
    } else {
      _players.last.notice(message);
    }
  }

  void _apply(RemoteCommand command) {
    final action = command.action;
    if (action == null) return;
    _announce(command.from);
    final player = _players.isEmpty ? null : _players.last;
    switch (action) {
      case RemoteAction.play:
        final media = command.media;
        if (media == null) return;
        final start = _startOf(command);
        if (player == null) {
          openPlayer(media, start);
        } else if (player.mediaId == command.mediaId) {
          if (start != null) player.applySeek(start);
          player.applyPlaying(true);
        } else {
          player.openMedia(media, start);
        }
      case RemoteAction.pause:
        player?.applyPlaying(false);
      case RemoteAction.resume:
        player?.applyPlaying(true);
      case RemoteAction.seek:
        player?.applySeek(command.position);
      case RemoteAction.seekBy:
        player?.applySeekBy(command.delta);
      case RemoteAction.skipIntro:
        player?.skipIntro();
      case RemoteAction.nextEpisode:
        player?.nextEpisode();
      case RemoteAction.previousEpisode:
        player?.previousEpisode();
      case RemoteAction.setAudio:
        player?.selectAudio(command.track);
      case RemoteAction.setSubtitle:
        player?.selectSubtitle(command.track);
      case RemoteAction.answer:
        final prompt = command.prompt;
        if (prompt != null) player?.answer(prompt, accept: command.accept);
      case RemoteAction.setSetting:
        final setting = command.setting;
        if (setting != null && command.track.isNotEmpty) {
          player?.selectSetting(setting, command.track);
        }
      case RemoteAction.stop:
        player?.stop();
    }
  }

  /// Un téléphone d'un compte que l'appareil n'affiche pas lance un titre :
  /// l'appareil quitte ce qu'il lisait, passe sur ce compte, et l'ouvre.
  Future<void> _switchThenPlay(String accountId, RemoteCommand command) async {
    final media = command.media;
    final switchTo = _switchTo;
    if (media == null || switchTo == null || _switching) return;
    _switching = true;
    try {
      for (final player in List.of(_players)) {
        player.stop();
      }
      if (!await switchTo(accountId)) return;
      _lastFrom = null;
      _announce(command.from);
      openPlayer(media, _startOf(command));
    } finally {
      _switching = false;
    }
  }
}
