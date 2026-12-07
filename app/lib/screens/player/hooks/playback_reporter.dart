import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../models/device_video.dart';
import '../../../models/server_activity.dart';
import '../../../services/api_client.dart';
import '../../../services/client_log.dart';
import '../../../services/device_library/device_library.dart';
import '../../../services/download_manager.dart';
import '../../../services/pending_playback_logs.dart';
import '../../../services/playback_access.dart';
import '../../../utils/monotonic.dart';
import '../../../utils/watched_verdict.dart';
import '../playback/playback_stats.dart';
import '../playback/sleep_detector.dart';

/// L'instant de la lecture, tel que le rapporteur le décrit au serveur.
typedef PlaybackMoment = ({
  Duration position,
  int durationSeconds,

  /// Ce que le moteur rapporte. Faux pendant une recherche ou un chargement
  /// sur certains moteurs, sans que personne n'ait mis en pause.
  bool playing,

  /// La lecture est en pause, pour qui regarde : demandée, ou imposée par le
  /// système. Un moteur qui charge derrière « lecture » n'est pas en pause.
  bool paused,

  /// Le moteur cherche, charge ou remplit son tampon.
  bool waiting,

  /// La vitesse choisie : 1, 1,25, 2…
  double speed,
  PlayMethod method,
  String quality,
});

/// Ce que le lecteur dit au serveur pendant qu'il lit : la séance (activité et
/// historique), le battement de progression, et le journal de la séance.
///
/// Sorti du contrôleur du lecteur, qui le portait au milieu des sessions HLS
/// et des pistes. Il ne connaît du lecteur que [moment], relu à chaque envoi :
/// un rapport décrit l'instant où il part, pas celui où il a été programmé.
///
/// Le signal d'activité part au battement, et aussi dès que la lecture ne fait
/// plus ce que le dernier signal laissait prévoir ([notice]) : c'est ce que le
/// tableau de bord montre en direct.
class PlaybackReporter {
  PlaybackReporter({
    required this.moment,
    required this.stats,
    Duration Function()? clock,
    DateTime Function()? wallClock,
  })  : _clock = clock ?? monotonicNow,
        _wallClock = wallClock;

  final PlaybackMoment Function() moment;

  final Duration Function() _clock;

  /// L'heure du mur, pour reconnaître une veille ([SleepDetector]).
  final DateTime Function()? _wallClock;

  /// Les mesures de la séance, envoyées avec son journal.
  final PlaybackStatsCollector stats;

  /// Rythme d'envoi de la position. C'est lui qui borne le retard de
  /// « Reprendre la lecture » sur les autres appareils du compte, prévenus à
  /// chaque envoi : à quinze secondes, la barre d'un autre écran avançait par
  /// à-coups et reprenait jusqu'à quinze secondes trop tôt.
  static const progressInterval = Duration(seconds: 5);

  /// En pause, le signal d'activité (tableau de bord, historique) se contente
  /// de quinze secondes : il ne dit plus que « je suis toujours là ». En
  /// lecture il suit chaque battement, parce que son absence est ce qui arrête
  /// le temps affiché d'une app tuée.
  static const activityEveryBeats = 3;

  /// Ce que la séance annonce tant que la lecture n'a pas démarré : rien ne
  /// bat encore, et un départ lent n'est pas un appareil perdu.
  static const openingBeat = Duration(seconds: 30);

  /// L'écart minimal entre deux signaux d'évènement. Le premier part tout de
  /// suite ; un saut glissé dans la frise ou des pauses répétées n'en donnent
  /// ensuite qu'un par intervalle, et le dernier état part toujours.
  static const signalGap = Duration(milliseconds: 800);

  /// Une attente plus courte ne se dit pas, au début d'une recherche comme
  /// entre « lecture » et la première image : le temps affiché s'arrêterait
  /// pour repartir aussitôt.
  static const stallGrace = Duration(milliseconds: 600);

  /// En deçà, l'écart entre la position et celle que le dernier signal laissait
  /// prévoir est l'imprécision du moteur, pas un saut.
  static const driftTolerance = Duration(milliseconds: 1500);

