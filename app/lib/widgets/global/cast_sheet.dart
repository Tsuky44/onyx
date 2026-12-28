import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:onyx_player_apple/onyx_player_apple.dart';

import '../../l10n/tr.dart';
import '../../services/api_client.dart';
import '../../services/cast/airplay_receiver.dart';
import '../../services/cast/cast_playback.dart';
import '../../services/cast/cast_preparation.dart';
import '../../services/cast/cast_receiver.dart';
import '../../services/cast/cast_support.dart';
import '../../services/cast/google_cast_backend.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_type.dart';
import '../../utils/screen_time_refusal.dart';
import 'adaptive_panel.dart';
import 'device_picker_row.dart';

/// « Diffuser sur… » : les téléviseurs sans Onyx du réseau, Chromecast et, sur
/// iPhone, les écrans AirPlay. Toucher un téléviseur y lance [media] ; toucher
/// « AirPlay » ouvre la liste d'Apple, et l'écran qu'on y choisit lance [media]
/// de lui-même. La feuille rend alors la diffusion commencée.
///
/// [startSeconds] est lu au moment du choix : depuis le lecteur, la seconde où
/// il en est. [onStarting] part dès que l'écran est choisi, avant qu'il ne
/// lise : le lecteur du téléphone se tait. Voir les ADR
/// 2026-12-08-fytroz-diffusion-cast-et-airplay et
/// 2026-12-28-fytroz-airplay-se-choisit-puis-part-aussitot.
Future<CastPlayback?> showCastSheet(
  BuildContext context, {
  required ApiClient api,
  required CastMedia media,
  required int Function() startSeconds,
  int? audioIndex,
  String? subtitleLang,
  VoidCallback? onStarting,
  BuildContext? anchor,
}) {
  return showAdaptivePanel<CastPlayback>(
    context,
    anchor: anchor,
    centered: anchor == null,
    width: 420,
    estimatedHeight: 420,
    sheetColor: AppColors.surfaceElevated,
    dragHandle: true,
    builder: (_) => CastSheet(
      api: api,
      media: media,
      startSeconds: startSeconds,
      audioIndex: audioIndex,
      subtitleLang: subtitleLang,
      onStarting: onStarting,
    ),
  );
}

class CastSheet extends StatefulWidget {
  const CastSheet({
    super.key,
    required this.api,
    required this.media,
    required this.startSeconds,
    this.audioIndex,
    this.subtitleLang,
    this.onStarting,
    this.chromecasts,
    this.airPlay,
    this.connect,
    this.showAirPlayPicker,
  });

  final ApiClient api;
  final CastMedia media;
  final int Function() startSeconds;
  final int? audioIndex;
  final String? subtitleLang;
  final VoidCallback? onStarting;

  /// Les Chromecast du réseau ; par défaut, ceux de Google Cast. Les tests
  /// donnent les leurs.
  final Stream<List<CastDevice>>? chromecasts;

  /// L'état de la sortie AirPlay ; par défaut, celui de l'iPhone, et rien
  /// ailleurs.
  final Stream<AirPlayStatus>? airPlay;

  /// Se connecte à un téléviseur ; par défaut, par son protocole.
  final Future<CastReceiver> Function(CastDevice device)? connect;

  /// Ouvre la liste AirPlay ; faux si elle ne s'est pas ouverte. Par défaut,
  /// celle du système.
  final Future<bool> Function()? showAirPlayPicker;

  @override
  State<CastSheet> createState() => _CastSheetState();
}

class _CastSheetState extends State<CastSheet> {
  /// Au-delà, « recherche » devient « aucun » : un Chromecast répond en une
  /// à deux secondes sur un réseau qui le laisse passer.
  static const Duration _searchFor = Duration(seconds: 8);

  StreamSubscription<List<CastDevice>>? _chromecastWatch;
  StreamSubscription<AirPlayStatus>? _airPlayWatch;
  Timer? _searchTimer;
  List<CastDevice> _chromecasts = const [];
  String? _airPlayRoute;

  /// La liste AirPlay est ouverte, et l'écran qui servait à son ouverture : le
  /// prochain, s'il est différent, est celui que l'on vient d'y choisir.
  bool _picking = false;
  bool _awaitsRoute = false;
  String? _routeBefore;

