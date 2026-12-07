import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../l10n/tr.dart';
import '../../../models/media_request.dart';
import '../../../models/models.dart';
import '../../../models/watch_list.dart';
import '../../../providers/library_provider.dart';
import '../../../providers/watch_lists_provider.dart';
import '../../../services/api_client.dart';
import '../../../services/unavailable_titles_search.dart';
import '../../../theme/app_colors.dart';
import '../../../theme/app_icons.dart';
import '../../../theme/app_type.dart';
import '../../../utils/poster_url.dart';
import '../../../utils/responsive.dart';
import '../../../widgets/global/adaptive_panel.dart';
import '../../../widgets/global/app_network_image.dart';
import '../../../widgets/global/onyx_menu.dart';
import '../../../widgets/global/onyx_toast.dart';
import '../../player/widgets/onyx/onyx_capsule_button.dart';
import '../../requests/request_availability.dart';
import '../../requests/widgets/request_search_field.dart';
import '../../search/search_shelves.dart';
import '../list_section_actions.dart' show listErrorText;
import 'list_add_seasons.dart';

/// Ouvre « Ajouter » pour une liste : on y cherche un film ou une série et on
/// l'ajoute sans quitter la liste, autant de fois qu'on veut (ADR
/// 2026-12-07-fytroz-un-assistant-compose-une-liste). Un panneau collé au
/// bouton [anchor] sur grand écran, une feuille du bas sur téléphone
/// (ADR-0131).
Future<void> showListAddPanel(
  BuildContext context, {
  required WatchList list,
  BuildContext? anchor,
}) {
  return showAdaptivePanel<void>(
    context,
    anchor: anchor,
    width: 440,
    estimatedHeight: 600,
    sheetColor: AppColors.surfaceElevated,
    dragHandle: true,
    builder: (_) => ListAddPanel(listId: list.id, listName: list.displayName),
  );
}

/// Ce que le panneau filtre : tout, les films ou les séries.
enum _Kind { all, movies, shows }

/// Un résultat de la recherche, du serveur ou du catalogue, ramené à ce que
/// le panneau en montre.
class _Result {
  _Result.server(Media media, String? baseUrl)
      : title = ListableTitle.server(media),
        tmdbId = media.tmdbId ?? 0,
        year = (media.releaseDate ?? '').length >= 4
            ? media.releaseDate!.substring(0, 4)
            : null,
        posterUrl = cardPosterUrl(media.posterUrl, serverBaseUrl: baseUrl);

  _Result.catalog(RequestMediaItem item)
      : title = ListableTitle.catalog(item),
        tmdbId = item.id,
        year = item.year,
        posterUrl = item.posterUrl;

  final ListableTitle title;
  final int tmdbId;
  final String? year;
  final String? posterUrl;

  /// Ce qui distingue ce titre dans le panneau.
  String get key => title.isOnServer
      ? 'media:${title.mediaId}'
      : '${title.mediaType.wire}:$tmdbId';

  /// La clé d'une saison de cette série, rangée seule.
  String seasonKey(int season) => '$key:s$season';

  /// Ce titre est-il [item], déjà rangé dans la liste ? Avec [season], cette
  /// saison de la série : la série et chacune de ses saisons sont des
  /// éléments distincts.
  bool isItem(WatchListItem item, {int season = 0}) {
    if (item.seasonNumber != season) return false;
    if (title.isOnServer && item.mediaId == title.mediaId) return true;
    return tmdbId > 0 &&
        item.tmdbId == tmdbId &&
        item.mediaType == title.mediaType;
  }
}

/// Le contenu de « Ajouter » : un champ, un filtre, la catégorie où ranger,
/// puis les titres du serveur et ceux du catalogue. Chaque « + » part tout de
/// suite au serveur et devient une coche ; la retoucher retire le titre.
class ListAddPanel extends StatefulWidget {
  const ListAddPanel({
    super.key,
    required this.listId,
    required this.listName,
  });

  final int listId;
  final String listName;

  @override
  State<ListAddPanel> createState() => _ListAddPanelState();
}

class _ListAddPanelState extends State<ListAddPanel> {
  final _query = TextEditingController();
  late final UnavailableTitlesSearch _catalog =
      UnavailableTitlesSearch(context.read<ApiClient>());

