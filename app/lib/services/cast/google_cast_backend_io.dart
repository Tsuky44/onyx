import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_chrome_cast/flutter_chrome_cast.dart';

import '../../utils/app_platform.dart';
import 'cast_receiver.dart';

/// Google Cast sur Android et iPhone, par flutter_chrome_cast.
///
/// Le récepteur est celui de Google par défaut (`CC1AD845`) : rien à héberger
/// ni à enregistrer. Il lit le HLS, et va chercher le flux lui-même, ticket dans
/// l'URL (ADR 2026-12-08-fytroz-diffusion-cast-et-airplay).
abstract final class GoogleCastBackend {
  static Future<bool>? _ready;
  static final Map<String, GoogleCastDevice> _found = {};

  /// Ouvre le contexte Cast, une fois. Faux là où il n'a pas de sens (un
  /// téléviseur, le bureau) ou s'il a refusé de s'ouvrir.
  static Future<bool> ensureReady() => _ready ??= _init();

  static Future<bool> _init() async {
    if (!AppPlatform.isAndroid && !AppPlatform.isIOS) return false;
    const appId = GoogleCastDiscoveryCriteria.kDefaultApplicationId;
    final GoogleCastOptions options = AppPlatform.isAndroid
        ? GoogleCastOptionsAndroid(appId: appId)
        : IOSGoogleCastOptions(
            GoogleCastDiscoveryCriteriaInitialize.initWithApplicationID(appId),
          );
    try {
      return await GoogleCastContext.instance
          .setSharedInstanceWithOptions(options);
    } catch (error) {
      // Sans services Google (certains Android) : pas de Chromecast, le reste
      // de l'app n'en sait rien.
      debugPrint('GoogleCastBackend: contexte refusé ($error)');
      return false;
    }
  }

  /// Les Chromecast du réseau, tant qu'on écoute.
  static Stream<List<CastDevice>> devices() async* {
    if (!await ensureReady()) return;
    final discovery = GoogleCastDiscoveryManager.instance;
    await discovery.startDiscovery(activeScan: true);
    yield _remember(discovery.devices);
    yield* discovery.devicesStream.map(_remember);
  }

  static List<CastDevice> _remember(List<GoogleCastDevice> devices) {
    for (final device in devices) {
      _found[device.deviceID] = device;
    }
    return [
      for (final device in devices)
        CastDevice(
            id: device.deviceID,
            name: device.friendlyName,
            kind: CastKind.chromecast),
    ];
  }

  static Future<void> stopDiscovery() async {
    if (_ready == null || !await _ready!) return;
    await GoogleCastDiscoveryManager.instance.stopDiscovery();
  }

  /// Se connecte à [device] et rend son récepteur, une fois la session ouverte.
  static Future<CastReceiver> connect(CastDevice device) async {
    final found = _found[device.id];
    if (found == null || !await ensureReady()) {
      throw StateError('Chromecast introuvable : ${device.name}');
    }
    final sessions = GoogleCastSessionManager.instance;
    final connected = sessions.currentSessionStream
        .where((_) =>
            sessions.connectionState == GoogleCastConnectState.connected)
        .first
        .timeout(const Duration(seconds: 20));
    // Posé avant la demande, pour ne pas manquer une connexion immédiate ;
    // si la demande échoue, son délai ne doit rien lever vingt secondes après.
    var started = false;
    try {
      started = await sessions.startSessionWithDevice(found);
    } finally {
      if (!started) connected.ignore();
    }
    if (!started) {
      throw StateError('Le Chromecast a refusé la session : ${device.name}');
    }
    if (sessions.connectionState != GoogleCastConnectState.connected) {
      await connected;
    } else {
      // Déjà connecté : l'attente ne servira plus, son délai ne doit rien lever.
      connected.ignore();
    }
    return GoogleCastReceiver._(device.name);
  }

  /// La session encore ouverte d'un Chromecast (app rouverte pendant une
  /// diffusion) et ce qu'il garde du média qu'il lit, ou null. À appeler
  /// après [ensureReady].
  static (CastReceiver, Map<String, Object?>?)? resume() {
    if (_ready == null) return null;
    final session = GoogleCastSessionManager.instance.currentSession;
    if (session == null ||
        GoogleCastSessionManager.instance.connectionState !=
            GoogleCastConnectState.connected) {
      return null;
    }
    final data = GoogleCastRemoteMediaClient
        .instance.mediaStatus?.mediaInformation?.customData;
    return (
      GoogleCastReceiver._(session.device?.friendlyName ?? 'Chromecast'),
      data == null ? null : Map<String, Object?>.from(data),
    );
  }
}