  /// Le pas au-delà duquel une position qui avance est un saut, pas une image
  /// qui défile.
  static const _stepLimit = Duration(seconds: 2);

  /// Un signal sans réponse au bout de ce temps est tenu pour perdu : le
  /// suivant n'attend pas les trente secondes du client derrière lui.
  static const _signalTimeout = Duration(seconds: 5);

  /// Un signal perdu se redit, la première fois aussitôt, jusqu'à ce nombre
  /// d'échecs de suite : une pause perdue laisserait le tableau de bord
  /// défiler jusqu'au prochain battement. Au-delà, le serveur est injoignable
  /// (ou n'a pas cette route), et chaque essai remplirait le journal pour
  /// rien : il ne reste que le battement de quinze secondes.
  static const signalTries = 3;

  /// Le temps laissé au dernier envoi du journal avant le signal d'arrêt, qui
  /// part derrière lui. Sans borne, une TV qui se réveille sur un réseau pas
  /// encore revenu restait jusqu'à quarante secondes sans un signal : le titre
  /// en lecture disparaissait du tableau de bord et redevenait supprimable.
  static const logsTimeout = Duration(seconds: 10);

  /// Nomme ce lecteur auprès du serveur, pour qu'un de ses signaux resté en
  /// route ne change plus rien une fois un autre lecteur ouvert à sa place
  /// (épisode suivant, « Réessayer »). Voir `activity.go`.
  final String playId = [
    for (var i = 0; i < 4; i++)
      Random().nextInt(0x10000).toRadixString(16).padLeft(4, '0'),
  ].join();

  Timer? _heartbeat;
  ({int mediaId, ApiClient api})? _live;

  /// Ce que le dernier signal a dit, pour reconnaître ce qui s'en écarte.
  ({Duration at, PlaybackMoment moment, double rate})? _told;
  Timer? _signalTimer;

  /// Le signal en route. Les suivants attendent son retour : deux requêtes
  /// parties ensemble peuvent arriver dans l'autre ordre, et une pause
  /// doublée par la reprise d'avant restait affichée en lecture.
  Future<void>? _inFlight;
  ({int mediaId, ApiClient api, String event})? _queued;

  /// Ce que le signal en route annonce, et ce que le dernier signal perdu
  /// annonçait, tant qu'il est à redire.
  String? _sending;
  String? _lost;
  Duration _retryAt = Duration.zero;
  int _failures = 0;

  /// Un « start » n'est pas encore arrivé au serveur : ce qu'il répond d'un
  /// relais entre appareils date d'avant.
  bool get announcing =>
      _sending == 'start' || _lost == 'start' || _queued?.event == 'start';

  /// Combien de « start » sont partis. Une réponse du serveur demandée avant
  /// que ce nombre ne change date d'avant, elle aussi.
  int get announcements => _announcements;
  int _announcements = 0;

  /// L'image avance, ce que le drapeau d'attente du moteur ne suffit pas à
  /// dire : mpv se dit encore « en tampon » deux secondes après avoir repris.
  bool _moving = false;
  bool _wasWaiting = false;
  Duration? _seen;

  /// Depuis quand la lecture attend, sans être en pause. Null quand elle
  /// avance, ou qu'elle est en pause.
  Duration? _stillSince;

  /// Les envois de journal pendant la séance : un premier au deuxième battement
  /// (de quoi connaître la ligne d'historique), puis toutes les trente secondes.
  /// Avant, le journal ne partait qu'à l'arrêt : une app tuée ou une coupure
  /// réseau juste avant la fermeture laissait la lecture sans aucun journal.
  static const firstFlushBeat = 2;
  static const flushEveryBeats = 6;

  /// La ligne d'historique que le serveur a nommée au premier envoi réussi.
  /// Renvoyée ensuite pour rester rattaché à la même lecture si la séance est
  /// fermée entre-temps, et clé du rejeu sur disque.
  int? _historyId;
  bool _wasPlaying = false;

  /// Le signal d'arrêt part une seule fois, quel que soit le chemin qui y
  /// mène en premier : fin, abandon ou fermeture de l'écran.
  bool _stopped = false;