  _Kind _kind = _Kind.all;
  int _sectionId = 0;

  /// Les titres ajoutés depuis l'ouverture, avec l'élément créé : de quoi
  /// les retirer d'une touche.
  final Map<String, int> _added = {};
  final Set<String> _pending = {};

  /// Les séries dont les saisons sont dépliées.
  final Set<String> _unfolded = {};

  WatchListsProvider get _lists => context.read<WatchListsProvider>();

  @override
  void initState() {
    super.initState();
    _catalog.addListener(_repaint);
    // Le chargement prévient ses écouteurs tout de suite : pas pendant la
    // construction de ce panneau.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<LibraryProvider>().ensureCatalogLoaded();
    });
  }

  @override
  void dispose() {
    _catalog
      ..removeListener(_repaint)
      ..dispose();
    _query.dispose();
    super.dispose();
  }

  void _repaint() {
    if (mounted) setState(() {});
  }

  /// Ajoute [title], que le panneau suit sous [key] : un titre entier, ou une
  /// saison d'une série.
  Future<void> _add(String key, ListableTitle title) async {
    if (_pending.contains(key)) return;
    setState(() => _pending.add(key));
    try {
      final item = await _lists.addTitle(widget.listId, title);
      if (_sectionId != 0) {
        await _lists.arrangeItems(widget.listId, _sectionId, [item.id]);
      }
      if (mounted) setState(() => _added[key] = item.id);
    } catch (error) {
      debugPrint('ListAddPanel: add refused: $error');
      if (mounted) {
        showOnyxToast(
            context, listErrorText(error, tr('Impossible d’ajouter ce titre.')),
            error: true);
      }
    } finally {
      if (mounted) setState(() => _pending.remove(key));
    }
  }

  Future<void> _takeBack(String key) async {
    final itemId = _added[key];
    if (itemId == null || _pending.contains(key)) return;
    setState(() => _pending.add(key));
    try {
      await _lists.removeItem(widget.listId, itemId);
      if (mounted) setState(() => _added.remove(key));
    } catch (error) {
      debugPrint('ListAddPanel: removal refused: $error');
      if (mounted) {
        showOnyxToast(context,
            listErrorText(error, tr('Impossible de retirer ce titre.')),
            error: true);
      }
    } finally {
      if (mounted) setState(() => _pending.remove(key));
    }
  }

  /// Ajoutée ici : la coche la retire. Déjà dans la liste avant : elle ne
  /// fait que le dire.
  ListAddState _stateOf(String key, bool Function(WatchListItem) isItem,
          List<WatchListItem> items) =>
      _added.containsKey(key)
          ? ListAddState.added
          : items.any(isItem)
              ? ListAddState.alreadyThere
              : ListAddState.addable;

  bool _keeps(WatchListMediaType type) => switch (_kind) {
        _Kind.all => true,
        _Kind.movies => type == WatchListMediaType.movie,
        _Kind.shows => type == WatchListMediaType.show,
      };

  @override
  Widget build(BuildContext context) {
    final library = context.watch<LibraryProvider>();
    final lists = context.watch<WatchListsProvider>();
    final detail = lists.detail(widget.listId);
    final items = detail?.items ?? const <WatchListItem>[];
    final sections = lists.supportsSections
        ? detail?.sections ?? const <WatchListSection>[]
        : const <WatchListSection>[];
    final baseUrl = context.read<ApiClient>().baseUrl;
    final query = _query.text.trim();
    // Sans compagnon de demandes, le catalogue ne répond pas : la recherche
    // reste celle du serveur.
    _catalog.search(query, enabled: canRequestMedia(context, listen: true));

    final List<_Result> held;
    final List<_Result> absent;
    if (query.isEmpty) {
      held = [
        for (final media in SearchShelves.recentlyAdded(library, 12))
          _Result.server(media, baseUrl),
      ];
      absent = const [];
    } else {
      final shelves =
          SearchShelves.of(library, query, catalog: _catalog.resultsFor(query));
      held = [for (final m in shelves.library) _Result.server(m, baseUrl)];
      absent = [for (final i in shelves.unavailable) _Result.catalog(i)];
    }
    final rows = <Widget>[
      ..._group(
        query.isEmpty
            ? tr('Derniers ajouts du serveur')
            : tr('Sur ton serveur'),
        held,
        items,
      ),
      ..._group(tr('Dans le catalogue'), absent, items),
    ];

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Text(
            tr('Ajouter à « {0} »', [widget.listName]),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppType.headline,
              fontWeight: FontWeight.w600,
              color: AppColors.textPrimary,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: RequestSearchField(
            controller: _query,
            hint: tr('Rechercher un film ou une série'),
            onChanged: _repaint,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final (kind, label) in [
                (_Kind.all, tr('Tout')),
                (_Kind.movies, tr('Films')),
                (_Kind.shows, tr('Séries')),
              ])
                OnyxCapsuleButton(
                  label: label,
                  selected: _kind == kind,
                  onPressed: () => setState(() => _kind = kind),
                ),
              if (sections.isNotEmpty)
                _SectionChoice(
                  sections: sections,
                  selected: _sectionId,
                  onChanged: (id) => setState(() => _sectionId = id),
                ),
            ],
          ),
        ),
        const Divider(height: 1, color: AppColors.border),
        Flexible(
          child: rows.isEmpty
              ? _Nothing(searching: query.isNotEmpty)
              : ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  children: rows,
                ),
        ),
        const Divider(height: 1, color: AppColors.border),
        Padding(
          padding: EdgeInsets.fromLTRB(
              18, 10, 12, 10 + MediaQuery.paddingOf(context).bottom),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _added.isEmpty
                      ? tr('Chaque « + » ajoute le titre tout de suite.')
                      : trPlural(_added.length, '{0} titre ajouté',
                          '{0} titres ajoutés'),
                  style: const TextStyle(
                    fontSize: AppType.footnote,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
              OnyxCapsuleButton(
                label: tr('Terminé'),
                primary: true,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
        ),
      ],
    );

    // Le panneau garde une hauteur lisible quel que soit le nombre de
    // résultats ; la feuille du téléphone monte avec le clavier.
    final screen = MediaQuery.sizeOf(context).height;
    final insets = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(
          bottom: AdaptivePanelScope.isPanel(context) ? 0 : insets),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: math.max(
              280,
              AdaptivePanelScope.isPanel(context)
                  ? math.min(600, screen * 0.8)
                  : screen * 0.85 - insets),
        ),
        child: Material(type: MaterialType.transparency, child: content),
      ),
    );
  }

  /// Les lignes d'un groupe, sous son titre ; rien quand le filtre n'en
  /// garde aucune.
  List<Widget> _group(
      String label, List<_Result> results, List<WatchListItem> items) {
    final seasons = _lists.supportsSeasons;
    final kept = [
      for (final result in results)
        if (_keeps(result.title.mediaType)) result,
    ];
    if (kept.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 4),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: AppType.footnote,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
      ),
      for (final result in kept) ...[
        _ResultRow(
          result: result,
          pending: _pending.contains(result.key),
          state: _stateOf(result.key, result.isItem, items),
          onAdd: () => _add(result.key, result.title),
          onTakeBack: () => _takeBack(result.key),
          // Une série se range aussi saison par saison, quand le serveur
          // sait le faire.
          seasonsUnfolded: _unfolded.contains(result.key),
          onSeasons: seasons && result.title.mediaType == WatchListMediaType.show
              ? () => setState(() {
                    if (!_unfolded.remove(result.key)) {
                      _unfolded.add(result.key);
                    }
                  })
              : null,
        ),
        if (seasons && _unfolded.contains(result.key))
          ListAddSeasons(
            key: ValueKey('seasons:${result.key}'),
            mediaId: result.title.mediaId,
            tmdbId: result.tmdbId,
            stateOf: (n) => _stateOf(result.seasonKey(n),
                (item) => result.isItem(item, season: n), items),
            pendingOf: (n) => _pending.contains(result.seasonKey(n)),
            onAdd: (n) => _add(result.seasonKey(n), result.title.season(n)),
            onTakeBack: (n) => _takeBack(result.seasonKey(n)),
          ),
      ],
    ];
  }
}

