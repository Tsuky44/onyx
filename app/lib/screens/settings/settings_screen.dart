import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/api_client.dart';
import '../../services/client_identity.dart';
import '../../theme/app_colors.dart';
import '../../widgets/global/profile_disc.dart';
import '../../theme/focus_fill.dart';
import '../../theme/app_motion.dart';
import '../../tv/nav/tv_region.dart';
import '../../tv/tv_mode.dart';
import '../../tv/tv_touchpad_pace.dart';
import 'settings_categories.dart';
import 'settings_search.dart';
import 'settings_sections.dart';
import 'widgets/account_profile_card.dart' show accountRoleLabel;
import 'widgets/admin/admin_pending.dart';
import 'widgets/settings_search_field.dart';
import 'widgets/settings_ui.dart';
import '../../theme/app_type.dart';
import '../../l10n/tr.dart';

export 'settings_sections.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.initialSection});

  /// La page ouverte d'emblée (une entrée du menu du compte, par exemple) :
  /// sa catégorie s'ouvre, à l'onglet de cette page s'il y en a.
  final String? initialSection;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const _wideBreakpoint = 840.0;

  /// La page demandée : une catégorie, ou une page à l'intérieur d'une
  /// catégorie (voir [SettingsCategory.opens]).
  late String _selected = widget.initialSection ?? SettingsSections.account;
  bool _pushedInitial = false;

  void _open(BuildContext context, List<SettingsCategory> categories, String id,
      {required bool wide}) {
    final category = categories.where((c) => c.opens(id)).firstOrNull;
    if (category == null) return;
    if (wide) {
      setState(() => _selected = id);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _SectionRoute(
        category: category,
        section: id,
        openSection: (next) => _open(context, categories, next, wide: false),
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final categories = settingsCategoriesFor(
      auth.permissions,
      children: auth.currentUser?.managedChildren ?? const [],
    );
    final searchIndex = buildSettingsSearchIndex(categories, auth.permissions);

    // Des commandes, quelle que soit leur hauteur : le pavé de la Siri Remote
    // les parcourt cran par cran (ADR-0122).
    return TvTouchpadPace.precise(
        child: LayoutBuilder(builder: (context, constraints) {
      final wide = constraints.maxWidth >= _wideBreakpoint;
      if (!categories.any((c) => c.opens(_selected))) {
        _selected = categories.first.id;
      }

      if (!wide && widget.initialSection != null && !_pushedInitial) {
        _pushedInitial = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            _open(context, categories, widget.initialSection!, wide: false);
          }
        });
      }

      return wide
          ? _WideSettings(
              categories: categories,
              searchIndex: searchIndex,
              selected: _selected,
              onSelect: (id) => _open(context, categories, id, wide: true),
            )
          : _CompactSettings(
              categories: categories,
              searchIndex: searchIndex,
              onSelect: (id) => _open(context, categories, id, wide: false),
            );
    }));
  }
}

class _WideSettings extends StatelessWidget {
  const _WideSettings({
    required this.categories,
    required this.searchIndex,
    required this.selected,
    required this.onSelect,
  });

