import 'package:material_ui/material_ui.dart';

import '../../../l10n/tr.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/onyx_menu.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';
import '../../player/widgets/onyx/onyx_chrome_theme.dart';
import '../list_detail_view.dart';

/// Les onglets Tous / À voir / Vus / À demander d'une liste et son tri, sous
/// l'en-tête, en capsules (ADR-0161) : l'onglet ouvert est la capsule
/// blanche, les autres du verre. Un onglet sans titre ne se montre pas, sauf
/// « Tous » et celui qui est ouvert.
///
/// Le tri est un menu à deux groupes : le critère, puis son sens dans les
/// mots du critère (« A → Z », « Plus récents d'abord »). L'ordre de la liste
/// n'a pas de sens à inverser, son second groupe ne se montre pas.
class ListDetailToolbar extends StatelessWidget {
  const ListDetailToolbar({
    super.key,
    required this.filter,
    required this.counts,
    required this.order,
    required this.onFilter,
    required this.onOrder,
    this.sorts = WatchListSort.values,
  });

  final WatchListFilter filter;
  final Map<WatchListFilter, int> counts;
  final WatchListOrder order;
  final ValueChanged<WatchListFilter> onFilter;
  final ValueChanged<WatchListOrder> onOrder;

  /// Les critères proposés : sans l'ordre de la liste pour un serveur qui ne
  /// le tient pas.
  final List<WatchListSort> sorts;

  @override
  Widget build(BuildContext context) {
    final compact = AppLayout.isCompact(context);
    final tabs = [
      for (final f in WatchListFilter.values)
        if (f == WatchListFilter.all || f == filter || (counts[f] ?? 0) > 0)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Semantics(
              selected: f == filter,
              child: OnyxCapsuleButton(
                label: '${f.label} · ${counts[f] ?? 0}',
                primary: f == filter,
                selected: f == filter,
                onPressed: () => onFilter(f),
              ),
            ),
          ),
    ];
    final sort = order.sort;
    final sorter = OnyxMenuButton<WatchListOrder>(
      tooltip: tr('Trier : {0}', [order.label]),
      items: [
        for (final (i, s) in sorts.indexed)
          OnyxMenuItem(
            value: order.withSort(s),
            label: s.label,
            checked: s == sort,
            section: i == 0 ? tr('Trier par') : null,
          ),
        if (sort.hasDirection)
          for (final ascending in const [true, false])
            OnyxMenuItem(
              value: order.withDirection(ascending: ascending),
              label: sort.directionLabel(ascending: ascending),
              icon: ascending ? AppIcons.moveUp : AppIcons.moveDown,
              checked: ascending == order.ascending,
              section: ascending ? tr('Ordre') : null,
            ),
      ],
      onSelected: onOrder,
      child: _GlassChip(
        icon: AppIcons.sort,
        label: compact ? null : sort.label,
        direction: !sort.hasDirection
            ? null
            : order.ascending
                ? AppIcons.moveUp
                : AppIcons.moveDown,
      ),
    );
    return Row(
      children: [
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: tabs),
          ),
        ),
        const SizedBox(width: 8),
        sorter,
      ],
    );
  }
}

/// L'apparence d'une capsule de verre, sans geste à elle : le déclencheur
/// d'un [OnyxMenuButton], qui tient le geste et le focus.
class _GlassChip extends StatelessWidget {
  const _GlassChip({required this.icon, this.label, this.direction});

  final IconData icon;
  final String? label;

  /// La flèche du sens du tri, à la place du chevron : on lit le sens sans
  /// ouvrir le menu.
  final IconData? direction;

  @override
  Widget build(BuildContext context) {
    final label = this.label;
    return Container(
      height: 40,
      padding: EdgeInsets.symmetric(horizontal: label == null ? 12 : 16),
      decoration: BoxDecoration(
        color: OnyxChromeTheme.glassControl,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: OnyxChromeTheme.title),
          if (label != null) ...[
            const SizedBox(width: 8),
            Text(label,
                style: const TextStyle(
                    color: OnyxChromeTheme.title,
                    fontSize: AppType.callout,
                    fontWeight: FontWeight.w600)),
            const SizedBox(width: 4),
            Icon(direction ?? AppIcons.expand,
                size: 16, color: OnyxChromeTheme.meta),
          ] else if (direction != null) ...[
            const SizedBox(width: 2),
            Icon(direction, size: 14, color: OnyxChromeTheme.meta),
          ],
        ],
      ),
    );
  }
}
