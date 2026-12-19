import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/app_slider.dart';

/// Le cran de zoom, de 0 à 1, après un pincement de [pinch] parti de [start].
///
/// `mobile_scanner` 7.5.0 ne donne pas le même sens au cran partout : sur iOS,
/// il règle le grossissement, de 1x à 5x ; sur [android], la largeur vue, de
/// tout le champ à une fraction qui dépend du téléphone (un dixième pour un
/// zoom 10x, pris ici faute de la connaître). Sans cette conversion, l'image
/// ne suivrait pas les doigts.
double pinchedZoom(double start, double pinch, {required bool android}) {
  if (pinch <= 0) return start;
  const narrowing = 0.9;
  final zoom = android
      ? (1 - (1 - start * narrowing) / pinch) / narrowing
      : ((1 + 4 * start) * pinch - 1) / 4;
  return zoom.clamp(0.0, 1.0);
}

/// L'aperçu de la caméra et de quoi le grossir, pour lire un code QR depuis le
/// canapé : deux doigts sur l'image, ou le curseur dessous d'une seule main.
class ScannerZoom extends StatefulWidget {
  const ScannerZoom({
    super.key,
    required this.camera,
    required this.zoom,
    required this.android,
    required this.onZoom,
    required this.preview,
  });

  /// Prévient quand le cran change. Seule la barre de zoom l'écoute : la
  /// caméra démarre pendant que l'aperçu se monte, et préviendrait un parent en
  /// pleine construction.
  final Listenable camera;

  /// Le cran de la caméra, de 0 à 1. Null tant qu'elle ne tourne pas : le
  /// curseur garde sa place sans se montrer, et l'aperçu ne saute pas.
  final double? Function() zoom;
  final bool android;
  final ValueChanged<double> onZoom;
  final Widget preview;

  @override
  State<ScannerZoom> createState() => _ScannerZoomState();
}

class _ScannerZoomState extends State<ScannerZoom> {
  static const _step = 0.125;

  /// Le cran au début du pincement.
  double _start = 0;

  double get _zoom => (widget.zoom() ?? 0.0).clamp(0.0, 1.0);

  void _pinch(ScaleUpdateDetails details) {
    // Un doigt qui glisse passe aussi par ici, avec une échelle de 1.
    if (widget.zoom() == null || details.pointerCount < 2) return;
    widget.onZoom(pinchedZoom(_start, details.scale, android: widget.android));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onScaleStart: (_) => _start = _zoom,
            onScaleUpdate: _pinch,
            child: widget.preview,
          ),
        ),
        ListenableBuilder(
          listenable: widget.camera,
          builder: (context, _) => Visibility(
            visible: widget.zoom() != null,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: _controls(_zoom),
          ),
        ),
      ],
    );
  }

  Widget _controls(double zoom) {
    void by(double step) => widget.onZoom((zoom + step).clamp(0.0, 1.0));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                onPressed: zoom <= 0 ? null : () => by(-_step),
                tooltip: tr('Dézoomer'),
                icon: const Icon(Icons.zoom_out_rounded),
              ),
              Expanded(
                child: AppSlider(
                  value: zoom,
                  semanticLabel: tr('Zoom'),
                  onChanged: widget.onZoom,
                ),
              ),
              IconButton(
                onPressed: zoom >= 1 ? null : () => by(_step),
                tooltip: tr('Zoomer'),
                icon: const Icon(Icons.zoom_in_rounded),
              ),
            ],
          ),
          Text(
            tr('Trop loin ? Zoomez avec deux doigts ou avec le curseur.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.footnote,
            ),
          ),
        ],
      ),
    );
  }
}