class _ResultRow extends StatelessWidget {
  const _ResultRow({
    required this.result,
    required this.state,
    required this.pending,
    required this.onAdd,
    required this.onTakeBack,
    this.onSeasons,
    this.seasonsUnfolded = false,
  });

  final _Result result;
  final ListAddState state;
  final bool pending;
  final VoidCallback onAdd;
  final VoidCallback onTakeBack;

  /// Déplie ou replie les saisons de la série ; null pour un film, ou un
  /// serveur qui ne range pas une saison seule.
  final VoidCallback? onSeasons;
  final bool seasonsUnfolded;

  static const double _posterWidth = 34;

  @override
  Widget build(BuildContext context) {
    final kind = result.title.mediaType == WatchListMediaType.show
        ? tr('Série')
        : tr('Film');
    final year = result.year;
    const blank = ColoredBox(color: AppColors.surfaceHover);
    final onTap = pending
        ? null
        : switch (state) {
            ListAddState.addable => onAdd,
            ListAddState.added => onTakeBack,
            ListAddState.alreadyThere => null,
          };
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 6, 12, 6),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                width: _posterWidth,
                height: _posterWidth * 1.5,
                child: result.posterUrl == null
                    ? blank
                    : AppNetworkImage(
                        url: result.posterUrl,
                        fit: BoxFit.cover,
                        decodeWidth: _posterWidth,
                        placeholder: blank,
                        errorWidget: blank,
                      ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    result.title.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppType.body,
                      fontWeight: FontWeight.w500,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    switch (state) {
                      ListAddState.alreadyThere => tr('Déjà dans la liste'),
                      _ => year == null ? kind : '$year · $kind',
                    },
                    style: const TextStyle(
                      fontSize: AppType.footnote,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (onSeasons != null)
              IconButton(
                onPressed: onSeasons,
                tooltip: seasonsUnfolded
                    ? tr('Masquer les saisons')
                    : tr('Choisir des saisons'),
                iconSize: 18,
                icon: Icon(
                  seasonsUnfolded ? AppIcons.collapse : AppIcons.expand,
                  color: AppColors.textSecondary,
                ),
              ),
            IconButton(
              onPressed: onTap,
              tooltip: switch (state) {
                ListAddState.addable => tr('Ajouter à la liste'),
                ListAddState.added => tr('Retirer de la liste'),
                ListAddState.alreadyThere => tr('Déjà dans la liste'),
              },
              iconSize: 18,
              icon: pending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      state == ListAddState.addable
                          ? AppIcons.add
                          : AppIcons.check,
                      color: switch (state) {
                        ListAddState.addable => AppColors.textPrimary,
                        ListAddState.added => AppColors.success,
                        ListAddState.alreadyThere => AppColors.textMuted,
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// « Ranger dans : … » : la catégorie où vont les prochains titres ajoutés.
class _SectionChoice extends StatelessWidget {
  const _SectionChoice({
    required this.sections,
    required this.selected,
    required this.onChanged,
  });

  final List<WatchListSection> sections;
  final int selected;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final none = tr('Sans catégorie');
    var name = none;
    for (final section in sections) {
      if (section.id == selected) name = section.name;
    }
    return OnyxMenuButton<int>(
      tooltip: tr('Choisir la catégorie'),
      items: [
        OnyxMenuItem<int>(value: 0, label: none, checked: selected == 0),
        for (final section in sections)
          OnyxMenuItem<int>(
            value: section.id,
            label: section.name,
            checked: section.id == selected,
          ),
      ],
      onSelected: onChanged,
      child: IgnorePointer(
        child: OnyxCapsuleButton(
          label: tr('Ranger dans : {0}', [name]),
          icon: AppIcons.expand,
          onPressed: () {},
        ),
      ),
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing({required this.searching});

  final bool searching;

  @override
  Widget build(BuildContext context) {
    final compact = AppLayout.isCompact(context);
    return Padding(
      padding:
          EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 28 : 40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(AppIcons.search, size: 28, color: AppColors.textMuted),
          const SizedBox(height: 12),
          Text(
            searching
                ? tr('Aucun titre ne correspond à cette recherche.')
                : tr('Cherche un film ou une série pour l’ajouter.'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: AppType.subhead,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}