  final List<SettingsCategory> categories;
  final List<SettingsSearchEntry> searchIndex;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final category = categories.firstWhere((c) => c.opens(selected));
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        // À la télécommande, droite entre dans la page et gauche revient à la
        // liste, quelle que soit la hauteur des réglages. Voir
        // [TvRegion.pane].
        child: TvRegion.panes(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TvRegion.pane(
                child: _Sidebar(
                  categories: categories,
                  searchIndex: searchIndex,
                  selected: category.id,
                  onSelect: onSelect,
                ),
              ),
              Expanded(
                child: TvRegion.pane(
                  child: DecoratedBox(
                    decoration:
                        const BoxDecoration(color: AppColors.background),
                    child: SettingsLayout(
                      isWide: true,
                      openSection: onSelect,
                      child: AnimatedSwitcher(
                        duration: AppMotion.move(context, AppMotion.micro),
                        switchInCurve: AppMotion.curve,
                        // La page qui s'efface n'est plus une cible : entrer
                        // dedans poserait le focus sur un réglage détruit
                        // l'instant d'après. Les deux enfants gardent le même
                        // emballage pour que la page ne soit pas reconstruite
                        // en changeant de rôle.
                        layoutBuilder: (currentChild, previousChildren) =>
                            Stack(
                          alignment: Alignment.center,
                          children: [
                            for (final child in previousChildren)
                              ExcludeFocus(key: child.key, child: child),
                            if (currentChild != null)
                              ExcludeFocus(
                                key: currentChild.key,
                                excluding: false,
                                child: currentChild,
                              ),
                          ],
                        ),
                        transitionBuilder: (child, animation) => FadeTransition(
                          opacity: animation,
                          child: SlideTransition(
                            position: Tween(
                              begin: const Offset(0, 0.012),
                              end: Offset.zero,
                            ).animate(animation),
                            child: child,
                          ),
                        ),
                        child: KeyedSubtree(
                          key: ValueKey(selected),
                          child: category.build(context, section: selected),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Sidebar extends StatefulWidget {
  const _Sidebar({
    required this.categories,
    required this.searchIndex,
    required this.selected,
    required this.onSelect,
  });

  final List<SettingsCategory> categories;
  final List<SettingsSearchEntry> searchIndex;
  final String selected;
  final ValueChanged<String> onSelect;

  @override
  State<_Sidebar> createState() => _SidebarState();
}

class _SidebarState extends State<_Sidebar> {
  final _search = TextEditingController();

  /// Ce qui attend une décision, en pastille au bout d'Utilisateurs et de
  /// Bibliothèque (ADR 2026-12-02-tsuky-administration-pleine-largeur). Relu
  /// à chaque changement de page : en revenant d'avoir accepté une demande,
  /// la pastille l'a comptée.
  AdminPending? _pending;

  @override
  void initState() {
    super.initState();
    _loadPending();
  }

  @override
  void didUpdateWidget(_Sidebar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) _loadPending();
  }

  Future<void> _loadPending() async {
    if (!widget.categories.any((c) => c.admin)) return;
    final pending = await AdminPending.load(
      context.read<ApiClient>(),
      context.read<AuthProvider>().permissions,
    );
    if (mounted) setState(() => _pending = pending);
  }

  int? _badgeOf(SettingsCategory category) => switch (category.id) {
        SettingsSections.users => _pending?.accessRequests,
        SettingsSections.library => _pending?.toReview,
        _ => null,
      };

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.categories;
    final selected = widget.selected;
    final onSelect = widget.onSelect;
    final searching = _search.text.trim().isNotEmpty;
    final user = categories.where((c) => !c.admin).toList();
    final admin = categories.where((c) => c.admin).toList();
    final isTv = TvScope.of(context);

    return Container(
      width: 248,
      decoration: BoxDecoration(
        color: AppColors.background,
        border: Border(
          right: BorderSide(color: Colors.white.withValues(alpha: 0.06)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 24, 16, 12),
            child: Row(
              children: [
                if (Navigator.of(context).canPop())
                  IconButton(
                    tooltip: tr('Retour'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(Icons.arrow_back_rounded),
                  ),
                const SizedBox(width: 4),
                Text(
                  tr('Paramètres'),
                  style: TextStyle(
                    fontSize: AppType.title3,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
              ],
            ),
          ),
          if (!searching)
            const Padding(
              padding: EdgeInsets.fromLTRB(8, 0, 8, 6),
              child: _AccountCard(compact: true),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 4, 14, 4),
            child: SettingsSearchField(
              controller: _search,
              onChanged: (_) => setState(() {}),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 16),
              children: [
                if (searching)
                  SettingsSearchSidebarResults(
                    index: widget.searchIndex,
                    query: _search.text,
                    onSelect: (hit) => onSelect(hit.section),
                  )
                else ...[
                  _NavHeader(tr('Mon espace')),
                  for (final c in user)
                    _NavItem(
                      category: c,
                      selected: c.id == selected,
                      autofocus: isTv && c.id == selected,
                      onTap: () => onSelect(c.id),
                    ),
                  if (admin.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    _NavHeader(tr('Administration')),
                    for (final c in admin)
                      _NavItem(
                        category: c,
                        badge: _badgeOf(c),
                        selected: c.id == selected,
                        autofocus: isTv && c.id == selected,
                        onTap: () => onSelect(c.id),
                      ),
                  ],
                ],
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 8, 22, 16),
            child: Text(
              tr('Onyx {0} · {1}',
                  [ClientIdentity.version, ClientIdentity.platform]),
              style: const TextStyle(
                  color: AppColors.textMuted, fontSize: AppType.footnote),
            ),
          ),
        ],
      ),
    );
  }
}

class _NavHeader extends StatelessWidget {
  const _NavHeader(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 12, 8),
        child: Text(
          label,
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w500,
          ),
        ),
      );
}

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.category,
    required this.selected,
    required this.onTap,
    this.autofocus = false,
    this.badge,
  });

  final SettingsCategory category;

  /// Le nombre de choses qui attendent dans cette catégorie ; rien sous 1.
  final int? badge;
  final bool selected;
  final bool autofocus;
  final VoidCallback onTap;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _focused = false;
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final selected = widget.selected;
    final isTv = TvScope.of(context);
    // Sur téléviseur, la catégorie visée se remplit de blanc et son texte
    // passe au noir (ADR-0118) : le bord bleu ne se voyait pas du canapé.
    final filled = _focused && isTv;
    final background = filled
        ? FocusFill.fill
        : selected
            ? Colors.white.withValues(alpha: 0.08)
            : _hovered || _focused
                ? Colors.white.withValues(alpha: 0.04)
                : Colors.transparent;
    final radius = BorderRadius.circular(isTv ? 22 : 10);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1.5),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          autofocus: widget.autofocus,
          borderRadius: radius,
          // Le remplissage dit déjà tout : le voile de Material le grisait.
          focusColor: isTv ? Colors.transparent : null,
          onTap: widget.onTap,
          onHover: (value) => setState(() => _hovered = value),
          onFocusChange: (value) {
            setState(() => _focused = value);
            // À la télécommande, parcourir la liste ouvre ce qu'on survole,
            // comme les réglages d'un téléviseur.
            if (value && TvScope.of(context) && !selected) widget.onTap();
          },
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 140),
            padding: EdgeInsets.symmetric(
                horizontal: isTv ? 14 : 10, vertical: isTv ? 10 : 9),
            decoration: BoxDecoration(
              color: background,
              borderRadius: radius,
              border: Border.all(
                color: _focused && !isTv
                    ? AppColors.focus.withValues(alpha: 0.8)
                    : Colors.transparent,
                width: 1.5,
              ),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 28,
                  height: 28,
                  child: Icon(
                    widget.category.icon,
                    size: 20,
                    color: filled
                        ? FocusFill.ink
                        : selected
                            ? AppColors.textPrimary
                            : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.category.label,
                    style: TextStyle(
                      fontSize: isTv ? AppType.callout : AppType.body,
                      fontWeight: selected || filled
                          ? FontWeight.w600
                          : FontWeight.w500,
                      color: filled
                          ? FocusFill.ink
                          : selected
                              ? AppColors.textPrimary
                              : AppColors.textSecondary,
                    ),
                  ),
                ),
                if ((widget.badge ?? 0) > 0)
                  Container(
                    constraints: const BoxConstraints(minWidth: 20),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                    decoration: BoxDecoration(
                      color: filled ? FocusFill.ink : AppColors.textPrimary,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${widget.badge}',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: filled ? FocusFill.fill : AppColors.background,
                        fontSize: AppType.caption,
                        fontWeight: FontWeight.w800,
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

/// Qui est connecté, et à quel serveur.
class _AccountCard extends StatelessWidget {
  const _AccountCard({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final user = auth.currentUser;
    final name = user?.username ?? '';
    final role = accountRoleLabel(auth);
    final server = auth.activeServer?.displayName ?? '';

    return Container(
      padding: EdgeInsets.all(compact ? 12 : 16),
      decoration: BoxDecoration(
        color: compact ? Colors.transparent : AppColors.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          // Le même disque que le menu du compte et « Qui regarde ? » : sa
          // couleur ou son image désigne la personne dans toute l'app.
          if (auth.activeServer case final account?)
            ProfileDisc(account: account, size: compact ? 38 : 52)
          else
            UserAvatar(name, size: compact ? 38 : 52),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: compact ? AppType.body : AppType.headline,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  server.isEmpty ? role : '$role · $server',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: AppType.footnote,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactSettings extends StatefulWidget {
  const _CompactSettings({
    required this.categories,
    required this.searchIndex,
    required this.onSelect,
  });

  final List<SettingsCategory> categories;
  final List<SettingsSearchEntry> searchIndex;
  final ValueChanged<String> onSelect;

  @override
  State<_CompactSettings> createState() => _CompactSettingsState();
}

class _CompactSettingsState extends State<_CompactSettings> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final categories = widget.categories;
    final onSelect = widget.onSelect;
    final searching = _search.text.trim().isNotEmpty;
    final user = categories.where((c) => !c.admin).toList();
    final admin = categories.where((c) => c.admin).toList();

    SettingsTile tile(SettingsCategory c) => SettingsTile(
          icon: c.icon,
          title: c.label,
          subtitle: c.hint,
          onTap: () => onSelect(c.id),
        );

    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(tr('Paramètres'))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
        children: [
          SettingsSearchField(
            controller: _search,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          if (searching)
            SettingsSearchResults(
              index: widget.searchIndex,
              query: _search.text,
              onSelect: (hit) => onSelect(hit.section),
            )
          else ...[
            const _AccountCard(),
            const SizedBox(height: 24),
            SettingsGroup(
              title: tr('Mon espace'),
              children: [for (final c in user) tile(c)],
            ),
            if (admin.isNotEmpty)
              SettingsGroup(
                title: tr('Administration'),
                children: [for (final c in admin) tile(c)],
              ),
          ],
          Center(
            child: Text(
              tr('Onyx {0} · {1}',
                  [ClientIdentity.version, ClientIdentity.platform]),
              style: const TextStyle(
                  color: AppColors.textMuted, fontSize: AppType.footnote),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionRoute extends StatefulWidget {
  const _SectionRoute({
    required this.category,
    required this.section,
    required this.openSection,
  });

  final SettingsCategory category;
  final String section;
  final ValueChanged<String> openSection;

  @override
  State<_SectionRoute> createState() => _SectionRouteState();
}

class _SectionRouteState extends State<_SectionRoute> {
  /// La page ouverte : sa commande est au bout de la barre de titre.
  late String _section = widget.section;

  @override
  Widget build(BuildContext context) {
    final sections = widget.category.sections;
    final action = sections
        .firstWhere((s) => s.id == _section, orElse: () => sections.first)
        .action;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(widget.category.label),
        actions: [
          if (action != null && !TvScope.of(context)) ...[
            action(context),
            const SizedBox(width: 8),
          ],
        ],
      ),
      body: SettingsLayout(
        isWide: false,
        openSection: widget.openSection,
        child: widget.category.build(
          context,
          section: widget.section,
          onSection: (id) => setState(() => _section = id),
        ),
      ),
    );
  }
}
