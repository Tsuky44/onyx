import '../../l10n/tr.dart';
import '../../models/watch_list.dart';

/// L'onglet du détail d'une liste : ce qu'on y montre des titres.
///
/// « Vu » vient du serveur (`WatchListItem.watched`, ADR-0159) ; l'app ne le
/// recalcule pas, elle range seulement.
enum WatchListFilter {
  all,

  /// Sur le serveur et pas encore vus : ce qu'on peut lancer.
  toWatch,
  watched,

  /// Ce que le serveur n'a pas : ce qu'on peut demander.
  toRequest;

  String get label => switch (this) {
        all => tr('Tous'),
        toWatch => tr('À voir'),
        watched => tr('Vus'),
        toRequest => tr('À demander'),
      };

  bool accepts(WatchListItem item) => switch (this) {
        all => true,
        toWatch => item.isOnServer && !item.watched,
        watched => item.watched,
        toRequest => !item.isOnServer,
      };
}

/// Le critère qui range les titres d'une liste.
enum WatchListSort {
  /// L'ordre choisi à la main, celui de l'ajout tant que personne n'y a
  /// touché : il n'a pas de sens à inverser.
  manual,
  added,
  title,
  year;

  String get label => switch (this) {
        manual => tr('Ordre de la liste'),
        added => tr('Date d’ajout'),
        title => tr('Titre'),
        year => tr('Année'),
      };

  /// Le critère se lit dans les deux sens.
  bool get hasDirection => this != manual;

  /// Le sens d'où part un critère qu'on vient de choisir : les derniers
  /// ajouts et les sorties récentes d'abord, les titres de A à Z.
  bool get startsAscending => this == manual || this == title;

  /// Ce que dit chaque sens, dans les mots du critère.
  String directionLabel({required bool ascending}) => switch (this) {
        title => ascending ? tr('A → Z') : tr('Z → A'),
        _ =>
          ascending ? tr('Plus anciens d’abord') : tr('Plus récents d’abord'),
      };
}

/// L'ordre des titres d'une liste : un critère et son sens.
class WatchListOrder {
  const WatchListOrder(this.sort, {required this.ascending});

  /// L'ordre d'une liste qu'on n'a jamais triée : les derniers ajouts en
  /// tête, comme le serveur les renvoie.
  static const initial = WatchListOrder(WatchListSort.added, ascending: false);

  /// L'ordre choisi à la main.
  static const manual = WatchListOrder(WatchListSort.manual, ascending: true);

  final WatchListSort sort;
  final bool ascending;

  /// Un autre critère part dans son sens de départ ; le même ne change rien.
  WatchListOrder withSort(WatchListSort next) => next == sort
      ? this
      : WatchListOrder(next, ascending: next.startsAscending);

  WatchListOrder withDirection({required bool ascending}) => sort.hasDirection
      ? WatchListOrder(sort, ascending: ascending)
      : this;

  /// Ce que le bouton de tri affiche : « Titre · Z → A ».
  String get label => sort.hasDirection
      ? '${sort.label} · ${sort.directionLabel(ascending: ascending)}'
      : sort.label;

  /// La forme rangée dans les préférences de l'appareil.
  String encode() => '${sort.name}:${ascending ? 'asc' : 'desc'}';