  /// Le rang de la première ligne de journal de cette lecture.
  ///
  /// Ce qui délimite « les logs de cette séance » dans le tampon commun de
  /// [ClientLog] : la tranche part de là et va jusqu'à l'arrêt. Voir
  /// [ClientLog.since].
  int _logMark = 0;

  /// Marque le début du journal de cette séance.
  void markLogStart() => _logMark = ClientLog.sequence;

  /// Ouvre la séance côté serveur, dès l'ouverture du média.
  ///
  /// Pas à la première image : une lecture qui échoue au démarrage n'aurait
  /// alors pas de séance à qui rattacher son journal — et ce sont précisément
  /// ces journaux-là qu'on vient chercher.
  void open({required int mediaId, required ApiClient apiClient}) {
    _stopped = false;
    _historyId = null;
    _report(mediaId: mediaId, apiClient: apiClient, event: 'start');
    // Les journaux d'une lecture précédente que le serveur n'avait pas reçus.
    unawaited(PendingPlaybackLogs.replay(apiClient));
  }

  /// La progression de ce média appartient à un autre appareil : celui à qui
  /// la lecture est passée, ou celui qui a pris le relais pendant que l'app
  /// n'était plus à l'écran. Tant que ce lecteur ne relit pas, il n'écrit plus
  /// sa position — elle est périmée, et un battement ordinaire l'emporte
  /// toujours côté serveur (voir `progress.go`).
  bool _yielded = false;

  bool get ownsProgress => !_yielded;

  /// Cède la progression jusqu'à la prochaine lecture ([reclaimProgress]).
  void yieldProgress() => _yielded = true;

  /// Le lecteur relit : ce qu'il voit redevient la position qui compte.
  void reclaimProgress() => _yielded = false;

  /// [announce] envoie un « start », qui met en pause ce même titre sur les
  /// autres appareils du compte. Une séance rouverte au retour de l'app à
  /// l'écran ne le fait pas : la TV qu'on rallume n'a pas à couper le
  /// téléphone tant qu'on n'y a pas relancé la lecture.
  void startHeartbeat({
    required int mediaId,
    required ApiClient apiClient,
    bool announce = true,
  }) {
    cancelHeartbeat();
    _stopped = false;
    _failures = 0;
    _live = (mediaId: mediaId, api: apiClient);
    // La séance est déjà ouverte depuis `open()` ; ce second signal ne la
    // duplique pas — le serveur reconnaît la même clé et le même média — il
    // rafraîchit la méthode de lecture, qui n'était pas encore résolue là-bas.
    _report(
        mediaId: mediaId,
        apiClient: apiClient,
        event: announce ? 'start' : 'progress');
    var beat = 0;
    final sleep = SleepDetector(now: _wallClock)..slept();
    _heartbeat = Timer.periodic(progressInterval, (_) {
      // Au réveil d'une veille, ce battement peut partir avant que le lecteur
      // ne se recale (`PlayerDozeGuard`) : sa position date d'avant, et
      // écrite maintenant elle passerait devant ce qu'un autre appareil a lu
      // entre-temps. La progression est cédée jusqu'à la prochaine lecture.
      if (sleep.slept()) {
        _yielded = true;
        return;
      }
      // The activity signal goes out paused too: a film on pause is still
      // someone watching, and the dashboard says so.
      if (++beat % activityEveryBeats == 0 ||
          (_failures < signalTries && !moment().paused)) {
        _report(mediaId: mediaId, apiClient: apiClient);
      }
      // Une pause est le moment où l'on quitte volontiers l'app : le journal
      // part à ce moment-là plutôt que d'attendre le prochain palier.
      final playing = moment().playing;
      if (beat == firstFlushBeat ||
          beat % flushEveryBeats == 0 ||
          (_wasPlaying && !playing)) {
        flushLogs(apiClient);
      }
      _wasPlaying = playing;
      if (playing && !_yielded) {
        _sendProgress(
            mediaId: mediaId, apiClient: apiClient, isFinished: false);
      }
    });
  }

