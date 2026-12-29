import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../l10n/tr.dart';
import '../../navigation/shell_navigator.dart';
import '../../providers/library_provider.dart';
import '../../providers/search_provider.dart';
import '../../services/api_client.dart';
import '../../theme/app_colors.dart';
import '../../theme/app_icons.dart';
import '../../theme/app_motion.dart';
import '../../tv/tv_deferred_keyboard.dart';
import '../../widgets/global/assistant/assistant_countdown.dart';
import '../../widgets/global/assistant/assistant_wait.dart';
import '../../widgets/global/glass_chrome.dart';
import '../../utils/app_platform.dart';
import '../requests/assistant/recommend_session.dart';
import '../search/desktop/desktop_search_controller.dart';
import '../search/desktop/desktop_search_hotkey.dart';
import '../search/desktop/desktop_search_route.dart';
import '../search/desktop/desktop_search_sheet.dart';
import '../search/recent_searches.dart';
import 'header_page_search.dart';

/// Le champ de recherche de l'en-tête du bureau (ADR-0139).
///
/// Le focus, un clic, Ctrl K ou « / » ouvrent la recherche : le voile de
/// [DesktopSearchRoute] descend sur la page, et [ShellDesktopHeader] fait
/// glisser ce champ au centre à la place des onglets. Le champ garde le focus
/// tout du long : la frappe filtre, Bas fait entrer les flèches dans la
/// grille, Entrée ouvre la fiche du titre sélectionné, Ctrl + Entrée lance le
/// film, Échap referme et rend la page d'avant.
///
/// [SearchProvider.isExpanded] dit à l'en-tête que la recherche est ouverte ;
/// [SearchProvider.query] porte la frappe jusqu'à la feuille.
///
/// Recherche ouverte, l'étoile au bout du champ le fait changer de rôle (ADR
/// 2026-12-07-fytroz-la-recherche-a-un-mode-assistant) : on y décrit ce
/// qu'on a envie de regarder, Entrée le demande à l'assistant, et la feuille
/// montre sa conversation à la place des résultats
/// ([SearchProvider.isAssistant]). L'étoile n'existe que si l'assistant est
/// ouvert au compte.
///
/// Sur un onglet qui a sa propre recherche ([HeaderPageSearch], l'onglet
/// Demandes), le champ prend la sienne : la frappe filtre la page en place,
/// sans voile ni feuille. Il s'ouvre pourtant de la même façon, au centre et
/// élargi, tant qu'il a le focus.
///
/// Le téléphone et le téléviseur gardent leur recherche (`GlassCatalogSearch`).
class DesktopHeaderSearch extends StatefulWidget {
  const DesktopHeaderSearch({super.key, required this.width, this.tab});

  /// La largeur du champ, que l'en-tête anime entre repos et ouverture.
  final double width;

  /// L'onglet affiché, null quand une fiche le recouvre : sa recherche, s'il
  /// en a une, prend le champ.
  final String? tab;

  @override
  State<DesktopHeaderSearch> createState() => _DesktopHeaderSearchState();
}

