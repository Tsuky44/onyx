import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_motion.dart';
import '../../../theme/app_type.dart';
import '../../../theme/focus_fill.dart';
import '../../../tv/tv_mode.dart';
import '../../../utils/responsive.dart';
import 'settings_page.dart';

/// Une page d'une catégorie : ce qu'une entrée de la navigation affichait
/// seule avant d'être regroupée avec ses voisines.
class SettingsSection {
  const SettingsSection({
    required this.id,
    required this.label,
    required this.builder,
    this.handheldOnly = false,
    this.action,
  });

  /// Reste adressable : un lien vers « l'historique » ouvre l'onglet de la
  /// catégorie qui le porte.
  final String id;

  /// Le libellé de l'onglet. Une section empilée garde le titre de sa page.
  final String label;
  final WidgetBuilder builder;

  /// Une page qui n'existe que sur un téléphone : ailleurs, une autre page de
  /// la catégorie montre déjà la même chose, et un lien vers celle-ci ouvre la
  /// première.
  final bool handheldOnly;

  /// Sur un téléphone, la commande au bout de la barre de titre quand cette
  /// page est ouverte.
  final WidgetBuilder? action;
}

/// Une page dit combien d'éléments attendent dans un onglet de sa catégorie :
/// l'onglet [sectionId] porte ce nombre, et le perd à zéro.
///
/// Une notification qui remonte l'arbre, pour que le chiffre suive ce que la
/// page vient de charger ou de traiter sans une deuxième lecture du serveur.
class SettingsSectionCount extends Notification {
  const SettingsSectionCount(this.sectionId, this.count);

  final String sectionId;
  final int count;
}

/// Comment une catégorie montre plusieurs pages.
enum SettingsSectionsLayout {
  /// Sur un seul défilement : pour des pages courtes qu'on lit d'un trait.
  stacked,

  /// Derrière des onglets : pour des pages longues ou qui chargent beaucoup
  /// (listes, graphiques), qu'empiler rendrait interminables.
  tabbed,
}

/// Le contenu d'une catégorie, quelle que soit sa forme.
class SettingsCategoryBody extends StatelessWidget {
  const SettingsCategoryBody({
    super.key,
    required this.title,
    required this.sections,
    required this.layout,
    this.initialSection,
    this.onSection,
  });

  final String title;
  final List<SettingsSection> sections;
  final SettingsSectionsLayout layout;
  final String? initialSection;

  /// L'onglet qu'on vient d'ouvrir.
  final ValueChanged<String>? onSection;

  @override
  Widget build(BuildContext context) {
    if (sections.length > 1 && layout == SettingsSectionsLayout.tabbed) {
      return _TabbedSections(
        title: title,
        sections: sections,
        initialSection: initialSection,
        onSection: onSection,
      );
    }
    return SettingsPageFrame(
      title: title,
      appended: [
        for (final section in sections.skip(1))
          SettingsPageFrame.section(
            key: ValueKey(section.id),
            child: Builder(builder: section.builder),
          ),
      ],
      child: Builder(builder: sections.first.builder),
    );
  }
}

class _TabbedSections extends StatefulWidget {
  const _TabbedSections({
    required this.title,
    required this.sections,
    this.initialSection,
    this.onSection,
  });

  final String title;
  final List<SettingsSection> sections;
  final String? initialSection;
  final ValueChanged<String>? onSection;

  @override
  State<_TabbedSections> createState() => _TabbedSectionsState();
}

class _TabbedSectionsState extends State<_TabbedSections> {
  late String _selected = _resolve(widget.initialSection);

  /// Ce que les pages ont dit attendre, par onglet ([SettingsSectionCount]).
  final Map<String, int> _counts = {};

  void _select(String id) {
    setState(() => _selected = id);
    widget.onSection?.call(id);
  }

  String _resolve(String? id) =>
      widget.sections.any((s) => s.id == id) ? id! : widget.sections.first.id;

