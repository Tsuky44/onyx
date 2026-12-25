import 'dart:async';

import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../models/app_download.dart';
import '../../services/api_client.dart';
import '../../screens/shell/mobile_bottom_nav.dart';
import '../../services/app_updater.dart';
import '../../services/player_presence.dart';
import '../../theme/app_motion.dart';
import '../../tv/tv_mode.dart';
import '../../utils/app_platform.dart';
import '../../utils/download_speed.dart';
import '../../utils/format.dart';
import '../../utils/responsive.dart';
import '../../l10n/tr.dart';
import 'app_update_pill.dart';
import 'notices/notice_floor.dart';
import 'onyx_dialog.dart';
import '../../theme/app_icons.dart';

/// Walks the user through an in-place update: download, unpack, restart.
///
/// With [autoStart], the whole thing runs on its own — the app was found out
/// of date against the server, so the download starts immediately and the
/// restart follows a short countdown once it is ready, instead of waiting on
/// a click at every step. The countdown can still be called off: postponing
/// keeps the running version.
///
/// Hors téléviseur, rien ne bloque l'écran : la mise à jour est une pilule
/// posée dans un coin ([AppUpdatePill]), par-dessus toutes les pages, et l'on
/// continue de se servir d'Onyx pendant qu'elle travaille (ADR
/// 2026-12-07-fytroz-la-mise-a-jour-est-une-pilule). Elle s'efface tant
/// qu'un lecteur est ouvert et ne redémarre jamais l'app pendant un film.
/// Un téléviseur garde le dialogue : une télécommande n'atteint pas une forme
/// posée hors de toute page.
///
/// Le futur se termine quand la pilule ou le dialogue s'en va. Un second
/// appel pendant qu'elle est là rend le même futur : une seule mise à jour à
/// la fois.
Future<void> showAppUpdateDialog(
  BuildContext context, {
  required AppDownload download,
  bool autoStart = false,
}) {
  final showing = _showing;
  if (showing != null) return showing;
  final api = context.read<ApiClient>();

  if (TvMode.isTv) {
    return _showing = showOnyxDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => _AppUpdateDialog(
        api: api,
        download: download,
        autoStart: autoStart,
        modal: true,
        onDismiss: () => Navigator.of(dialogContext).pop(),
      ),
    ).whenComplete(() => _showing = null);
  }

  final overlay = Overlay.of(context, rootOverlay: true);
  final done = Completer<void>();
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => _AppUpdateDialog(
      api: api,
      download: download,
      autoStart: autoStart,
      modal: false,
      onDismiss: () {
        if (done.isCompleted) return;
        entry.remove();
        entry.dispose();
        done.complete();
      },
    ),
  );
  overlay.insert(entry);
  return _showing = done.future.whenComplete(() => _showing = null);
}

/// La mise à jour à l'écran, s'il y en a une.
Future<void>? _showing;

enum _Step { idle, downloading, installing, ready, restarting, failed }

class _AppUpdateDialog extends StatefulWidget {
  final ApiClient api;
  final AppDownload download;
  final bool autoStart;

  /// Vrai sur un téléviseur : un dialogue qui tient le focus. Faux : la
  /// pilule, qui laisse l'app utilisable.
  final bool modal;

  /// Retire le dialogue ou la pilule de l'écran.
  final VoidCallback onDismiss;

  const _AppUpdateDialog({
    required this.api,
    required this.download,
    required this.modal,
    required this.onDismiss,
    this.autoStart = false,
  });

  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  _Step _step = _Step.idle;
  double? _progress;
  String? _error;
  PreparedUpdate? _prepared;
  CancelToken? _cancel;
  String? _workDir;

  /// Les octets reçus et attendus, et leur débit : la ligne sous
  /// « Téléchargement… ».
  int _received = 0;
  int _total = 0;
  final DownloadSpeedMeter _speed = DownloadSpeedMeter();

  /// La pilule s'efface avant d'être retirée : plus rien ne doit démarrer.
  bool _leaving = false;

