import 'package:material_ui/material_ui.dart';

import '../../../theme/app_colors.dart';
import '../../../theme/app_type.dart';
import '../../../tv/tv_mode.dart';
import '../../../tv/tv_touchpad_pace.dart';
import 'settings_card.dart';
import 'settings_switch_theme.dart';

/// Ce que la coquille dit aux pages : sont-elles affichées à côté de la
/// navigation (titre dans la page) ou poussées seules (titre dans la barre).
class SettingsLayout extends InheritedWidget {
  const SettingsLayout({
    super.key,
    required this.isWide,
    required this.openSection,
    required super.child,
  });

  final bool isWide;

  /// Ouvre une autre catégorie — « Tout voir » du tableau de bord vers
  /// l'historique, par exemple.
  final void Function(String sectionId) openSection;

  static SettingsLayout? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsLayout>();

  /// Un écran tenu en main : ni la page large d'un ordinateur, ni un
  /// téléviseur, qui garde ses listes à la télécommande.
  static bool isHandheld(BuildContext context) {
    final layout = maybeOf(context);
    return layout != null && !layout.isWide && !TvScope.of(context);
  }

  @override
  bool updateShouldNotify(SettingsLayout oldWidget) =>
      isWide != oldWidget.isWide;
}

/// Comment une page est montée dans sa catégorie.
///
/// Une catégorie de la navigation peut réunir plusieurs pages : empilées sur
/// un seul défilement (la première porte la page, les suivantes deviennent des
/// sections), ou derrière des onglets. Les pages n'en savent rien : elles
/// construisent toujours un [SettingsPage], et c'est lui qui lit ce cadre.
class SettingsPageFrame extends InheritedWidget {
  /// La page qui porte la catégorie : son titre est celui de la navigation,
  /// [tabs] se place sous le titre et [appended] après ses groupes.
  const SettingsPageFrame({
    super.key,
    required this.title,
    this.tabs,
    this.appended = const [],
    required super.child,
  })  : asSection = false,
        embedded = false;

  /// Une page posée sous une autre : un intertitre, pas de défilement à elle.
  const SettingsPageFrame.section({super.key, required super.child})
      : title = null,
        tabs = null,
        appended = const [],
        asSection = true,
        embedded = false;

  /// Une page dont on ne garde que les cartes, posées dans une autre : la
  /// page Serveur réunit ainsi les services, la sécurité, les journaux, le
  /// message à tous et les serveurs liés, qui restent écrits chacun à part.
  const SettingsPageFrame.embedded({super.key, required super.child})
      : title = null,
        tabs = null,
        appended = const [],
        asSection = false,
        embedded = true;

  final String? title;
  final Widget? tabs;
  final List<Widget> appended;
  final bool asSection;
  final bool embedded;

  static SettingsPageFrame? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsPageFrame>();

  @override
  bool updateShouldNotify(SettingsPageFrame oldWidget) =>
      title != oldWidget.title ||
      tabs != oldWidget.tabs ||
      appended != oldWidget.appended ||
      asSection != oldWidget.asSection ||
      embedded != oldWidget.embedded;
}