  @override
  void didUpdateWidget(_TabbedSections oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSection != oldWidget.initialSection) {
      _selected = _resolve(widget.initialSection);
    } else if (!widget.sections.any((s) => s.id == _selected)) {
      _selected = widget.sections.first.id;
    }
  }

  @override
  Widget build(BuildContext context) {
    final parent = SettingsLayout.maybeOf(context);
    final handheld = SettingsLayout.isHandheld(context);
    final sections = [
      for (final section in widget.sections)
        if (handheld || !section.handheldOnly) section,
    ];
    final section = sections.firstWhere((s) => s.id == _selected,
        orElse: () => sections.first);

    // Un lien vers un onglet voisin (« Tout voir » du tableau de bord vers
    // l'historique) change d'onglet sur place ; vers ailleurs, il remonte à la
    // coquille.
    return SettingsLayout(
      isWide: parent?.isWide ?? false,
      openSection: (id) {
        if (widget.sections.any((s) => s.id == id)) {
          _select(id);
        } else {
          parent?.openSection(id);
        }
      },
      child: SettingsPageFrame(
        title: widget.title,
        tabs: _SectionTabBar(
          sections: sections,
          selected: section.id,
          counts: _counts,
          onSelect: _select,
        ),
        child: NotificationListener<SettingsSectionCount>(
          onNotification: (notification) {
            setState(() =>
                _counts[notification.sectionId] = notification.count);
            return true;
          },
          child: KeyedSubtree(
            key: ValueKey(section.id),
            child: Builder(builder: section.builder),
          ),
        ),
      ),
    );
  }
}

/// Les onglets d'une catégorie : du texte souligné d'un trait blanc court,
/// comme les onglets de la barre d'Onyx, sur un filet qui sépare la page de
/// son en-tête. Distincts des segments des réglages, pour qu'on ne les
/// confonde pas avec un choix.
class _SectionTabBar extends StatelessWidget {
  const _SectionTabBar({
    required this.sections,
    required this.selected,
    required this.counts,
    required this.onSelect,
  });

  final List<SettingsSection> sections;
  final String selected;
  final Map<String, int> counts;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final tabs = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final section in sections)
            _SectionTab(
              label: section.label,
              selected: section.id == selected,
              count: counts[section.id] ?? 0,
              onTap: () => onSelect(section.id),
            ),
        ],
      ),
    );
    // Au bout du titre d'une page pleine largeur, ni filet ni ligne à elle :
    // il n'y a pas d'en-tête à séparer de la page.
    if (SettingsInlineTabs.of(context)) return tabs;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      child: Align(alignment: Alignment.centerLeft, child: tabs),
    );
  }
}

class _SectionTab extends StatefulWidget {
  const _SectionTab({
    required this.label,
    required this.selected,
    required this.count,
    required this.onTap,
  });

  final String label;
  final bool selected;

  /// Ce qui attend dans la page ; rien à zéro.
  final int count;
  final VoidCallback onTap;

  @override
  State<_SectionTab> createState() => _SectionTabState();
}

class _SectionTabState extends State<_SectionTab> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final isTv = TvScope.of(context);
    final filled = _focused && isTv;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          focusColor: Colors.transparent,
          hoverColor: Colors.transparent,
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) => setState(() => _focused = value),
          child: AnimatedContainer(
            duration: AppMotion.fade(context, AppMotion.micro),
            curve: AppMotion.curve,
            constraints: BoxConstraints(
              minHeight: AppLayout.minTouchTarget(context),
            ),
            margin: const EdgeInsets.only(right: 6),
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: filled ? FocusFill.fill : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: _focused && !isTv
                    ? AppColors.focus.withValues(alpha: 0.8)
                    : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              clipBehavior: Clip.none,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.label,
                      style: TextStyle(
                        fontSize: AppType.callout,
                        fontWeight: FontWeight.w600,
                        color: filled
                            ? FocusFill.ink
                            : selected || _hovered
                                ? AppColors.textPrimary
                                : AppColors.textSecondary,
                      ),
                    ),
                    if (widget.count > 0) ...[
                      const SizedBox(width: 6),
                      _CountBadge(widget.count),
                    ],
                  ],
                ),
                if (selected && !filled)
                  Positioned(
                    bottom: 0,
                    child: Container(
                      width: 20,
                      height: 2,
                      decoration: BoxDecoration(
                        color: AppColors.textPrimary,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Le nombre d'éléments qui attendent, en encre sur blanc.
class _CountBadge extends StatelessWidget {
  const _CountBadge(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.textPrimary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$count',
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: AppColors.background,
          fontSize: AppType.caption,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
