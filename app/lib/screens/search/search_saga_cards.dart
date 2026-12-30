import 'package:material_ui/material_ui.dart';

import '../../l10n/tr.dart';
import '../../models/models.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../theme/app_type.dart';
import '../../utils/poster_url.dart';
import '../../widgets/global/app_network_image.dart';

/// « 8 films sur le serveur », « Aucun film sur le serveur » quand il n'en a que
/// la série, ou « Pas sur le serveur ».
String sagaOwnedText(CollectionMatch saga) => saga.owned > 0
    ? trPlural(
        saga.owned, '{0} film sur le serveur', '{0} films sur le serveur')
    : saga.related
        ? tr('Aucun film sur le serveur')
        : tr('Pas sur le serveur');

/// Les sagas de la bibliothèque, en tête des résultats. Leur place s'ouvre en
/// douceur quand la réponse arrive : les affiches glissent au lieu de sauter.
class SearchSagaHeader extends StatelessWidget {
  const SearchSagaHeader({
    super.key,
    required this.sagas,
    required this.onOpen,
    required this.padding,
  });

  final List<CollectionMatch> sagas;
  final ValueChanged<CollectionMatch> onOpen;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return AnimatedSize(
      duration: AppMotion.move(context),
      curve: AppMotion.curve,
      alignment: Alignment.topCenter,
      child: sagas.isEmpty
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: padding,
              child: SearchSagaCards(sagas: sagas, onOpen: onOpen),
            ),
    );
  }
}

/// Les sagas d'une recherche, une carte chacune. La carte ouvre la page de la
/// saga (bureau et téléphone ; un téléviseur les range dans un rayon
/// d'affiches).
///
/// Côte à côte quand la place le permet, empilées sur un téléphone.
class SearchSagaCards extends StatelessWidget {
  const SearchSagaCards({super.key, required this.sagas, required this.onOpen});

  final List<CollectionMatch> sagas;
  final ValueChanged<CollectionMatch> onOpen;

  static const double _gap = 12;

  /// En dessous, deux cartes côte à côte couperaient leur nom.
  static const double _minWidth = 300;

  /// Au-delà, l'image d'une saga seule ne serait plus qu'une bande.
  static const double _maxWidth = 560;

  @override
  Widget build(BuildContext context) {
    // De la même région de toucher que le champ, comme les pastilles : ouvrir
    // une saga ne lui retire pas le focus au passage.
    return TextFieldTapRegion(
      child: LayoutBuilder(
        builder: (context, box) {
          final each =
              (box.maxWidth - _gap * (sagas.length - 1)) / sagas.length;
          final width = each >= _minWidth
              ? each.clamp(_minWidth, _maxWidth)
              : box.maxWidth.clamp(0.0, _maxWidth);
          return Wrap(
            spacing: _gap,
            runSpacing: _gap,
            children: [
              for (final saga in sagas)
                SizedBox(
                  key: ValueKey(saga.info.id),
                  width: width.toDouble(),
                  child: _SagaCard(saga: saga, onTap: () => onOpen(saga)),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SagaCard extends StatelessWidget {
  const _SagaCard({required this.saga, required this.onTap});

  final CollectionMatch saga;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final owned = sagaOwnedText(saga);
    return Semantics(
      button: true,
      label: '${tr('Saga')}, ${saga.info.name}, $owned',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: Stack(
          children: [
            Positioned.fill(
              child: AppNetworkImage(
                url: backdropImageUrl(saga.info.backdropUrl),
                fit: BoxFit.cover,
                decodeWidth: SearchSagaCards._maxWidth,
                placeholder: const ColoredBox(color: AppColors.surface),
                errorWidget: const ColoredBox(color: AppColors.surface),
              ),
            ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      AppColors.background.withValues(alpha: 0.92),
                      AppColors.background.withValues(alpha: 0.35),
                    ],
                  ),
                ),
              ),
            ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onTap,
                // Le champ de recherche garde le clavier.
                canRequestFocus: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 12, 16),
                  child: Row(
                    children: [
                      const Icon(AppIcons.collection,
                          color: AppColors.accent, size: 24),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              saga.info.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontSize: AppType.headline,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 3),
                            Text(
                              owned,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: AppType.subhead,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(AppIcons.chevronRight,
                          color: AppColors.textPrimary, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