/// Dit aux onglets d'une catégorie qu'ils sont posés au bout du titre, sur la
/// ligne d'en-tête d'une page pleine largeur, et non sous lui : ils n'y
/// tirent pas le filet qui sépare la page de son en-tête.
class SettingsInlineTabs extends InheritedWidget {
  const SettingsInlineTabs({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SettingsInlineTabs>() != null;

  @override
  bool updateShouldNotify(SettingsInlineTabs oldWidget) => false;
}

class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.title,
    required this.description,
    this.children = const [],
    this.actions = const [],
    this.onRefresh,
    this.maxWidth = listMaxWidth,
    this.headerTrailing,
    this.headerTrailingMaxWidth = 560,
    this.fill = false,
    this.inlineDescription = false,
    this.body,
  });

  /// La page prend toute la largeur à côté de la navigation, avec des marges
  /// et des écarts serrés, et son titre, ses onglets et ses commandes tiennent
  /// sur une ligne (ADR 2026-12-02-tsuky-administration-pleine-largeur). Les
  /// pages de l'utilisateur aussi, depuis l'ADR
  /// 2026-12-09-tsuky-parametres-utilisateur-pleine-largeur. Hors de l'écran
  /// large des paramètres, la page garde sa colonne de [maxWidth].
  final bool fill;

  /// Le contenu d'une page [fill] qui ne défile pas d'un bloc : il reçoit
  /// toute la hauteur sous l'en-tête et fait défiler ses volets lui-même, pour
  /// que le titre, les filtres et la fiche restent à l'écran. Remplace
  /// [children] ; ne vaut que sur l'écran large des paramètres, à l'appelant
  /// de s'en assurer.
  final Widget? body;

  /// Une page de l'utilisateur en pleine largeur garde sa phrase, posée au
  /// bout du titre : elle dit à qui s'appliquent les réglages (ADR-0100). Une
  /// page d'administration s'en passe sur un écran large (ADR
  /// 2026-12-02-tsuky-administration-pleine-largeur).
  final bool inlineDescription;

  /// Une page en une colonne de groupes : au-delà, les lignes s'étirent et
  /// l'œil perd la commande au bout de son libellé.
  static const double listMaxWidth = 860;

  /// Une page en rangées de cartes ([SettingsCardRow]) : trois cartes côte à
  /// côte sur un écran de bureau.
  static const double cardsMaxWidth = 1200;

  /// La largeur d'une colonne de cartes d'une page de l'utilisateur en
  /// pleine largeur ([SettingsCardColumns.minColumnWidth]) : la place d'un
  /// libellé et de trois segments sur la même ligne.
  static const double userColumnMinWidth = 340;

  /// La largeur au-delà de laquelle la page ne s'étire plus.
  final double maxWidth;

  final String title;
  final String description;
  final List<Widget> children;
  final List<Widget> actions;
  final Future<void> Function()? onRefresh;

  /// Une commande qui règle toute la page (la période de « Mes stats ») :
  /// au bout du titre sur un écran large, sous la description ailleurs.
  final Widget? headerTrailing;

  /// La place de [headerTrailing] au bout du titre d'une page [fill]. Plus
  /// pour une page qui y met plusieurs commandes (« Mes stats »), à elle de
  /// laisser assez au titre.
  final double headerTrailingMaxWidth;

  @override
  Widget build(BuildContext context) {
    final frame = SettingsPageFrame.maybeOf(context);
    // Les interrupteurs des réglages sont blancs ; le reste de l'app garde
    // les siens.
    final theme = Theme.of(context);
    Widget themed(Widget child) => Theme(
          data: theme.copyWith(switchTheme: SettingsSwitchTheme.standard),
          child: child,
        );
    if (frame != null && frame.asSection) return themed(_section(context));
    if (frame != null && frame.embedded) {
      return themed(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: children,
      ));
    }

    final isWide = SettingsLayout.maybeOf(context)?.isWide ?? false;
    if (fill && isWide) return themed(_filled(context, frame));
    final textTheme = Theme.of(context).textTheme;
    final horizontal = isWide ? 40.0 : 20.0;
    final tabs = frame?.tabs;

    final trailing = headerTrailing;
    final header = Padding(
      padding: EdgeInsets.only(bottom: isWide ? 24 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _withTrailing(
            isWide: isWide,
            trailing: trailing,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isWide) ...[
                  Text(
                    frame?.title ?? title,
                    style: textTheme.headlineSmall?.copyWith(
                      fontSize: AppType.display,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  description,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontSize: AppType.subhead,
                    height: 1.45,
                  ),
                ),
                if (tabs != null) ...[
                  SizedBox(height: isWide ? 18 : 14),
                  tabs,
                ],
              ],
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
        ],
      ),
    );

    Widget scroll = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding:
          EdgeInsets.fromLTRB(horizontal, isWide ? 30 : 16, horizontal, 48),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [header, ...children, ...?frame?.appended],
            ),
          ),
        ),
      ],
    );
    if (onRefresh != null) {
      scroll = RefreshIndicator(onRefresh: onRefresh!, child: scroll);
    }
    // Aussi pour une page poussée seule, hors de l'écran des réglages : ses
    // lignes restent des commandes pour le pavé de la Siri Remote (ADR-0122).
    return themed(TvTouchpadPace.precise(child: scroll));
  }

  /// Une page d'administration sur un écran large : le titre, les onglets de
  /// la catégorie, puis au bout de la même ligne la commande de la page et ses
  /// actions ; dessous, les cartes sur toute la largeur.
  Widget _filled(BuildContext context, SettingsPageFrame? frame) {
    final tabs = frame?.tabs;
    final header = Padding(
      padding: const EdgeInsets.only(bottom: kSettingsDenseCardGap),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 40),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                frame?.title ?? title,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: AppType.title2,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            if (tabs != null) SettingsInlineTabs(child: tabs),
            if (inlineDescription && description.isNotEmpty)
              Text(
                description,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: AppType.subhead,
                  height: 1.4,
                ),
              ),
          ],
        ),
      ),
    );
    final trailing = [
      // Borné : une commande qui se replie (les périodes de « Mes stats »,
      // des segments dans un Flexible) a besoin de savoir sa place.
      if (headerTrailing != null)
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: headerTrailingMaxWidth),
          child: headerTrailing!,
        ),
      ...actions,
    ];
    final top = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: header),
        for (final widget in trailing) ...[
          const SizedBox(width: 8),
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: widget,
          ),
        ],
      ],
    );
    final body = this.body;
    if (body != null) {
      return TvTouchpadPace.precise(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [top, Expanded(child: body)],
          ),
        ),
      );
    }
    Widget scroll = ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
      children: [
        top,
        SettingsDensity(
          gap: kSettingsDenseCardGap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [...children, ...?frame?.appended],
          ),
        ),
      ],
    );
    if (onRefresh != null) {
      scroll = RefreshIndicator(onRefresh: onRefresh!, child: scroll);
    }
    return TvTouchpadPace.precise(child: scroll);
  }

  /// Le titre et [trailing] sur une ligne quand la page est large, l'un sous
  /// l'autre sinon.
  static Widget _withTrailing({
    required bool isWide,
    required Widget? trailing,
    required Widget child,
  }) {
    if (trailing == null) return child;
    if (!isWide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [child, const SizedBox(height: 14), trailing],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: child),
        const SizedBox(width: 24),
        // Borné, pour qu'une commande qui se replie (des segments) sache sa
        // place.
        Flexible(child: trailing),
      ],
    );
  }

  /// La page réduite à une section de celle qui la porte : un filet, un
  /// intertitre plus grand que ceux des groupes, la phrase qui dit à quoi elle
  /// sert, puis ses groupes. Le tirer-pour-actualiser appartient à la page
  /// qui défile ; une section garde ses boutons d'action.
  Widget _section(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(
            height: 1,
            thickness: 1,
            color: Colors.white.withValues(alpha: 0.08),
          ),
          const SizedBox(height: 32),
          Text(
            title,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: AppType.title2,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            description,
            style: textTheme.bodyMedium?.copyWith(
              color: AppColors.textSecondary,
              height: 1.45,
            ),
          ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ],
          const SizedBox(height: 24),
          ...children,
        ],
      ),
    );
  }
}

/// Ouvre une page de réglages par-dessus la catégorie, avec son titre dans la
/// barre : pour ce qu'on ne visite qu'en cas de besoin (le journal, installer
/// l'app ailleurs), qui encombrerait la navigation sans en avoir le poids.
///
/// Un lien de la sous-page vers une catégorie referme d'abord la sous-page.
/// Rend la main quand la sous-page se ferme, pour que l'appelant relise ce
/// qu'elle a pu changer.
Future<void> pushSettingsSubpage(
  BuildContext context, {
  required String title,
  required WidgetBuilder builder,
}) {
  final parent = SettingsLayout.maybeOf(context);
  final navigator = Navigator.of(context);
  return navigator.push(MaterialPageRoute<void>(
    builder: (routeContext) => Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(title)),
      body: SettingsLayout(
        isWide: false,
        openSection: (id) {
          navigator.pop();
          parent?.openSection(id);
        },
        child: Builder(builder: builder),
      ),
    ),
  ));
}
