import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/media_request.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';

/// La pastille de statut posée sur une affiche du catalogue, au code d'OnyxHub
/// (`MediaCardStatus`) : verte (disponible), demi-pastille jaune
/// (partiellement disponible), jaune qui pulse (en cours), blanche (demandé
/// mais pas encore sorti).
///
/// Avec [labelled], la pastille dit son statut en un mot à côté du point
/// (« Disponible », « Demandé », « 62 % ») : dans la grille Demander, quatre
/// couleurs sans légende ne se devinaient pas, et ne se distinguaient pas du
/// tout pour qui confond le vert et le jaune.
class RequestStatusDot extends StatelessWidget {
  final RequestMediaStatus status;
  final bool awaitingRelease;

  /// Le point est suivi de son nom, sur un fond qui le détache de l'affiche.
  final bool labelled;

  /// L'avancement du téléchargement, de 0 à 100, quand on le connaît : il
  /// remplace « Demandé » dans la pastille nommée.
  final double? progress;

  const RequestStatusDot({
    super.key,
    required this.status,
    this.awaitingRelease = false,
    this.labelled = false,
    this.progress,
  });

  static const double size = 12;

  /// Le mot de la pastille nommée, court : il tient sur une affiche de
  /// téléphone.
  String get _shortLabel {
    if (awaitingRelease) return tr('À venir');
    return switch (status) {
      RequestMediaStatus.available => tr('Disponible'),
      RequestMediaStatus.partial => tr('Partiel'),
      _ => progress == null ? tr('Demandé') : tr('{0} %', [progress!.round()]),
    };
  }

  @override
  Widget build(BuildContext context) {
    if (status == RequestMediaStatus.unknown) return const SizedBox.shrink();
    final dot = _dot();
    if (!labelled) return dot;
    return Semantics(
      label: dot.label,
      child: ExcludeSemantics(
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 3, 8, 3),
          decoration: BoxDecoration(
            color: AppColors.posterTag,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Dot(
                label: dot.label,
                fill: dot.fill,
                pulse: dot.pulse,
                size: 8,
                rim: false,
              ),
              const SizedBox(width: 5),
              Text(
                _shortLabel,
                maxLines: 1,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.micro,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  _Dot _dot() {
    if (awaitingRelease) {
      return _Dot(
        label: tr('En attente de sortie'),
        fill: const BoxDecoration(color: AppColors.textPrimary),
      );
    }
    return switch (status) {
      RequestMediaStatus.available => _Dot(
          label: tr('Disponible'),
          fill: const BoxDecoration(color: AppColors.success),
        ),
      RequestMediaStatus.partial => _Dot(
          label: tr('Partiellement disponible'),
          fill: const BoxDecoration(
            gradient: LinearGradient(
              // La moitié vide prend le gris des pistes, comme chez OnyxHub.
              colors: [
                AppColors.warning,
                AppColors.warning,
                AppColors.textMuted,
                AppColors.textMuted,
              ],
              stops: [0, 0.5, 0.5, 1],
            ),
          ),
        ),
      _ => _Dot(
          label: tr('En cours de traitement'),
          fill: const BoxDecoration(color: AppColors.warning),
          pulse: true,
        ),
    };
  }
}

class _Dot extends StatelessWidget {
  final String label;
  final BoxDecoration fill;
  final bool pulse;
  final double size;

  /// Le liseré sombre qui détache le point nu de l'affiche ; inutile dans la
  /// pastille nommée, qui a son fond.
  final bool rim;

  const _Dot({
    required this.label,
    required this.fill,
    this.pulse = false,
    this.size = RequestStatusDot.size,
    this.rim = true,
  });

  @override
  Widget build(BuildContext context) {
    Widget dot = Container(
      width: size,
      height: size,
      foregroundDecoration: rim
          ? BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                  color: Colors.black.withValues(alpha: 0.5), width: 2),
            )
          : null,
      decoration: fill.copyWith(shape: BoxShape.circle),
    );
    if (pulse && !AppMotion.reduced(context)) dot = _Pulse(child: dot);
    return Tooltip(
      message: label,
      child: Semantics(label: label, child: dot),
    );
  }
}

/// La respiration d'une pastille « en cours ». Une boucle sans fin garde le
/// moteur en train de dessiner tant qu'elle est à l'écran : elle ne touche que
/// l'opacité (aucune reconstruction) et s'isole dans son propre calque, si
/// bien que chaque image ne repeint que ses 12 px. Absente en mode léger.
class _Pulse extends StatefulWidget {
  final Widget child;

  const _Pulse({required this.child});

  @override
  State<_Pulse> createState() => _PulseState();
}

class _PulseState extends State<_Pulse> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(vsync: this)
    ..repeat(reverse: true, period: AppMotion.ambient ~/ 2);

  late final Animation<double> _opacity = Tween<double>(begin: 1, end: 0.5)
      .animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: FadeTransition(opacity: _opacity, child: widget.child),
      );
}