  static WatchListOrder? tryParse(String? raw) {
    final parts = raw?.split(':');
    if (parts == null || parts.length != 2) return null;
    for (final sort in WatchListSort.values) {
      if (sort.name == parts[0]) {
        return WatchListOrder(sort,
            ascending: !sort.hasDirection || parts[1] == 'asc');
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is WatchListOrder &&
      other.sort == sort &&
      other.ascending == ascending;

  @override
  int get hashCode => Object.hash(sort, ascending);
}

/// Ce que le détail d'une liste montre : les titres de [items] retenus par
/// [filter], dans l'ordre d'[order].
List<WatchListItem> arrangeListItems(
  List<WatchListItem> items, {
  WatchListFilter filter = WatchListFilter.all,
  WatchListOrder order = WatchListOrder.initial,
}) {
  final kept = [
    for (final item in items)
      if (filter.accepts(item)) item
  ];
  int directed(int ascending) => order.ascending ? ascending : -ascending;
  // Le tri de Dart n'est pas stable : chaque critère se départage par l'ordre
  // de la liste, pour que deux titres égaux ne s'échangent pas d'une image à
  // l'autre.
  int then(int result, WatchListItem a, WatchListItem b) =>
      result != 0 ? result : _byPosition(a, b);
  switch (order.sort) {
    case WatchListSort.manual:
      kept.sort(_byPosition);
    case WatchListSort.added:
      kept.sort((a, b) => then(directed(_byAdded(a, b)), a, b));
    case WatchListSort.title:
      kept.sort((a, b) =>
          then(directed(_titleKey(a).compareTo(_titleKey(b))), a, b));
    case WatchListSort.year:
      kept.sort((a, b) {
        final ya = _yearOf(a), yb = _yearOf(b);
        // Sans date, en fin de liste dans les deux sens : on ne trie pas ce
        // qu'on ne sait pas.
        if (ya == null || yb == null) {
          return then(ya == yb ? 0 : (ya == null ? 1 : -1), a, b);
        }
        return then(directed(ya.compareTo(yb)), a, b);
      });
  }
  return kept;
}

/// Une catégorie telle que le détail la montre : son nom, les titres retenus
/// par l'onglet et ce qu'elle contient en tout.
class WatchListGroup {
  const WatchListGroup({
    required this.section,
    required this.items,
    required this.total,
    required this.watched,
  });

  /// Null pour les titres hors catégorie.
  final WatchListSection? section;

  /// Les titres que l'onglet retient, dans l'ordre du tri.
  final List<WatchListItem> items;

  /// Tout ce que la catégorie contient, et ce que le compte en a vu : l'en-tête
  /// le dit quel que soit l'onglet.
  final int total;
  final int watched;

  int get sectionId => section?.id ?? 0;
}

/// Range [shown] (déjà filtrés et triés) sous les catégories de la liste, dans
/// leur ordre, puis hors catégorie. [all] sont tous les titres de la liste,
/// pour les compteurs. Une liste sans catégorie rend un seul groupe.
///
/// Une catégorie dont l'onglet ne retient rien ne se montre pas, sauf avec
/// [keepEmpty] : celui qui range la liste doit voir la catégorie qu'il vient
/// de créer.
List<WatchListGroup> groupListItems(
  List<WatchListSection> sections,
  List<WatchListItem> shown, {
  required List<WatchListItem> all,
  bool keepEmpty = false,
}) {
  final known = {for (final s in sections) s.id};
  // Un titre rangé dans une catégorie que la liste n'a plus (supprimée par un
  // autre appareil entre deux lectures) se lit hors catégorie.
  int home(WatchListItem item) =>
      known.contains(item.sectionId) ? item.sectionId : 0;
  WatchListGroup group(WatchListSection? section) {
    final id = section?.id ?? 0;
    final members = all.where((i) => home(i) == id);
    return WatchListGroup(
      section: section,
      items: [
        for (final item in shown)
          if (home(item) == id) item
      ],
      total: members.length,
      watched: members.where((i) => i.watched).length,
    );
  }

  final loose = group(null);
  if (sections.isEmpty) return [loose];
  return [
    for (final section in sections)
      if (group(section) case final g when keepEmpty || g.items.isNotEmpty) g,
    if (loose.items.isNotEmpty) loose,
  ];
}

/// Les titres de la catégorie [sectionId] (0 : hors catégorie), dans l'ordre
/// de la liste, une fois [movedId] lâché sur [targetId] : il prend sa place.
/// Venu de plus haut dans la même catégorie, il se pose donc derrière lui,
/// sinon devant ; sans [targetId], à la fin.
List<int> dropOrder(
  List<WatchListItem> items, {
  required int movedId,
  required int sectionId,
  int? targetId,
}) {
  final current = [
    for (final item in arrangeListItems(items, order: WatchListOrder.manual))
      if (item.sectionId == sectionId) item.id
  ];
  final from = current.indexOf(movedId);
  // Lâché sur lui-même, il ne bouge pas.
  if (targetId == movedId && from >= 0) return current;
  final onto = targetId == null ? -1 : current.indexOf(targetId);
  final order = [
    for (final id in current)
      if (id != movedId) id
  ];
  if (onto < 0) return order..add(movedId);
  final at = order.indexOf(targetId!);
  return order..insert(dropLandsAfter(from, onto) ? at + 1 : at, movedId);
}

/// Dit si un titre glissé depuis la place [from] se pose derrière celui de la
/// place [onto] de la même catégorie ([from] négatif : il vient d'ailleurs et
/// se pose devant). La grille en tire le côté du filet d'insertion.
bool dropLandsAfter(int from, int onto) => from >= 0 && from < onto;

/// Combien de titres chaque onglet montre, pour les afficher à côté de son nom.
Map<WatchListFilter, int> countListItems(List<WatchListItem> items) => {
      for (final filter in WatchListFilter.values)
        filter: items.where(filter.accepts).length,
    };

int _byPosition(WatchListItem a, WatchListItem b) {
  final byPosition = a.position.compareTo(b.position);
  return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
}

int _byAdded(WatchListItem a, WatchListItem b) {
  final ta = a.addedAt, tb = b.addedAt;
  if (ta == null || tb == null) return a.id.compareTo(b.id);
  final byDate = ta.compareTo(tb);
  return byDate != 0 ? byDate : a.id.compareTo(b.id);
}

String _titleKey(WatchListItem item) => item.title.toLowerCase();

int? _yearOf(WatchListItem item) => int.tryParse(item.year ?? '');