class _DesktopHeaderSearchState extends State<DesktopHeaderSearch>
    implements DesktopSearchSummoner {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode(debugLabel: 'desktop-header-search');
  final DesktopSearchController _selection = DesktopSearchController();

  /// La conversation avec l'assistant. Elle vit avec l'en-tête : refermer la
  /// recherche ou ouvrir un titre ne l'efface pas.
  late final RecommendSession _assistant =
      RecommendSession(context.read<ApiClient>());

  /// Le champ et la demande qui attend son tour : elle y revient, s'y
  /// retouche, et le champ se vide quand elle part seule (ADR
  /// 2026-12-08-fytroz-l-assistant-attend-son-tour).
  late final AssistantDraftSync _draft;

  /// Garde le champ en vie quand l'infobulle change de forme. Ouverte, la
  /// recherche vide le message de l'infobulle : [Tooltip] rend alors son
  /// enfant seul, sans son habillage, et sans clé le champ était démonté puis
  /// recréé. Son `EditableText` fermait la connexion de saisie, alors que le
  /// [_focusNode], qui est à nous, gardait le focus : le champ semblait actif
  /// mais n'entendait plus le clavier, et il fallait cliquer une seconde fois.
  final GlobalKey _fieldKey = GlobalKey(debugLabel: 'desktop-header-field');

  RecentSearches? _recents;

  /// La feuille de résultats, tant qu'elle est dans la pile.
  DesktopSearchRoute<void>? _route;

  /// La page sur laquelle on était en ouvrant la recherche : celle où l'on
  /// revient en la refermant, fiches ouvertes depuis les résultats comprises.
  Route<dynamic>? _routeBefore;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
    DesktopSearchHotkey.register(this);
    _assistant.addListener(_onAssistantChanged);
    _draft = AssistantDraftSync(wait: _assistant.wait, controller: _controller);
    HeaderPageSearches.instance.addListener(_onPageSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LibraryProvider>().ensureCatalogLoaded();
    });
  }

  @override
  void dispose() {
    DesktopSearchHotkey.unregister(this);
    HeaderPageSearches.instance.removeListener(_onPageSearchChanged);
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    _controller.dispose();
    _selection.dispose();
    _recents?.dispose();
    _draft.dispose();
    _assistant
      ..removeListener(_onAssistantChanged)
      ..dispose();
    super.dispose();
  }

  /// L'étoile apparaît quand le serveur répond que l'assistant est ouvert au
  /// compte, et le champ se grise le temps d'une réponse.
  void _onAssistantChanged() {
    if (mounted) setState(() {});
  }

  bool get _assistantMode => context.read<SearchProvider>().isAssistant;

  /// La recherche de l'onglet affiché, s'il en a une.
  HeaderPageSearch? get _page {
    final tab = widget.tab;
    return tab == null ? null : HeaderPageSearches.instance.of(tab);
  }

  /// Une page s'inscrit ou change de vue. Elle peut le faire pendant une
  /// construction ou en se démontant : le champ attend alors la fin de
  /// l'image pour se redessiner.
  void _onPageSearchChanged() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  /// Les recherches récentes du profil ouvert, rechargées quand il change.
  RecentSearches _recentsFor(String? profileKey) {
    final current = _recents;
    if (current != null && current.profileKey == profileKey) return current;
    current?.dispose();
    return _recents = RecentSearches(profileKey);
  }

  bool get _isOpen => _route?.isActive ?? false;

  /// Une page (une fiche, les paramètres) recouvre les résultats.
  bool get _isCovered => _isOpen && !_route!.isCurrent;

  /// Le raccourci, tel que l'infobulle du champ le nomme.
  static String get _shortcutLabel => AppPlatform.isMacOS ? '⌘ K' : 'Ctrl K';

  /// L'infobulle attend qu'on s'arrête sur le champ : elle n'apparaît pas
  /// sous un pointeur qui le traverse pour cliquer.
  static const Duration _tooltipDelay = Duration(milliseconds: 700);

  // ---------------------------------------------------------------------
  // Raccourci (Ctrl K, « / »)

  @override
  bool get canSummon {
    if (!mounted) return false;
    // Le lecteur plein écran, un dialogue ou un menu recouvrent la coquille :
    // la touche ne doit pas ouvrir une recherche qu'on ne verrait pas.
    return ModalRoute.of(context)?.isCurrent ?? true;
  }

  @override
  void summon() {
    final page = _page;
    final controller = page?.controller ?? _controller;
    controller.selection =
        TextSelection(baseOffset: 0, extentOffset: controller.text.length);
    // Une fiche recouvre les résultats : le focus seul n'y ramène pas.
    if (page == null && (_isCovered || _focusNode.hasFocus)) _open();
    _focusNode.requestFocus();
  }

  // ---------------------------------------------------------------------
  // Ouvrir, refermer

  void _onFocusChanged() {
    if (_page != null) {
      // La recherche d'une page filtre sur place : pas de voile, mais le
      // champ glisse au centre comme ailleurs, et revient en perdant le
      // focus (Échap, un clic dans la page, le rappel « ‹ Demandes »).
      context.read<SearchProvider>().setExpanded(_focusNode.hasFocus);
    } else if (_focusNode.hasFocus && !_isOpen) {
      // Recherche déjà ouverte, le focus ne ramène pas aux résultats : un menu
      // de l'en-tête le rend au champ en se fermant, et les paramètres que ce
      // menu venait d'ouvrir se refermaient aussitôt. Un clic dans le champ
      // ([_onFieldPressed]), la frappe ou le raccourci y ramènent.
      _open();
    }
    setState(() {});
  }

  /// Un clic dans le champ ramène aux résultats qu'une page recouvre, qu'il ait
  /// déjà le focus ou non.
  void _onFieldPressed(PointerDownEvent _) {
    if (_page == null && _isCovered) _open();
  }

  @override
  void didUpdateWidget(DesktopHeaderSearch oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Une fiche s'ouvre ou l'onglet change pendant que le champ d'une page
    // est ouvert : sans voile derrière lui, il n'a plus à rester au centre.
    if (oldWidget.tab != widget.tab && _page == null && !_isOpen) {
      final search = context.read<SearchProvider>();
      if (search.isExpanded) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_isOpen) search.setExpanded(false);
        });
      }
    }
  }

  /// Ouvre la feuille, ou y ramène quand une fiche ouverte depuis les
  /// résultats la recouvre.
  void _open() {
    final navigator = shellNavigatorOf(context);
    final open = _route;
    if (open != null && open.isActive) {
      if (!open.isCurrent) navigator.popUntil((route) => route == open);
      return;
    }

    // Un prédicat vrai d'emblée ne retire rien : il donne la page du dessus.
    navigator.popUntil((route) {
      _routeBefore = route;
      return true;
    });
    final recents = _recents!;
    // Ce que le compte peut attendre de l'assistant a pu changer.
    _assistant.refreshAccess();
    final route = DesktopSearchRoute<void>(
      builder: (_) => DesktopSearchSheet(
        controller: _selection,
        assistant: _assistant,
        recents: recents,
        onPickRecent: _pickRecent,
        onReturn: _refocus,
      ),
    );
    _route = route;
    _selection.restart();
    context.read<SearchProvider>().setExpanded(true);
    navigator.push(route).whenComplete(() {
      if (!identical(_route, route)) return;
      // Refermée sans Échap : Retour de la souris, un onglet choisi, le
      // rappel de la page à gauche de l'en-tête.
      _route = null;
      _routeBefore = null;
      if (mounted) _reset();
    });
  }

  /// Referme la feuille et rend la page d'avant.
  void _close() {
    final route = _route;
    final before = _routeBefore;
    _route = null;
    _routeBefore = null;
    _reset();
    if (route == null || !route.isActive) return;
    final navigator = route.navigator!;
    if (route.isCurrent) {
      navigator.pop();
      return;
    }
    // Une fiche recouvre les résultats. Ils partent d'abord de dessous, sans
    // se voir ; puis la fiche se referme par son propre geste.
    navigator.removeRoute(route);
    navigator.popUntil(
      (r) => (before != null && before.isActive) ? r == before : r.isFirst,
    );
  }

  void _reset() {
    // Le champ se vide en refermant : la demande qui attendait n'a plus où
    // se retoucher, elle ne part pas.
    _assistant.wait.cancel();
    _controller.clear();
    context.read<SearchProvider>().clear();
    _selection.restart();
    _focusNode.unfocus();
  }

  void _refocus() {
    if (mounted && _isOpen) _focusNode.requestFocus();
  }

  // ---------------------------------------------------------------------
  // Frappe et touches

  void _onChanged(String value) {
    final page = _page;
    if (page != null) {
      page.onChanged(value);
      setState(() {});
      return;
    }
    // À l'assistant, on écrit une demande : rien ne se filtre en la tapant.
    if (_assistantMode) {
      setState(() {});
      _open();
      return;
    }
    context.read<SearchProvider>().setQuery(value);
    _selection.restart();
    // Reprendre la frappe sur une fiche ouverte depuis les résultats ramène
    // aux résultats, au lieu de filtrer une grille qu'on ne voit pas.
    _open();
  }

  void _pickRecent(String query) {
    _controller.value = TextEditingValue(
      text: query,
      selection: TextSelection.collapsed(offset: query.length),
    );
    _onChanged(query);
    _focusNode.requestFocus();
  }

  void _clearText() {
    (_page?.controller ?? _controller).clear();
    _onChanged('');
    _focusNode.requestFocus();
  }

  /// L'étoile : le champ passe de la recherche à l'assistant, ou en revient.
  /// Il repart vide, une recherche n'est pas une demande.
  void _toggleAssistant() {
    final search = context.read<SearchProvider>();
    _assistant.wait.cancel();
    _controller.clear();
    search
      ..setQuery('')
      ..setAssistant(!search.isAssistant);
    _selection.restart();
    _open();
    _focusNode.requestFocus();
  }

  void _onSubmitted(String _) {
    final page = _page;
    if (page != null) {
      page.onSubmitted?.call();
      return;
    }
    if (!_isOpen) return;
    // Entrée ramène d'abord aux résultats : elle ouvrirait un titre qu'on ne
    // voit pas.
    if (_isCovered) {
      _open();
      return;
    }
    if (_assistantMode) {
      final question = _controller.text.trim();
      // Pendant le décompte, Entrée ne fait rien : la demande retouchée
      // partira seule.
      if (question.isEmpty ||
          _assistant.thinking ||
          _assistant.spent ||
          _assistant.wait.active) {
        return;
      }
      _controller.clear();
      _assistant.ask(question);
      setState(() {});
      return;
    }
    final keyboard = HardwareKeyboard.instance;
    _selection.activate(
      play: keyboard.isControlPressed || keyboard.isMetaPressed,
    );
  }

  /// Une flèche que la grille prend, ou null pour la laisser au champ.
  bool _arrow(TraversalDirection direction) =>
      _isOpen &&
      !_isCovered &&
      !_assistantMode &&
      _selection.arrow(direction);

  @override
  Widget build(BuildContext context) {
    _recentsFor(RecentSearches.watchProfileKey(context));
    final open = context.select<SearchProvider, bool>((s) => s.isExpanded);
    final assistant =
        context.select<SearchProvider, bool>((s) => s.isAssistant);
    final focused = _focusNode.hasFocus;
    final page = _page;
    final controller = page?.controller ?? _controller;
    final hasText = controller.text.isNotEmpty;

    return Actions(
      actions: <Type, Action<Intent>>{
        ExtendSelectionVerticallyToAdjacentLineIntent: _VerticalArrowAction(
          (forward) => _arrow(
            forward ? TraversalDirection.down : TraversalDirection.up,
          ),
        ),
        ExtendSelectionByCharacterIntent: _HorizontalArrowAction(
          browsing: () => _isOpen && _selection.browsing,
          step: (forward) => _arrow(
            forward ? TraversalDirection.right : TraversalDirection.left,
          ),
        ),
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) {
            if (_isOpen) {
              _close();
            } else {
              _focusNode.unfocus();
            }
            return null;
          },
        ),
      },
      child: TvDeferredKeyboard(
        fieldFocusNode: _focusNode,
        borderRadius: BorderRadius.circular(17),
        builder: (context, focusNode, canRequestFocus) => Tooltip(
          // Le raccourci se dit au survol, pas dessiné dans le champ : des
          // touches peintes dans l'en-tête l'alourdissaient.
          message: open ? '' : tr('Rechercher ({0})', [_shortcutLabel]),
          waitDuration: _tooltipDelay,
          child: AnimatedContainer(
            key: _fieldKey,
            duration: AppMotion.move(context),
            curve: AppMotion.curve,
            width: widget.width,
            child: Listener(
              onPointerDown: _onFieldPressed,
              child: GlassSearchInput(
                controller: controller,
                focusNode: _focusNode,
                canRequestFocus: canRequestFocus,
                onChanged: _onChanged,
                onSubmitted: _onSubmitted,
                onClear: _clearText,
                hint: page != null
                    ? page.hint
                    : assistant
                        ? tr('Décris ce que tu as envie de regarder')
                        : open
                            ? tr('Titre, film, série…')
                            : tr('Rechercher'),
                focused: focused,
                hasText: hasText,
                leadingIcon: assistant ? AppIcons.isNew : null,
                maxLength:
                    assistant ? RecommendSession.maxQuestionLength : null,
                // Un clic ailleurs : le champ d'une page lâche le focus et
                // revient à sa place. Sous le voile, il le garde du début à la
                // fin (ADR-0139) : on clique une affiche, une pastille, et la
                // frappe continue.
                onTapOutside:
                    page != null ? (_) => _focusNode.unfocus() : (_) {},
                trailing: page == null && open && _assistant.access.available
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (assistant)
                            _Countdown(
                              wait: _assistant.wait,
                              size:
                                  GlassSearchInput.heightFor(large: false) - 8,
                            ),
                          _AssistantToggle(
                              active: assistant, onTap: _toggleAssistant),
                        ],
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Le décompte au bout du champ, le temps qu'une demande attend son tour.
class _Countdown extends StatelessWidget {
  const _Countdown({required this.wait, required this.size});

  final AssistantWait wait;
  final double size;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: wait,
      builder: (context, _) => wait.active
          ? Padding(
              padding: const EdgeInsets.only(right: 4),
              child: AssistantCountdownRing(wait: wait, size: size),
            )
          : const SizedBox.shrink(),
    );
  }
}

/// L'étoile au bout du champ : elle le fait parler à l'assistant, puis
/// revenir à la recherche.
class _AssistantToggle extends StatelessWidget {
  const _AssistantToggle({required this.active, required this.onTap});

  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final height = GlassSearchInput.heightFor(large: false);
    return Padding(
      padding: const EdgeInsets.only(right: 3),
      child: IconButton(
        onPressed: onTap,
        isSelected: active,
        tooltip: active
            ? tr('Revenir à la recherche')
            : tr('Assistant : que regarder ?'),
        padding: EdgeInsets.zero,
        constraints:
            BoxConstraints(minWidth: height - 6, minHeight: height - 6),
        style: IconButton.styleFrom(
          backgroundColor:
              active ? AppColors.primary.withValues(alpha: 0.28) : null,
          // Sa place est celle de la croix voisine, pas les 48 points d'une
          // cible tactile : le champ ne fait que 34 points de haut.
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: Icon(
          AppIcons.isNew,
          size: 15,
          color: active ? AppColors.textPrimary : AppColors.accentMuted,
        ),
      ),
    );
  }
}

/// Haut et Bas dans le champ : la grille les prend quand elle peut, sinon
/// ils gardent leur sens de champ (curseur au début, à la fin).
///
/// Les actions du champ de Flutter se laissent remplacer par un ancêtre
/// (`Action.overridable`) : c'est par là que passent les flèches, sans
/// second gestionnaire de touches (ADR-0110).
///
/// Le champ range Haut, Bas, Page précédente et Page suivante sous une seule
/// action, typée [DirectionalCaretMovementIntent]. Depuis Flutter 3.47, le
/// remplaçant se cherche sous le type exact de l'intention
/// ([ExtendSelectionVerticallyToAdjacentLineIntent]) et non plus sous ce
/// type commun : déclarée pour celui-ci, l'action n'était plus jamais
/// trouvée et Bas restait au curseur (ADR-0167). Page précédente et Page
/// suivante gardent l'action du champ.
class _VerticalArrowAction extends Action<DirectionalCaretMovementIntent> {
  _VerticalArrowAction(this.take);

  final bool Function(bool forward) take;

  @override
  Object? invoke(DirectionalCaretMovementIntent intent) {
    if (intent is ExtendSelectionVerticallyToAdjacentLineIntent &&
        intent.collapseSelection &&
        take(intent.forward)) {
      return null;
    }
    return callingAction?.invoke(intent);
  }
}

/// Gauche et Droite : le curseur du champ, sauf quand Bas a fait entrer les
/// flèches dans la grille.
class _HorizontalArrowAction extends Action<ExtendSelectionByCharacterIntent> {
  _HorizontalArrowAction({required this.browsing, required this.step});

  final bool Function() browsing;
  final bool Function(bool forward) step;

  @override
  Object? invoke(ExtendSelectionByCharacterIntent intent) {
    if (intent.collapseSelection && browsing() && step(intent.forward)) {
      return null;
    }
    return callingAction?.invoke(intent);
  }
}