  void cancelHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = null;
    _signalTimer?.cancel();
    _signalTimer = null;
    _lost = null;
    _live = null;
  }

  /// La lecture vient peut-être de changer : pause, reprise, position, tampon.
  ///
  /// À appeler librement, jusqu'à chaque position du moteur. Un signal ne part
  /// que si la lecture ne fait plus ce que le dernier laissait prévoir : c'est
  /// ainsi qu'un saut se reconnaît sur tous les moteurs, sans que chaque
  /// chemin qui déplace la lecture ait à le déclarer.
  void notice() {
    final live = _live;
    final told = _told;
    if (live == null || _stopped) return;
    final now = moment();
    _watchMotion(now);
    if (told == null) return;

    final rate = _rateOf(now);
    final expected = told.moment.position + (_clock() - told.at) * told.rate;
    final drift = now.position - expected;
    final jumped = drift > driftTolerance || drift < -driftTolerance;
    final pending = _lost;
    final retryIn = _retryAt - _clock();
    final lost = retryIn > Duration.zero ? null : pending;
    if (lost == null &&
        !jumped &&
        rate == told.rate &&
        now.paused == told.moment.paused &&
        now.method == told.moment.method &&
        now.quality == told.moment.quality) {
      if (pending != null) _noticeIn(retryIn);
      return;
    }
    final since = _stillSince;
    if (lost == null && !jumped && since != null) {
      final left = stallGrace - (_clock() - since);
      if (left > Duration.zero) return _noticeIn(left);
    }
    final left = signalGap - (_clock() - told.at);
    if (left > Duration.zero) return _noticeIn(left);
    _report(
        mediaId: live.mediaId, apiClient: live.api, event: lost ?? 'progress');
  }

  /// Relit la lecture plus tard, au lieu d'envoyer maintenant. Ce qui sera
  /// revenu à sa place d'ici là n'enverra rien.
  void _noticeIn(Duration delay) {
    _signalTimer ??= Timer(delay, () {
      _signalTimer = null;
      notice();
    });
  }

  void _watchMotion(PlaybackMoment now) {
    final step = now.position - (_seen ?? now.position);
    _seen = now.position;
    if (!now.waiting) {
      _moving = true;
    } else if (!_wasWaiting) {
      _moving = false;
    } else if (step > Duration.zero && step < _stepLimit) {
      _moving = true;
    } else if (step != Duration.zero) {
      _moving = false;
    }
    _wasWaiting = now.waiting;
    final still = !now.paused && _rateOf(now) == 0;
    _stillSince = still ? (_stillSince ?? _clock()) : null;
  }

  /// Le rythme auquel la position avance. Nul en pause, et pendant que le
  /// moteur attend : le temps du tableau de bord attend avec lui.
  double _rateOf(PlaybackMoment now) =>
      now.paused || !now.playing || !_moving ? 0 : now.speed;

  /// Annonce que la lecture reprend ici : le serveur met en pause, chez les
  /// autres appareils du compte, ce même titre (voir `playback_handoff.go`).
  void announceHere({required int mediaId, required ApiClient apiClient}) {
    _report(mediaId: mediaId, apiClient: apiClient, event: 'start');
  }

  /// Ferme la séance, son journal avec elle.
  void stop({required int mediaId, required ApiClient apiClient}) {
    _report(mediaId: mediaId, apiClient: apiClient, event: 'stop');
  }

  /// Fait monter le journal sans attendre l'arrêt de la séance.
  ///
  /// Une séance qui ne bat plus est balayée côté serveur au bout d'une minute,
  /// et sa ligne d'historique disparaît avec elle si aucun journal d'erreur n'y
  /// est attaché. Or un démarrage abandonné n'a pas de battement — il n'a
  /// jamais commencé — et quelqu'un qui lit le message d'erreur avant de fermer
  /// l'écran met volontiers plus d'une minute. Attendre la fermeture perdait
  /// donc précisément les journaux pour lesquels tout ceci existe.
  void flushLogs(ApiClient? apiClient) {
    if (apiClient == null || _stopped) return;
    unawaited(_uploadSession(apiClient, last: false));
  }

  /// Arrête le battement, ferme la séance et envoie la dernière position.
  Future<void> finish({
    required int mediaId,
    required ApiClient apiClient,
    bool isFinished = false,
  }) async {
    cancelHeartbeat();
    _report(mediaId: mediaId, apiClient: apiClient, event: 'stop');
    if (_yielded) return;

    final now = moment();
    if (now.position.inSeconds > 0) {
      final finalIsFinished = isFinished ||
          countsAsWatched(
              positionSeconds: now.position.inSeconds,
              durationSeconds: now.durationSeconds);
      await _sendProgress(
          mediaId: mediaId, apiClient: apiClient, isFinished: finalIsFinished);
    }
  }

  /// L'app a quitté l'écran : dernière position, fin de séance, puis la
  /// progression est cédée à qui lira entre-temps. Voir `PlayerAwayGuard`.
  Future<void> suspend({required int mediaId, required ApiClient apiClient}) {
    // `finish` décide d'envoyer la position avant sa première attente : céder
    // juste après la laisse partir une dernière fois, et plus ensuite.
    final done = finish(mediaId: mediaId, apiClient: apiClient);
    _yielded = true;
    return done;
  }

  /// Tells the server what this player is doing, for its dashboard and
  /// history. Best effort: an older server has no such route, and playback
  /// never waits on it.
  void _report({
    required int mediaId,
    required ApiClient apiClient,
    String event = 'progress',
  }) {
    if (_stopped) return;
    if (event == 'start') _announcements++;
    final before = _inFlight;
    if (event != 'stop' && before != null) {
      // Un « start » en attente le reste : c'est lui qui met en pause ce titre
      // sur les autres appareils. L'instant, lui, se relira à l'envoi.
      _queued = (
        mediaId: mediaId,
        api: apiClient,
        event: _queued?.event == 'start' ? 'start' : event,
      );
      return;
    }
    // Figé maintenant : ce qui suit peut partir après un aller-retour réseau,
    // et le rapport doit décrire l'instant de l'arrêt, pas celui de l'envoi.
    final now = moment();
    _watchMotion(now);
    final rate = _rateOf(now);
    // Un « start » perdu se redit en « start », même par un battement.
    final sent = event == 'progress' && _lost == 'start' ? 'start' : event;
    _lost = null;
    _sending = sent;
    _told = (at: _clock(), moment: now, rate: rate);
    final beat = _live == null
        ? openingBeat
        : now.paused
            ? progressInterval * activityEveryBeats
            : progressInterval;
    Future<void> send() async {
      try {
        await apiClient
            .reportPlayback(
              mediaId: mediaId,
              positionSeconds: now.position.inSeconds,
              durationSeconds: now.durationSeconds,
              paused: now.paused,
              playMethod: now.method,
              quality: now.quality,
              event: sent,
              pace: PlaybackPace(
                position: now.position,
                rate: rate,
                beat: beat,
                playId: playId,
              ),
            )
            .timeout(_signalTimeout);
        _failures = 0;
      } catch (_) {
        // Un signal perdu n'arrête pas la lecture. Il se redit tant que la
        // séance est ouverte et que le serveur n'est pas tenu pour injoignable.
        _failures++;
        if (sent == 'stop' ||
            _live == null ||
            _stopped ||
            _failures >= signalTries) {
          return;
        }
        final delay = _failures == 1 ? signalGap : progressInterval;
        _lost = sent;
        _retryAt = _clock() + delay;
        _noticeIn(delay);
      }
    }

    // Le journal part avec le dernier signal, et **avant** lui : le serveur le
    // rattache à la séance encore ouverte, et c'est ce signal-là qui la ferme.
    // L'ordre inverse écrirait dans le vide une fois sur deux. Un signal encore
    // en route passe avant aussi : arrivé après, il rouvrirait la séance.
    if (event == 'stop') {
      _stopped = true;
      _queued = null;
      _signalTimer?.cancel();
      _signalTimer = null;
      _post(() async {
        try {
          await Future.wait([
            // Trop lent, il continue derrière : le serveur l'accepte encore,
            // rattaché à sa ligne par [_historyId].
            _uploadSession(apiClient, last: true)
                .timeout(logsTimeout, onTimeout: () {}),
            if (before != null) before,
          ]);
        } finally {
          await send();
        }
      });
      return;
    }
    _post(send);
  }

  /// Envoie, et sert ensuite ce qui attendait derrière.
  void _post(Future<void> Function() send) {
    late final Future<void> mine;
    mine = send().whenComplete(() {
      if (!identical(_inFlight, mine)) return;
      _inFlight = null;
      _sending = null;
      final queued = _queued;
      _queued = null;
      if (queued == null) return;
      _report(
          mediaId: queued.mediaId, apiClient: queued.api, event: queued.event);
    });
    _inFlight = mine;
    unawaited(mine);
  }

  /// Envoie au serveur ce que cette séance a écrit et ce qu'elle a mesuré.
  ///
  /// Le serveur réécrit la ligne à chaque envoi plutôt que d'en empiler
  /// (`ON CONFLICT DO UPDATE`, voir `playback_logs.go`) : envoyer deux fois ne
  /// duplique rien, le second envoi remplace simplement le premier, plus
  /// complet puisque plus tardif.
  ///
  /// [last] déclenche un dernier relevé avant le résumé. Ce qui s'est passé
  /// depuis le dernier échantillon compte autant que le reste — c'est souvent
  /// là que la lecture s'est dégradée.
  Future<void> _uploadSession(ApiClient apiClient, {required bool last}) async {
    final summary = last ? await stats.finish() : stats.summary;
    final lines = ClientLog.since(_logMark);
    if (lines.isEmpty && summary.isEmpty) return;
    final statsJson = summary.isEmpty ? null : summary.toJson();
    try {
      final id = await apiClient.uploadPlaybackLogs(
        lines,
        stats: statsJson,
        historyId: _historyId,
      );
      _historyId = id ?? _historyId;
      if (_historyId != null) await PendingPlaybackLogs.discard(_historyId!);
    } catch (_) {
      // Un serveur plus ancien n'a pas cette route, et une lecture ne dépend
      // pas de son journal. Mais un échec réseau ne doit pas le perdre : la
      // tranche est gardée sur disque et rejouée au prochain lancement.
      final id = _historyId;
      if (id != null) await PendingPlaybackLogs.save(id, lines, statsJson);
    }
  }

  Future<void> _sendProgress({
    required int mediaId,
    required ApiClient apiClient,
    required bool isFinished,
  }) async {
    final now = moment();
    final posSeconds = now.position.inSeconds;
    final durSeconds = now.durationSeconds;
    if (posSeconds <= 0) return;

    // Une vidéo de l'appareil ne regarde que lui : le disque, et rien d'autre.
    if (isDeviceVideoId(mediaId)) {
      await DeviceLibrary.instance.recordProgress(
        id: mediaId,
        positionSeconds: posSeconds,
        durationSeconds: durSeconds,
        isFinished: isFinished,
      );
      return;
    }

    // Le serveur d'abord, le disque ensuite — et le disque dans tous les cas.
    //
    // C'est ce qui rend le hors ligne transparent : un épisode téléchargé garde
    // son avancement dans le manifeste, marqué à resynchroniser tant que le
    // serveur ne l'a pas accepté. Au retour de la connexion, le rejeu le porte
    // et l'épisode apparaît vu partout ailleurs, sans que le lecteur ait eu à
    // savoir s'il y avait du réseau.
    var synced = false;
    var resolvedFinished = isFinished;
    try {
      resolvedFinished = await apiClient.sendProgress(
        mediaId: mediaId,
        currentPositionSeconds: posSeconds,
        duration: durSeconds,
        isFinished: isFinished,
        clientUpdatedAt: DateTime.now().toUtc(),
      );
      synced = true;
    } catch (e) {
      debugPrint(
          "Player: failed to sync progress: ${redactPlaybackDiagnostic(e)}");
    }

    // The old server may answer after a relay changed the download catalog.
    if (apiClient.servers.active?.id != apiClient.accountId) return;
    await DownloadManager.instance.recordProgress(
      mediaId: mediaId,
      positionSeconds: posSeconds,
      durationSeconds: durSeconds,
      isFinished: resolvedFinished,
      syncedWithServer: synced,
    );
  }
}
