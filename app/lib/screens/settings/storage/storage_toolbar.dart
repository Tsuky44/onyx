import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_theme.dart';
import '../../../theme/app_type.dart';
import '../../../utils/format.dart';
import 'storage_browser.dart';
import 'storage_query.dart';
import 'storage_target.dart';
import 'storage_texts.dart';

/// Comment la liste se présente dans la largeur qu'elle a : un tableau, ou
/// des lignes dont les dates passent sous le titre.
enum StorageRowForm { table, twoLines, threeLines }

/// Les mesures communes à l'en-tête et aux lignes. Elles suivent la taille du
/// texte : à 1,6, une colonne de 96 px ne contient plus « 12,4 Go ».
class StorageColumns {
  const StorageColumns._(this.form, this._scale);

  factory StorageColumns.of(BuildContext context, double width) {
    final scale = MediaQuery.textScalerOf(context).scale(AppType.subhead) /
        AppType.subhead;
    return StorageColumns._(
      width >= _tableFrom * scale
          ? StorageRowForm.table
          : width >= _twoLinesFrom * scale
              ? StorageRowForm.twoLines
              : StorageRowForm.threeLines,
      scale,
    );
  }

  static const double _tableFrom = 760;
  static const double _twoLinesFrom = 480;

  final StorageRowForm form;
  final double _scale;

  bool get isTable => form == StorageRowForm.table;
  double get size => 96 * _scale;
  double get watched => 128 * _scale;
  double get requested => 150 * _scale;

  double widthOf(StorageSortKey key) => switch (key) {
        StorageSortKey.size => size,
        StorageSortKey.lastPlayed => watched,
        // Pas de colonne « Ajouté » dans cette liste ([kStorageListSorts]).
        StorageSortKey.requested || StorageSortKey.added => requested,
      };

  static const double gap = 16;

  // Deux mesures égales donnent les mêmes lignes : la liste ne les refait pas
  // quand seule sa largeur a changé.
  @override
  bool operator ==(Object other) =>
      other is StorageColumns && other.form == form && other._scale == _scale;

  @override
  int get hashCode => Object.hash(form, _scale);
}

/// Un bouton de suppression : rouge pâle au repos, blanc sous la télécommande
/// comme toute commande d'un téléviseur (ADR-0112).
ButtonStyle storageDangerStyle() => AppTheme.focusRinged(
      FilledButton.styleFrom(
        backgroundColor: AppColors.error.withValues(alpha: 0.16),
        foregroundColor: AppColors.error,
        disabledBackgroundColor: AppColors.surfaceHover,
        disabledForegroundColor: AppColors.textMuted,
        minimumSize: const Size(0, 44),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
    );

/// Le même, plein : la suppression d'une sélection, au bout d'un geste qui l'a
/// préparée. Un peu plus sombre que le rouge des textes, pour que le blanc s'y
/// lise.
ButtonStyle storageDangerFilledStyle({double height = 40}) =>
    FilledButton.styleFrom(
      backgroundColor: Color.alphaBlend(
          AppColors.background.withValues(alpha: 0.18), AppColors.error),
      foregroundColor: AppColors.onAccent,
      disabledBackgroundColor: AppColors.surfaceHover,
      disabledForegroundColor: AppColors.textMuted,
      minimumSize: Size(0, height),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    );

/// L'en-tête de la liste : la case qui coche tout, et les trois colonnes qui
/// trient d'un clic. Sur un écran étroit, les mêmes trois tris en ligne : le
/// même geste partout plutôt qu'un menu de plus sur téléphone.
class StorageListHeader extends StatelessWidget {
  const StorageListHeader({
    super.key,
    required this.browser,
    required this.columns,
  });

  final StorageBrowser browser;
  final StorageColumns columns;

  @override
  Widget build(BuildContext context) {
    final check = StorageCheckbox(
      value: browser.allSelected,
      label: browser.allSelected == true
          ? tr('Tout désélectionner')
          : tr('Tout sélectionner'),
      onChanged: browser.loaded.isEmpty ? null : browser.toggleAll,
    );
    if (!columns.isTable) {
      return Row(
        children: [
          check,
          const SizedBox(width: 4),
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final key in kStorageListSorts)
                    StorageSortButton(browser: browser, sortKey: key),
                ],
              ),
            ),
          ),
        ],
      );
    }
    return Row(
      children: [
        check,
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            tr('Média'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: AppType.footnote,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        for (final key in kStorageListSorts) ...[
          const SizedBox(width: StorageColumns.gap),
          SizedBox(
            width: columns.widthOf(key),
            child: Align(
              alignment: Alignment.centerRight,
              child: StorageSortButton(browser: browser, sortKey: key, dense: true),
            ),
          ),
        ],
        // La place du bouton de suppression de chaque ligne.
        const SizedBox(width: 8),
        SizedBox(width: StorageCheckbox.extentOf(context)),
      ],
    );
  }
}