/// Un Chromecast connecté.
class GoogleCastReceiver implements CastReceiver {
  GoogleCastReceiver._(this.deviceName) {
    final client = GoogleCastRemoteMediaClient.instance;
    _subscriptions = [
      client.mediaStatusStream.listen((status) {
        // Le flux redonne le dernier état connu, celui du média d'avant
        // (« terminé ») : il ne compte qu'une fois la session média changée.
        if (status != null && status.mediaSessionID == _staleSession) return;
        _status = status;
        _emit();
      }),
      client.playerPositionStream.listen((position) {
        _position = position;
        _emit();
      }),
      GoogleCastSessionManager.instance.currentSessionStream.listen((session) {
        if (session == null && !_controller.isClosed) {
          _controller.add(const CastReceiverStatus(
              phase: CastPhase.idle, connected: false));
        }
      }),
    ];
  }

  @override
  final String deviceName;

  @override
  CastKind get kind => CastKind.chromecast;

  final StreamController<CastReceiverStatus> _controller =
      StreamController<CastReceiverStatus>.broadcast();
  late final List<StreamSubscription<Object?>> _subscriptions;
  GoggleCastMediaStatus? _status;
  Duration _position = Duration.zero;
  int? _staleSession;

  @override
  Stream<CastReceiverStatus> get statuses => _controller.stream;

  void _emit() {
    if (_controller.isClosed) return;
    _controller.add(CastReceiverStatus(
      phase: _phaseOf(_status),
      position: _position,
    ));
  }

  static CastPhase _phaseOf(GoggleCastMediaStatus? status) {
    if (status == null) return CastPhase.loading;
    return switch (status.playerState) {
      CastMediaPlayerState.playing => CastPhase.playing,
      CastMediaPlayerState.paused => CastPhase.paused,
      CastMediaPlayerState.buffering => CastPhase.buffering,
      CastMediaPlayerState.loading => CastPhase.loading,
      CastMediaPlayerState.unknown => CastPhase.loading,
      CastMediaPlayerState.idle => switch (status.idleReason) {
          GoogleCastMediaIdleReason.finished => CastPhase.ended,
          GoogleCastMediaIdleReason.error => CastPhase.failed,
          _ => CastPhase.idle,
        },
    };
  }

  @override
  Future<void> load(CastLoad load) async {
    _staleSession =
        GoogleCastRemoteMediaClient.instance.mediaStatus?.mediaSessionID;
    _status = null;
    _position = Duration.zero;
    await GoogleCastRemoteMediaClient.instance.loadMedia(
      GoogleCastMediaInformation(
        contentId: load.url,
        contentUrl: Uri.parse(load.url),
        streamType: CastMediaStreamType.buffered,
        contentType: 'application/x-mpegURL',
        duration: load.duration,
        metadata: GoogleCastMovieMediaMetadata(
            title: load.title, subtitle: load.subtitle),
        // Le récepteur devine mal le format des segments d'une playlist HLS :
        // il faut lui dire le fMP4. Le MPEG-TS est ce qu'il suppose.
        hlsSegmentFormat: load.fmp4 ? CastHlsSegmentFormat.fmp4 : null,
        hlsVideoSegmentFormat: load.fmp4 ? HlsVideoSegmentFormat.fmp4 : null,
        customData: load.resumeData.isEmpty
            ? null
            : Map<String, dynamic>.from(load.resumeData),
        tracks: [
          for (final track in load.textTracks)
            GoogleCastMediaTrack(
              trackId: track.id,
              type: TrackType.text,
              subtype: TextTrackType.subtitles,
              trackContentId: track.url,
              trackContentType: 'text/vtt',
              name: track.name,
            ),
        ],
      ),
      activeTrackIds:
          load.activeTextTrack == null ? null : [load.activeTextTrack!],
    );
  }

  @override
  Future<void> play() => GoogleCastRemoteMediaClient.instance.play();

  @override
  Future<void> pause() => GoogleCastRemoteMediaClient.instance.pause();

  @override
  Future<void> seek(Duration position) => GoogleCastRemoteMediaClient.instance
      .seek(GoogleCastMediaSeekOption(position: position));

  @override
  Future<bool> setTextTrack(int? id) async {
    await GoogleCastRemoteMediaClient.instance
        .setActiveTrackIDs(id == null ? const [] : [id]);
    return true;
  }

  @override
  Future<void> detach() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    await _controller.close();
  }

  @override
  Future<void> stop() async {
    await detach();
    await GoogleCastSessionManager.instance.endSessionAndStopCasting();
  }
}
