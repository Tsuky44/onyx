import 'package:material_ui/material_ui.dart';

import '../../../../l10n/tr.dart';
import '../../../../models/models.dart';
import '../../../../models/server_activity.dart';
import '../../../../theme/app_colors.dart';
import '../../../../theme/app_icons.dart';
import '../../../../theme/app_type.dart';
import '../../../../tv/tv_deferred_keyboard.dart';
import '../../../../widgets/global/onyx_menu.dart';
import '../settings_ui.dart';

/// Les filtres de l'Historique sur un écran de bureau : les comptes à gauche,
/// le reste à droite. Sur une seule ligne quand elle suffit, sinon sur deux.
class HistoryFilterBar extends StatelessWidget {
  const HistoryFilterBar({
    super.key,
    required this.users,
    required this.filter,
    required this.facets,
    required this.detailed,
    required this.search,
    required this.onChanged,
    required this.onSearch,
  });

  final List<User> users;
  final HistoryFilter filter;
  final HistoryFacets facets;

  /// Le serveur sait filtrer autrement que par compte (`history_details`).
  final bool detailed;
  final TextEditingController search;
  final ValueChanged<HistoryFilter> onChanged;
  final ValueChanged<String> onSearch;

  static const double _gap = 8;

  /// La largeur sous laquelle les filtres de droite ne laissent plus la place
  /// de deux ou trois comptes.
  static const double _oneLine = 1280;

  static const double _searchWidth = 210;

  @override
  Widget build(BuildContext context) {
    final showUsers = users.length > 1;
    if (!detailed) return showUsers ? _users() : const SizedBox.shrink();
    return LayoutBuilder(builder: (context, constraints) {
      if (constraints.maxWidth >= _oneLine && showUsers) {
        return Row(
          children: [
            Expanded(child: _users()),
            const SizedBox(width: 20),
            ..._filters(),
            const SizedBox(width: _gap),
            SizedBox(width: _searchWidth, child: _search()),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showUsers) ...[_users(), const SizedBox(height: _gap)],
          Row(
            children: [
              ..._filters(),
              const SizedBox(width: _gap),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 320),
                    child: _search(),
                  ),
                ),
              ),
            ],
          ),
        ],
      );
    });
  }

  /// « Tout le monde », les comptes qui tiennent, et les autres en menu.
  Widget _users() {
    return LayoutBuilder(builder: (context, constraints) {
      final everyone = tr('Tout le monde');
      final shown = _fitting(context, constraints.maxWidth, everyone);
      final rest = users.skip(shown).toList();
      final hidden = rest.where((u) => u.id == filter.userId).firstOrNull;
      final chips = Row(
        children: [
          HistoryChip(
            label: everyone,
            selected: filter.userId == null,
            onTap: () => onChanged(filter.copyWith(userId: () => null)),
          ),
          for (final user in users.take(shown)) ...[
            const SizedBox(width: _gap),
            HistoryChip(
              label: user.username,
              leading: UserAvatar(user.username, size: 20),
              selected: user.id == filter.userId,
              onTap: () => onChanged(filter.copyWith(userId: () => user.id)),
            ),
          ],
          if (rest.isNotEmpty) ...[
            const SizedBox(width: _gap),
            OnyxMenuButton<int>(
              items: [
                for (final user in rest)
                  OnyxMenuItem(
                    value: user.id,
                    leading: UserAvatar(user.username, size: 22),
                    label: user.username,
                    checked: user.id == filter.userId,
                  ),
              ],
              onSelected: (id) => onChanged(filter.copyWith(userId: () => id)),
              child: HistoryChip(
                label: hidden?.username ?? _others(rest.length),
                leading: hidden == null
                    ? null
                    : UserAvatar(hidden.username, size: 20),
                selected: hidden != null,
                opens: true,
              ),
            ),
          ],
        ],
      );
      // Un nom très long dans une petite fenêtre glisse au lieu de déborder.
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: chips,
      );
    });
  }

  String _others(int count) =>
      trPlural(count, '{0} autre', '{0} autres');

  /// Combien de comptes tiennent à côté de « Tout le monde », en gardant la
  /// place du menu des autres.
  int _fitting(BuildContext context, double width, String everyone) {
    double chip(String label, {bool avatar = false, bool opens = false}) =>
        HistoryChip.widthOf(context, label, leading: avatar, opens: opens);
    final widths = [
      for (final user in users) _gap + chip(user.username, avatar: true),
    ];
    final available = width - chip(everyone);
    if (widths.fold<double>(0, (a, b) => a + b) <= available) {
      return users.length;
    }
    // Le menu porte « 12 autres » ou le nom du compte choisi qu'il contient.
    var menu = _gap + chip(_others(users.length), opens: true);
    for (final user in users) {
      if (user.id == filter.userId) {
        final named =
            _gap + chip(user.username, avatar: true, opens: true);
        if (named > menu) menu = named;
      }
    }
    var used = menu;
    var count = 0;
    while (count < users.length && used + widths[count] <= available) {
      used += widths[count];
      count++;
    }
    return count;
  }

  List<Widget> _filters() {
    return [
      OnyxMenuButton<HistoryPeriod>(
        items: [
          for (final period in HistoryPeriod.values)
            OnyxMenuItem(
              value: period,
              label: period.label,
              checked: period == filter.period,
            ),
        ],
        onSelected: (period) => onChanged(filter.copyWith(period: period)),
        child: HistoryChip(
          label: filter.period.label,
          icon: AppIcons.calendar,
          opens: true,
        ),
      ),
      const SizedBox(width: _gap),
      OnyxMenuButton<String?>(
        items: [
          OnyxMenuItem(
            value: null,
            label: tr('Tous les appareils'),
            checked: filter.device == null,
          ),
          for (final device in {
            ...facets.devices,
            // Le choix reste proposé même s'il n'a plus rien lu.
            if (filter.device != null) filter.device!,
          })
            OnyxMenuItem(
              value: device,
              label: device,
              checked: device == filter.device,
            ),
        ],
        onSelected: (device) =>
            onChanged(filter.copyWith(device: () => device)),
        child: HistoryChip(
          label: filter.device ?? tr('Appareil'),
          icon: AppIcons.computer,
          selected: filter.device != null,
          opens: true,
        ),
      ),
      const SizedBox(width: _gap),
      OnyxMenuButton<PlayMethod?>(
        items: [
          OnyxMenuItem(
            value: null,
            label: tr('Toutes les méthodes'),
            checked: filter.method == null,
          ),
          for (final method in PlayMethod.values)
            OnyxMenuItem(
              value: method,
              label: method.label,
              checked: method == filter.method,
            ),
        ],
        onSelected: (method) =>
            onChanged(filter.copyWith(method: () => method)),
        child: HistoryChip(
          label: filter.method?.label ?? tr('Méthode'),
          icon: AppIcons.filters,
          selected: filter.method != null,
          opens: true,
        ),
      ),
      const SizedBox(width: _gap),
      HistoryChip(
        label: facets.issues > 0
            ? tr('À problème · {0}', [facets.issues])
            : tr('À problème'),
        icon: AppIcons.warning,
        selected: filter.issues,
        onTap: () => onChanged(filter.copyWith(issues: !filter.issues)),
      ),
    ];
  }

  Widget _search() {
    OutlineInputBorder border(Color color) => OutlineInputBorder(
          borderRadius: BorderRadius.circular(HistoryChip.radius),
          borderSide: BorderSide(color: color),
        );
    return SizedBox(
      height: HistoryChip.height,
      child: TvDeferredKeyboard(
        builder: (context, focusNode, canRequestFocus) => ListenableBuilder(
          listenable: search,
          builder: (context, _) => TextField(
            controller: search,
            focusNode: focusNode,
            canRequestFocus: canRequestFocus,
            onChanged: onSearch,
            textInputAction: TextInputAction.search,
            textAlignVertical: TextAlignVertical.center,
            style: const TextStyle(fontSize: AppType.subhead),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: AppColors.surface,
              hintText: tr('Chercher un titre'),
              hintStyle: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: AppType.subhead,
              ),
              contentPadding: EdgeInsets.zero,
              prefixIcon: const Icon(AppIcons.search, size: 15),
              prefixIconConstraints: const BoxConstraints(
                  minWidth: 36, minHeight: HistoryChip.height),
              suffixIcon: search.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        search.clear();
                        onSearch('');
                      },
                      tooltip: tr('Effacer la recherche'),
                      padding: EdgeInsets.zero,
                      iconSize: 14,
                      icon: const Icon(AppIcons.close),
                    ),
              suffixIconConstraints: const BoxConstraints(
                  minWidth: 34, minHeight: HistoryChip.height),
              border: border(Colors.transparent),
              enabledBorder: border(Colors.transparent),
              focusedBorder: border(AppColors.textSecondary),
            ),
          ),
        ),
      ),
    );
  }
}