  /// Un lecteur est ouvert : la pilule se cache et le décompte attend.
  bool _playerOpen = false;

  /// Le décompte a été annulé à la main : il ne repart pas tout seul.
  bool _countdownDeclined = false;

  /// Seconds left before an auto-detected update restarts on its own once
  /// ready, or null when no countdown is running (a manually opened dialog
  /// still waits on "Redémarrer maintenant").
  int? _autoRestartIn;
  Timer? _autoRestartTimer;
  static const _autoRestartDelay = 10;

  /// Essais de téléchargement avant d'afficher l'échec.
  static const _downloadAttempts = 3;

  @override
  void initState() {
    super.initState();
    if (!widget.modal) {
      _playerOpen = PlayerPresence.isOpen();
      PlayerPresence.open.addListener(_onPlayerPresence);
    }
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _start());
    }
  }

  /// Le lecteur s'annonce depuis son `initState` et son `dispose` : la
  /// pilule attend la fin de l'image pour se redessiner.
  void _onPlayerPresence() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final open = PlayerPresence.isOpen();
      if (open == _playerOpen) return;
      setState(() => _playerOpen = open);
      if (open) {
        // Un film commence pendant le décompte : il s'arrête, et reprendra
        // du début quand le lecteur se fermera.
        _autoRestartTimer?.cancel();
        if (_autoRestartIn != null) setState(() => _autoRestartIn = null);
      } else {
        _maybeStartCountdown();
      }
    });
  }

  @override
  void dispose() {
    // Closing mid-download stops it; a half-written installer is worthless, so
    // the whole scratch directory goes with it.
    if (!widget.modal) PlayerPresence.open.removeListener(_onPlayerPresence);
    _cancel?.cancel();
    _autoRestartTimer?.cancel();
    if (_prepared == null) _discardWorkDir();
    super.dispose();
  }

  void _discardWorkDir() {
    final dir = _workDir;
    _workDir = null;
    if (dir != null) AppUpdater.discardWorkDir(dir);
  }

  Future<void> _start() async {
    if (_leaving) return;
    final api = widget.api;
    setState(() {
      _step = _Step.downloading;
      _progress = null;
      _error = null;
      _received = 0;
      _total = 0;
      _countdownDeclined = false;
    });
    _speed.reset();

    try {
      _discardWorkDir();
      final workDir = await AppUpdater.createWorkDir();
      _workDir = workDir;
      final archive = '$workDir/${widget.download.localFileName}';
      final cancel = CancelToken();
      _cancel = cancel;

      // Juste après une nouvelle version, le serveur peut encore être en train
      // de tirer le paquet de GitHub ; un reverse proxy coupe parfois une
      // réponse restée muette. Le serveur garde ce téléchargement en cours, donc
      // un nouvel essai le rejoint : on en refait quelques-uns avant d'afficher
      // une erreur.
      for (var attempt = 1;; attempt++) {
        try {
          await api.downloadAppArtifact(
            widget.download,
            archive,
            cancelToken: cancel,
            onReceiveProgress: (received, total) {
              if (!mounted || total <= 0) return;
              _speed.add(received);
              setState(() {
                _received = received;
                _total = total;
                _progress = received / total;
              });
            },
          );
          break;
        } on DioException catch (e) {
          if (CancelToken.isCancel(e) || attempt >= _downloadAttempts) rethrow;
          await Future<void>.delayed(Duration(seconds: 5 * attempt));
          if (!mounted || cancel.isCancelled) return;
          _speed.reset();
          setState(() => _progress = null);
        }
      }
      _cancel = null;
      if (!mounted) return;

      setState(() {
        _step = _Step.installing;
        _progress = null;
      });
      final prepared = await AppUpdater.prepare(
        archivePath: archive,
        workDir: workDir,
        version: widget.download.version,
      );
      if (!mounted || _leaving) {
        await prepared.discard();
        return;
      }
      setState(() {
        _prepared = prepared;
        _step = _Step.ready;
      });
      _maybeStartCountdown();
    } on DioException catch (e) {
      if (CancelToken.isCancel(e)) return;
      _fail(tr('Téléchargement interrompu. Vérifiez la connexion au serveur.'));
    } on UpdateException catch (e) {
      _fail(e.message);
    } catch (_) {
      _fail(tr('La mise à jour a échoué.'));
    }
  }

  void _fail(String message) {
    _discardWorkDir();
    if (!mounted) return;
    setState(() {
      _step = _Step.failed;
      _error = message;
    });
  }

  Future<void> _restart() async {
    final prepared = _prepared;
    if (prepared == null || _step == _Step.restarting) return;
    _autoRestartTimer?.cancel();
    // La pilule se referme en rond le temps que l'app s'en aille.
    setState(() {
      _autoRestartIn = null;
      _step = _Step.restarting;
    });
    try {
      await AppUpdater.applyAndRestart(prepared);
    } on UpdateException catch (e) {
      // L'installeur Android n'a pas pu s'ouvrir : sa raison est lisible.
      _prepared = null;
      _fail(e.message);
      return;
    } catch (_) {
      // The helper never started (Windows updater missing or blocked): the
      // app is still running, so say so instead of hanging on this dialog.
      _prepared = null;
      _fail(tr('Impossible de lancer la mise à jour.'));
      return;
    }
    // Desktop never reaches here — the helper it just launched is waiting on
    // this process to exit. Android does: its installer takes over the
    // screen on its own, so the dialog underneath is just clutter once that
    // handoff has happened.
    if (mounted) _dismiss();
  }

  /// Retire la mise à jour de l'écran : le dialogue d'un coup, la pilule
  /// après son fondu.
  void _dismiss() {
    // Cachée sous un lecteur, la pilule n'a pas de fondu à finir.
    if (widget.modal || _playerOpen) {
      widget.onDismiss();
      return;
    }
    if (_leaving) return;
    setState(() => _leaving = true);
  }

  /// Lance le décompte d'une mise à jour trouvée toute seule, sauf pendant
  /// un film et sauf si on l'a déjà annulé.
  void _maybeStartCountdown() {
    if (!widget.autoStart || _step != _Step.ready) return;
    if (_playerOpen || _countdownDeclined || _leaving) return;
    if (_autoRestartTimer?.isActive ?? false) return;
    _startAutoRestartCountdown();
  }

  /// Counts down to an unattended restart once an auto-detected update is
  /// ready. Cancelling the dialog (`_close`) or the countdown's own button
  /// stops it — the app never restarts without this having run to zero.
  void _startAutoRestartCountdown() {
    setState(() => _autoRestartIn = _autoRestartDelay);
    _autoRestartTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final remaining = (_autoRestartIn ?? 1) - 1;
      if (remaining <= 0) {
        timer.cancel();
        _restart();
        return;
      }
      setState(() => _autoRestartIn = remaining);
    });
  }

  void _cancelAutoRestart() {
    _autoRestartTimer?.cancel();
    setState(() {
      _autoRestartIn = null;
      _countdownDeclined = true;
    });
  }

  /// Leaving with an update already unpacked would strand a few hundred MB in
  /// the temp directory, so drop it — it is re-downloaded next time.
  Future<void> _close() async {
    final prepared = _prepared;
    _autoRestartTimer?.cancel();
    // La pilule met un instant à s'effacer : le téléchargement s'arrête tout
    // de suite, pas à son démontage.
    _cancel?.cancel();
    _dismiss();
    await prepared?.discard();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.modal) return _buildPill(context);
    return OnyxDialog(
      title: _title(),
      icon: _step == _Step.failed ? AppIcons.info : AppIcons.download,
      message: _message(),
      content: (_step == _Step.downloading || _step == _Step.installing)
          ? ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: _step == _Step.downloading ? _progress : null,
                minHeight: 6,
                backgroundColor: Colors.white.withValues(alpha: 0.08),
              ),
            )
          : null,
      actions: _actions(),
    );
  }

  String _title() {
    switch (_step) {
      case _Step.downloading:
        return tr('Téléchargement…');
      case _Step.installing:
        return tr('Installation…');
      case _Step.ready:
        return tr('Mise à jour prête');
      case _Step.restarting:
        return tr('Redémarrage…');
      case _Step.failed:
        return tr('Mise à jour impossible');
      case _Step.idle:
        return tr('Mise à jour disponible');
    }
  }

  String _message() {
    final version = widget.download.version;
    switch (_step) {
      case _Step.downloading:
        final percent = _progress == null
            ? ''
            : ' — ${(_progress! * 100).toStringAsFixed(0)} %';
        return tr('Récupération de la version {0}{1}', [version, percent]);
      case _Step.installing:
        return tr('Préparation des fichiers. Onyx reste utilisable.');
      case _Step.ready:
      case _Step.restarting:
        final countdown = _autoRestartIn;
        final base = AppPlatform.isAndroid
            ? tr(
                'Prêt à installer la version {0}. Android va demander une '
                'confirmation.',
                [version],
              )
            : tr(
                'Onyx va se fermer, s’installer en version {0}, puis se rouvrir.',
                [version],
              );
        if (countdown == null) return base;
        return tr('{0} Ouverture automatique dans {1}s…', [base, countdown]);
      case _Step.failed:
        return _error ?? tr('La mise à jour a échoué.');
      case _Step.idle:
        final size = widget.download.formattedSize;
        final action = AppPlatform.isAndroid
            ? tr(
                'Onyx la télécharge, puis Android demandera de confirmer '
                'l’installation.',
              )
            : tr('Onyx la télécharge, l’installe et redémarre tout seul.');
        return tr('La version {0} est disponible{1}. {2}', [
          version,
          size.isEmpty ? '' : ' ($size)',
          action,
        ]);
    }
  }

  List<OnyxDialogAction> _actions() {
    switch (_step) {
      case _Step.idle:
        return [
          OnyxDialogAction(label: tr('Plus tard'), onPressed: _close),
          OnyxDialogAction(
            label: tr('Mettre à jour'),
            primary: true,
            onPressed: _start,
          ),
        ];
      case _Step.downloading:
      case _Step.installing:
        return [OnyxDialogAction(label: tr('Annuler'), onPressed: _close)];
      case _Step.restarting:
        return const [];
      case _Step.ready:
        return [
          OnyxDialogAction(
            label: _autoRestartIn != null ? tr('Annuler') : tr('Plus tard'),
            onPressed: _autoRestartIn != null ? _cancelAutoRestart : _close,
          ),
          OnyxDialogAction(
            label: AppPlatform.isAndroid
                ? tr('Installer maintenant')
                : tr('Redémarrer maintenant'),
            primary: true,
            onPressed: _restart,
          ),
        ];
      case _Step.failed:
        return [
          OnyxDialogAction(label: tr('Fermer'), onPressed: _close),
          OnyxDialogAction(
            label: tr('Réessayer'),
            primary: true,
            onPressed: _start,
          ),
        ];
    }
  }

  // ---------------------------------------------------------------------
  // La pilule (hors téléviseur)

  Widget _buildPill(BuildContext context) {
    final countdown = _autoRestartIn;
    final (secondary, primary) = _pillActions();
    return _PillHost(
      hidden: _playerOpen,
      leaving: _leaving,
      onGone: widget.onDismiss,
      child: AppUpdatePill(
        stage: switch (_step) {
          _Step.idle => AppUpdatePillStage.offer,
          _Step.downloading || _Step.installing => AppUpdatePillStage.working,
          _Step.ready => AppUpdatePillStage.ready,
          _Step.restarting => AppUpdatePillStage.restarting,
          _Step.failed => AppUpdatePillStage.failed,
        },
        title: _step == _Step.idle
            ? tr('Onyx {0} est disponible', [widget.download.version])
            : _title(),
        message: _pillMessage(),
        progress: _step == _Step.installing ? 1 : _progress,
        countdown: countdown,
        countdownTotal: _autoRestartDelay,
        secondary: secondary,
        primary: primary,
        onCancel: _close,
      ),
    );
  }

  /// La ligne sous le titre. Plus courte que le message du dialogue : la
  /// pilule n'a qu'une ligne, la carte deux.
  String _pillMessage() {
    switch (_step) {
      case _Step.idle:
        final size = widget.download.formattedSize;
        final action = AppPlatform.isAndroid
            ? tr('Android demandera de confirmer l’installation.')
            : tr('Installation et redémarrage automatiques.');
        return size.isEmpty ? action : tr('{0} · {1}', [size, action]);
      case _Step.downloading:
        return _downloadLine();
      case _Step.installing:
        return tr('Préparation des fichiers…');
      case _Step.ready:
        final countdown = _autoRestartIn;
        if (AppPlatform.isAndroid) {
          return countdown == null
              ? tr('Android demandera de confirmer l’installation.')
              : tr('Installation dans {0} s', [countdown]);
        }
        return countdown == null
            ? tr('Onyx se ferme, s’installe, puis se rouvre.')
            : tr('Redémarrage dans {0} s', [countdown]);
      case _Step.restarting:
        return '';
      case _Step.failed:
        return _error ?? tr('La mise à jour a échoué.');
    }
  }

  /// « 4 Mo/s · 30 Mo sur 61 Mo · 8 s » : le débit d'abord, c'est lui qu'on
  /// regarde ; le temps restant en dernier, c'est lui qu'une pilule étroite
  /// coupe.
  String _downloadLine() {
    if (_total <= 0) return tr('Version {0}', [widget.download.version]);
    final done =
        tr('{0} sur {1}', [formatBytes(_received), formatBytes(_total)]);
    final speed = _speed.bytesPerSecond;
    if (speed == null) return done;
    final line =
        tr('{0} · {1}', [tr('{0}/s', [formatBytes(speed.round())]), done]);
    final left = _speed.remaining(_received, _total);
    if (left == null) return line;
    final time = left.inSeconds < 60
        ? tr('{0} s', [left.inSeconds])
        : tr('{0} min', [(left.inSeconds / 60).ceil()]);
    return tr('{0} · {1}', [line, time]);
  }

  (AppUpdatePillAction?, AppUpdatePillAction?) _pillActions() {
    final actions = _actions();
    AppUpdatePillAction of(OnyxDialogAction action) => AppUpdatePillAction(
          label: action.label,
          onPressed: () => action.onPressed?.call(),
        );
    if (actions.length < 2) return (null, null);
    return (of(actions[0]), of(actions[1]));
  }
}

