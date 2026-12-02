import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/my_request.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../widgets/global/status_motion.dart';

/// La pastille de statut d'une demande, au code d'OnyxHub : un fond sourd,
/// l'icône seule en couleur, un faisceau qui traverse une fois « Disponible »
/// et une mince barre qui court sous « En cours ».
class MyRequestStatusPill extends StatelessWidget {
  const MyRequestStatusPill({
    super.key,
    required this.status,
    this.label,
    this.compact = false,
  });

  final MyRequestStatus status;

  /// Le texte à la place du nom du statut : les saisons qui en sont là.
  final String? label;

  /// Une pastille parmi d'autres sur une ligne de saisons : plus basse, sans
  /// faisceau ni barre qui court. La ligne peut en cacher, qui tourneraient
  /// sans être vues, et le parcours de la carte dit déjà ce qui avance.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final (name, icon, tint) = switch (status) {
      MyRequestStatus.available => (
          tr('Disponible'),
          AppIcons.watched,
          AppColors.success
        ),
      MyRequestStatus.partial => (
          tr('Partiellement disponible'),
          AppIcons.pending,
          AppColors.warning
        ),
      MyRequestStatus.processing => (
          tr('En cours'),
          AppIcons.download,
          AppColors.warning
        ),
      MyRequestStatus.approved => (
          tr('Approuvée'),
          AppIcons.check,
          AppColors.textSecondary
        ),
      MyRequestStatus.pending => (
          tr('En attente'),
          AppIcons.schedule,
          AppColors.warning
        ),
      MyRequestStatus.declined => (
          tr('Refusée'),
          AppIcons.close,
          AppColors.error
        ),
    };
    final available = status == MyRequestStatus.available;
    // La barre court sans fin : en mode léger elle disparaît plutôt que de
    // garder le moteur en train de dessiner (ADR-0086).
    final track = !compact &&
        status == MyRequestStatus.processing &&
        !AppMotion.reduced(context);

    return RequestPillFrame(
      bright: available,
      compact: compact,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: RequestPillFrame.iconSize, color: tint),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  (label ?? name).toUpperCase(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: RequestPillFrame.textStyle,
                ),
              ),
            ],
          ),
          if (!compact && available) const Positioned.fill(child: StatusBeam()),
          if (track)
            const Positioned(
              left: 0,
              right: 0,
              bottom: -4,
              child: StatusTrack(),
            ),
        ],
      ),
    );
  }
}

/// Le cadre d'une pastille : un fond sourd, un liseré, des bords ronds qui
/// découpent ce qui bouge dedans.
class RequestPillFrame extends StatelessWidget {
  const RequestPillFrame({
    super.key,
    required this.child,
    this.bright = false,
    this.compact = false,
  });

  final Widget child;

  /// Un fond et un liseré plus clairs, pour ce qui est arrivé.
  final bool bright;

  /// Deux pixels de moins en hauteur. Type, titre, demandeur, saisons et date
  /// remplissent au pixel près les 144 de l'affiche : une ligne de pastilles
  /// plus haute que la puce « Saisons 1 à 8 » agrandirait sa carte.
  final bool compact;

  static const double iconSize = 14;

  static const textStyle = TextStyle(
    fontSize: AppType.micro,
    fontWeight: FontWeight.w600,
    letterSpacing: 1,
    color: AppColors.textPrimary,
  );

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 11, vertical: compact ? 5 : 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: bright ? 0.06 : 0.04),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: Colors.white.withValues(alpha: bright ? 0.15 : 0.1),
          ),
        ),
        child: child,
      ),
    );
  }
}