/// Un filtre : blanc quand il retire quelque chose, sombre sinon.
class HistoryChip extends StatelessWidget {
  const HistoryChip({
    super.key,
    required this.label,
    this.icon,
    this.leading,
    this.selected = false,
    this.opens = false,
    this.onTap,
  }) : assert(icon == null || leading == null,
            'Une icône ou un avatar, pas les deux.');

  final String label;
  final IconData? icon;
  final Widget? leading;
  final bool selected;

  /// Le filtre ouvre un menu. Son [OnyxMenuButton] reçoit alors le clic.
  final bool opens;
  final VoidCallback? onTap;

  static const double height = 36;
  static const double radius = 10;
  static const double _padding = 12;
  static const double _leading = 20;
  static const double _caret = 12;
  static const double _gap = 8;

  /// Un nom d'appareil peut être une phrase : il se coupe.
  static const double _maxLabel = 160;

  static const _style = TextStyle(
    fontSize: AppType.subhead,
    fontWeight: FontWeight.w600,
  );

  /// La largeur qu'un filtre prendra, pour savoir combien en poser.
  static double widthOf(BuildContext context, String label,
      {bool leading = false, bool opens = false}) {
    final painter = TextPainter(
      text: TextSpan(
          text: label, style: DefaultTextStyle.of(context).style.merge(_style)),
      maxLines: 1,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: _maxLabel);
    final width = painter.width.ceilToDouble() + 1;
    painter.dispose();
    return width +
        _padding * 2 +
        (leading ? _leading + _gap : 0) +
        (opens ? _caret + _gap : 0);
  }

  @override
  Widget build(BuildContext context) {
    final ink = selected ? AppColors.background : AppColors.textPrimary;
    final quiet = selected ? AppColors.background : AppColors.textSecondary;
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: _padding),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: _gap)],
          if (icon != null) ...[
            Icon(icon, size: 15, color: quiet),
            const SizedBox(width: _gap),
          ],
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _maxLabel),
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: _style.copyWith(color: ink),
            ),
          ),
          if (opens) ...[
            const SizedBox(width: _gap),
            Icon(AppIcons.expand, size: _caret, color: quiet),
          ],
        ],
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: SizedBox(
        height: height,
        child: Material(
          color: selected ? AppColors.textPrimary : AppColors.surface,
          borderRadius: BorderRadius.circular(radius),
          clipBehavior: Clip.antiAlias,
          child: onTap == null
              ? content
              : InkWell(onTap: onTap, child: content),
        ),
      ),
    );
  }
}