  /// iOS n'a pas ouvert la liste : il faut toucher son bouton.
  bool _pickerRefused = false;

  late final CastPreparation _preparation = CastPreparation(
    api: widget.api,
    mediaId: widget.media.id,
    audioIndex: widget.audioIndex,
    subtitleLang: widget.subtitleLang,
  );
  bool _searching = true;
  CastDevice? _starting;
  String? _error;

  @override
  void initState() {
    super.initState();
    _preparation.warm();
    _chromecastWatch =
        (widget.chromecasts ?? GoogleCastBackend.devices()).listen(
      (devices) {
        if (mounted) setState(() => _chromecasts = devices);
      },
      onError: (Object error) {
        debugPrint('CastSheet: discovery: $error');
        if (mounted) setState(() => _searching = false);
      },
    );
    final airPlay =
        widget.airPlay ?? (CastSupport.airPlay ? OnyxAirPlay.statuses : null);
    _airPlayWatch = airPlay?.listen(
      _onAirPlay,
      onError: (Object error) => debugPrint('CastSheet: airplay: $error'),
    );
    _searchTimer = Timer(_searchFor, () {
      if (mounted) setState(() => _searching = false);
    });
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    unawaited(_chromecastWatch?.cancel());
    unawaited(_airPlayWatch?.cancel());
    if (widget.chromecasts == null) {
      unawaited(GoogleCastBackend.stopDiscovery());
    }
    unawaited(_preparation.dispose());
    // Rien ne part en AirPlay : ce qui était chargé d'avance s'en va, et le
    // lecteur du téléphone retrouve le droit à cette sortie. `_starting` reste
    // posé une fois la diffusion lancée.
    if (CastSupport.airPlay &&
        _starting?.kind != CastKind.airplay &&
        !_airPlayRunning) {
      unawaited(OnyxAirPlay.stop());
    }
    super.dispose();
  }

  void _onAirPlay(AirPlayStatus status) {
    if (!mounted) return;
    final route = status.route;
    if (status.picking && !_picking) {
      _awaitsRoute = true;
      _routeBefore = _airPlayRoute;
      unawaited(_prepareAirPlay());
    }
    setState(() {
      _picking = status.picking;
      _airPlayRoute = route;
    });
    if (_awaitsRoute && route != null && route != _routeBefore) {
      _awaitsRoute = false;
      unawaited(_start(_airPlayDevice(route)));
    }
  }

  /// Une diffusion AirPlay tourne déjà : son lecteur ne se touche pas d'ici.
  static bool get _airPlayRunning =>
      CastPlayback.current.value?.receiver.kind == CastKind.airplay;

  static CastDevice _airPlayDevice(String route) =>
      CastDevice(id: route, name: route, kind: CastKind.airplay);

  /// Pendant que l'on choisit l'écran, le serveur ouvre la session et l'iPhone
  /// en charge le début.
  Future<void> _prepareAirPlay() async {
    final url = await _preparation.openSession(
        CastKind.airplay, widget.startSeconds());
    // Déjà choisi : la diffusion charge la session elle-même.
    if (url == null || !mounted || !CastSupport.airPlay) return;
    if (_starting != null || _airPlayRunning) return;
    try {
      await OnyxAirPlay.prepare(url);
    } catch (error) {
      // La diffusion chargera la session elle-même, un peu plus tard.
      debugPrint('CastSheet: airplay prepare: $error');
    }
  }

  Future<void> _openAirPlayPicker() async {
    var opened = false;
    try {
      opened = await (widget.showAirPlayPicker ?? OnyxAirPlay.showPicker)();
    } catch (error) {
      debugPrint('CastSheet: airplay picker: $error');
    }
    if (mounted) setState(() => _pickerRefused = !opened);
  }

  Future<CastReceiver> _connect(CastDevice device) {
    final custom = widget.connect;
    if (custom != null) return custom(device);
    return switch (device.kind) {
      CastKind.chromecast => GoogleCastBackend.connect(device),
      CastKind.airplay => Future.value(AirPlayReceiver(device.name)),
    };
  }

