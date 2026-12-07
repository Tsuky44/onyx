import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../models/models.dart';
import '../../../models/watch_list.dart';
import '../../../navigation/detail_flight.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../widgets/global/onyx_panel_surface.dart';
import '../request_availability.dart';
import '../request_detail_launch.dart';
import 'recommend_panel.dart';
import 'recommend_session.dart';

/// Ce qui pose l'assistant dans l'onglet Demandes : son bouton, son volet de
/// grand écran et sa feuille de téléphone (ADR
/// 2026-12-07-fytroz-l-assistant-recommande-quoi-regarder).
///
/// La conversation ([RecommendSession]) vit dans l'écran : fermer le volet,
/// ouvrir un titre ou tourner l'appareil ne l'efface pas.
abstract final class RequestsAssistant {
  /// La largeur du volet sur grand écran, celle de l'assistant d'une liste.
  static const double panelWidth = 440;

  /// Le volet tel que `OnyxFilterDock` le pose à droite du catalogue.
  static Widget panel(
    BuildContext context, {
    required RecommendSession session,
    required VoidCallback onClose,
  }) =>
      OnyxPanelSurface(
        key: const ValueKey('requests-assistant'),
        child: Material(
          type: MaterialType.transparency,
          child: RecommendPanel(
            session: session,
            canRequest: canRequestMedia(context, listen: true),
            onOpen: open,
            onClose: onClose,
          ),
        ),
      );

  /// La feuille d'un téléphone, de presque toute la hauteur. Un titre ouvert
  /// passe par-dessus elle : on y revient en fermant sa fiche.
  static Future<void> showSheet(
      BuildContext context, RecommendSession session) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => Padding(
        // Le clavier pousse le champ au lieu de le recouvrir.
        padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
        child: FractionallySizedBox(
          heightFactor: 0.92,
          child: Container(
            decoration: const BoxDecoration(
              color: AppColors.surfaceElevated,
              borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
            ),
            clipBehavior: Clip.antiAlias,
            child: RecommendPanel(
              session: session,
              canRequest: canRequestMedia(sheetContext, listen: true),
              onOpen: open,
              onClose: () => Navigator.of(sheetContext).pop(),
            ),
          ),
        ),
      ),
    );
  }

  /// Ouvre un titre recommandé : sa fiche s'il est sur le serveur, sa fiche
  /// de demande sinon. L'assistant ne demande rien lui-même.
  static Future<void> open(BuildContext rowContext, ListAssistantTitle title) {
    if (!title.isOnServer) {
      return openRequestDetail(rowContext, title.toRequestItem(),
          measureCard: false);
    }
    return openMediaDetail(
      rowContext,
      Media(
        id: title.mediaId,
        type: title.mediaType == WatchListMediaType.show
            ? MediaType.show
            : MediaType.movie,
        title: title.title,
        duration: 0,
        tmdbId: title.tmdbId,
        releaseDate: title.releaseDate,
        createdAt: DateTime.now(),
      ),
      measureCard: false,
    );
  }
}

/// Le bouton qui ouvre l'assistant, à côté de la recherche.
class RequestsAssistantButton extends StatelessWidget {
  const RequestsAssistantButton({
    super.key,
    required this.active,
    required this.onPressed,
  });

  /// Le volet est ouvert à côté du catalogue.
  final bool active;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      isSelected: active,
      tooltip: tr('Assistant : que regarder ?'),
      style: IconButton.styleFrom(
        backgroundColor: active
            ? AppColors.primary.withValues(alpha: 0.22)
            : AppColors.surface,
        side: const BorderSide(color: AppColors.border),
        fixedSize: const Size.square(44),
      ),
      iconSize: 18,
      icon: Icon(AppIcons.isNew,
          color: active ? AppColors.textPrimary : AppColors.accentMuted),
    );
  }
}