/// Pose la pilule dans son coin, par-dessus toutes les pages : en bas à
/// droite d'un grand écran, au-dessus de la barre d'onglets d'un téléphone.
///
/// Elle ne prend que sa place : le reste de l'écran reçoit les gestes.
class _PillHost extends StatelessWidget {
  const _PillHost({
    required this.hidden,
    required this.leaving,
    required this.onGone,
    required this.child,
  });

  /// Un lecteur est ouvert : rien ne se pose sur un film.
  final bool hidden;

  /// La pilule s'efface, puis [onGone] la retire.
  final bool leaving;
  final VoidCallback onGone;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final compact = AppLayout.isCompact(context);
    final bottom = compact
        ? MobileBottomNav.bottomFor(media.padding) +
            MobileBottomNav.height +
            12 +
            media.viewInsets.bottom
        : 24 + media.padding.bottom;
    return Align(
      alignment: compact ? Alignment.bottomCenter : Alignment.bottomRight,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, compact ? 16 : 24, bottom),
        child: Visibility(
          visible: !hidden,
          maintainState: true,
          child: IgnorePointer(
            ignoring: leaving,
            child: AnimatedOpacity(
              opacity: leaving ? 0 : 1,
              duration: AppMotion.fade(context),
              curve: AppMotion.curve,
              onEnd: () {
                if (leaving) onGone();
              },
              child: NoticeFloor(child: child),
            ),
          ),
        ),
      ),
    );
  }
}