  Future<void> _start(CastDevice device) async {
    if (_starting != null) return;
    setState(() {
      _starting = device;
      _error = null;
    });
    widget.onStarting?.call();
    try {
      final receiver = await _connect(device);
      final playback = await CastPlayback.start(
        api: widget.api,
        receiver: receiver,
        media: widget.media,
        startSeconds: widget.startSeconds(),
        audioIndex: widget.audioIndex,
        subtitleLang: widget.subtitleLang,
        preparation: _preparation,
      );
      if (mounted) Navigator.of(context).pop(playback);
    } catch (error) {
      debugPrint('CastSheet: start on ${device.name}: $error');
      if (!mounted) return;
      setState(() {
        _starting = null;
        _error = screenTimeRefusal(error) ??
            tr('La diffusion sur {0} n’a pas démarré. Vérifiez que le '
                'téléviseur est allumé et sur le même réseau que le serveur, '
                'puis réessayez.', [device.name]);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final panel = AdaptivePanelScope.isPanel(context);
    final route = _airPlayRoute;
    final showsAirPlay = widget.airPlay != null || CastSupport.airPlay;
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints:
            BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: Material(
          type: MaterialType.transparency,
          child: ListView(
            shrinkWrap: true,
            padding: EdgeInsets.fromLTRB(12, panel ? 18 : 0, 12, 12),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                child: Text(
                  tr('Diffuser sur…'),
                  style: const TextStyle(
                      fontSize: AppType.title3, fontWeight: FontWeight.w700),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
                child: Text(
                  tr('Le téléviseur lit lui-même : ce téléphone devient la '
                      'télécommande.'),
                  style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: AppType.subhead,
                      height: 1.45),
                ),
              ),
              if (_error != null) _Notice(_error!, error: true),
              if (showsAirPlay) ...[
                DevicePickerSection(tr('AirPlay')),
                if (route != null)
                  DevicePickerRow(
                    key: const ValueKey('cast-airplay'),
                    icon: AppIcons.airplay,
                    name: route,
                    status: tr('AirPlay'),
                    busy: _starting?.kind == CastKind.airplay,
                    onTap: _starting == null
                        ? () => _start(_airPlayDevice(route))
                        : null,
                  ),
                // Le bouton d'Apple reste dans la ligne : c'est lui qui ouvre
                // la liste, touché directement ou par la ligne.
                DevicePickerRow(
                  key: const ValueKey('cast-airplay-picker'),
                  icon: AppIcons.airplay,
                  name: route == null
                      ? tr('Choisir un écran AirPlay')
                      : tr('Choisir un autre écran'),
                  status: _pickerRefused
                      ? tr('Touchez l’icône AirPlay à droite')
                      : tr('Apple TV et téléviseurs compatibles'),
                  trailing: const ExcludeSemantics(child: AirPlayRouteButton()),
                  onTap: _starting == null ? _openAirPlayPicker : null,
                ),
              ],
              DevicePickerSection(tr('Chromecast')),
              if (_chromecasts.isEmpty)
                _Notice(
                  _searching
                      ? tr('Recherche des téléviseurs…')
                      : tr('Aucun Chromecast trouvé. Vérifiez qu’il est '
                          'allumé et sur le même Wi-Fi que ce téléphone.'),
                  busy: _searching,
                )
              else
                for (final device in _chromecasts)
                  DevicePickerRow(
                    key: ValueKey('cast-${device.id}'),
                    icon: AppIcons.cast,
                    name: device.name,
                    status: tr('Chromecast'),
                    busy: _starting == device,
                    onTap: _starting == null ? () => _start(device) : null,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.message, {this.error = false, this.busy = false});

  final String message;
  final bool error;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
      child: Semantics(
        liveRegion: true,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: error ? AppColors.error.withValues(alpha: 0.14) : null,
            border: error ? null : Border.all(color: AppColors.border),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              if (busy) ...[
                const SizedBox.square(
                  dimension: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Text(message,
                    style: TextStyle(
                        fontSize: AppType.subhead,
                        height: 1.45,
                        color: error
                            ? AppColors.textPrimary
                            : AppColors.textSecondary)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