/// Un tri : un clic décroissant, un deuxième croissant, un troisième retour au
/// tri par défaut.
class StorageSortButton extends StatelessWidget {
  const StorageSortButton({
    super.key,
    required this.browser,
    required this.sortKey,
    this.dense = false,
    this.arrowAtRest = false,
  });

  final StorageBrowser browser;
  final StorageSortKey sortKey;

  /// Dans une colonne : le bouton s'aligne sur ses chiffres, sans marge.
  final bool dense;

  /// La flèche se montre aussi sur la taille quand aucun tri n'est choisi : la
  /// liste est déjà dans cet ordre ([StorageBrowser.turnSort]).
  final bool arrowAtRest;

  @override
  Widget build(BuildContext context) {
    final sort = browser.effectiveSort;
    final mine = sort?.key == sortKey;
    // Sans tri choisi, la liste est par taille décroissante : sa colonne est
    // éclairée, sans flèche.
    final lit = mine || (sort == null && sortKey == StorageSortKey.size);
    final enabled =
        sortKey != StorageSortKey.requested || browser.requestsAvailable;
    final String? value;
    if (!mine || sort == null) {
      value = null;
    } else {
      value =
          sort.descending ? tr('Ordre décroissant') : tr('Ordre croissant');
    }
    final tooltip = storageSortTooltip(sortKey);
    final ink = !enabled
        ? AppColors.textMuted
        : lit
            ? AppColors.textPrimary
            : AppColors.textSecondary;
    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: StorageTarget(
        label: tooltip,
        value: value,
        onTap: !enabled
            ? null
            : arrowAtRest
                ? () => browser.turnSort(sortKey)
                : () => browser.toggleSort(sortKey),
        borderRadius: BorderRadius.circular(8),
        builder: (context, state) => Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: EdgeInsets.symmetric(horizontal: dense ? 4 : 10),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  storageSortLabel(sortKey),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: state.hovered ? AppColors.textPrimary : ink,
                    fontSize: AppType.footnote,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (value != null || (arrowAtRest && lit)) ...[
                const SizedBox(width: 4),
                Icon(
                  sort?.descending ?? true
                      ? Icons.arrow_downward_rounded
                      : Icons.arrow_upward_rounded,
                  size: 14,
                  color: AppColors.textPrimary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// La barre de sélection, collée en haut avec les filtres : combien de titres,
/// l'espace qu'ils libéreraient, et ce qu'on peut en faire.
class StorageSelectionBar extends StatelessWidget {
  const StorageSelectionBar({
    super.key,
    required this.browser,
    required this.onDelete,
  });

  final StorageBrowser browser;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final child = browser.selectedCount == 0
        ? const SizedBox(width: double.infinity)
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _bar(context),
          );
    // Pas un AnimatedSize à durée nulle : il se mute lui-même pendant sa mise
    // en page (ADR-0092).
    if (AppMotion.reduced(context)) return child;
    return AnimatedSize(
      duration: AppMotion.move(context, AppMotion.micro),
      curve: AppMotion.curve,
      alignment: Alignment.topCenter,
      child: child,
    );
  }

  Widget _bar(BuildContext context) {
    final count = trPlural(browser.selectedCount, '{0} titre sélectionné',
        '{0} titres sélectionnés');
    final bytes = formatBytes(browser.selectedBytes);
    final blocked = browser.selectionBlock;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceElevated,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.35)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: [
          Tooltip(
            message: tr('Espace libéré si la sélection est supprimée'),
            excludeFromSemantics: true,
            child: Semantics(
              container: true,
              liveRegion: true,
              label: tr('{0}, {1} à libérer', [count, bytes]),
              excludeSemantics: true,
              child: Text.rich(
                TextSpan(
                  text: count,
                  children: [
                    TextSpan(
                      text: ' · $bytes',
                      style: const TextStyle(color: AppColors.accentMuted),
                    ),
                  ],
                ),
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: browser.clearSelection,
                child: Text(tr('Tout désélectionner')),
              ),
              StorageBlockedTooltip(
                reason: blocked,
                child: FilledButton.icon(
                  style: storageDangerStyle(),
                  onPressed: blocked == null ? onDelete : null,
                  icon: const Icon(AppIcons.delete, size: 18),
                  label: Text(tr('Supprimer la sélection')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
