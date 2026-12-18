import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:onyx_player_apple/onyx_player_apple.dart';

import '../../l10n/tr.dart';
import '../../services/api_client.dart';
import '../../services/cast/airplay_receiver.dart';
import '../../services/cast/cast_playback.dart';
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
/// iPhone, l'Apple TV choisie par le bouton AirPlay du système. Toucher l'un
/// d'eux y lance [media] ; la feuille rend alors la diffusion commencée.
///
/// [startSeconds] est lu au moment du choix : depuis le lecteur, la seconde où
/// il en est. Voir l'ADR 2026-12-08-fytroz-diffusion-cast-et-airplay.
Future<CastPlayback?> showCastSheet(
  BuildContext context, {
  required ApiClient api,
  required CastMedia media,
  required int Function() startSeconds,
  int? audioIndex,
  String? subtitleLang,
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
    this.chromecasts,
    this.airPlay,
    this.connect,
  });

  final ApiClient api;
  final CastMedia media;
  final int Function() startSeconds;
  final int? audioIndex;
  final String? subtitleLang;

  /// Les Chromecast du réseau ; par défaut, ceux de Google Cast. Les tests
  /// donnent les leurs.
  final Stream<List<CastDevice>>? chromecasts;

  /// L'état de la sortie AirPlay ; par défaut, celui de l'iPhone, et rien
  /// ailleurs.
  final Stream<AirPlayStatus>? airPlay;

  /// Se connecte à un téléviseur ; par défaut, par son protocole.
  final Future<CastReceiver> Function(CastDevice device)? connect;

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
  bool _searching = true;
  CastDevice? _starting;
  String? _error;

  @override
  void initState() {
    super.initState();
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
      (status) {
        if (mounted) setState(() => _airPlayRoute = status.route);
      },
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
    super.dispose();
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
    try {
      final receiver = await _connect(device);
      final playback = await CastPlayback.start(
        api: widget.api,
        receiver: receiver,
        media: widget.media,
        startSeconds: widget.startSeconds(),
        audioIndex: widget.audioIndex,
        subtitleLang: widget.subtitleLang,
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
                        ? () => _start(CastDevice(
                            id: route, name: route, kind: CastKind.airplay))
                        : null,
                  ),
                _AirPlayChooser(chosen: route != null),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Le bouton AirPlay du système et ce qu'il faut en faire : la sortie se
/// choisit dans le sélecteur d'Apple, puis la ligne de l'Apple TV apparaît.
class _AirPlayChooser extends StatelessWidget {
  const _AirPlayChooser({required this.chosen});

  final bool chosen;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: tr('Choisir un écran AirPlay'),
            child: const AirPlayRouteButton(),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              chosen
                  ? tr('Ce bouton change d’écran AirPlay.')
                  : tr('Choisissez d’abord une Apple TV avec ce bouton : '
                      'elle apparaîtra ici.'),
              style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.subhead,
                  height: 1.45),
            ),
          ),
        ],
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
