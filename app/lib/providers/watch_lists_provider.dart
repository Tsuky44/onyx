import 'dart:async';

import 'package:flutter/foundation.dart';

import '../l10n/tr.dart';
import '../models/list_assistant.dart';
import '../models/watch_list.dart';
import '../services/api_client.dart';

/// Les listes du compte et celles que les autres partagent (ADR-0070), avec
/// les comptes invités à les remplir ou à les voir (ADR-0127, ADR-0129).
///
/// Le serveur tient tout : ce qui est ici n'est que le dernier état reçu,
/// relu après chaque écriture. Une liste ouverte garde son contenu en cache
/// pour se repeindre tout de suite au retour, puis se revalide.
class WatchListsProvider extends ChangeNotifier {
  WatchListsProvider(this.apiClient);

  final ApiClient apiClient;

  /// Null tant que le serveur n'a pas dit s'il sait tenir des listes.
  bool? _supported;
  bool _supportsMembers = false;
  bool _supportsMemberRoles = false;
  bool _supportsSections = false;
  bool _supportsSeasons = false;
  ListAssistantAccess _assistant = ListAssistantAccess.none;
  bool _disposed = false;
  WatchListsOverview? _overview;
  bool _isLoading = false;
  String? _errorMessage;
  int _overviewRequest = 0;

  final Map<int, WatchListDetail> _details = {};
  final Map<int, int> _detailRequests = {};
  final Set<int> _loadingDetails = {};
  final Map<int, String> _detailErrors = {};

  /// Le serveur annonce `watch_lists` : l'onglet et le bouton « Ajouter à
  /// une liste » ne se montrent qu'à cette condition.
  bool get isSupported => _supported == true;

  /// Le serveur annonce `watch_list_members` : le bouton « Inviter » ne se
  /// montre qu'à cette condition.
  bool get supportsMembers => _supportsMembers;

  /// Le serveur annonce `watch_list_member_roles` : la feuille de partage
  /// propose d'inviter à voir seulement (ADR-0129).
  bool get supportsMemberRoles => _supportsMemberRoles;

  /// Le serveur annonce `watch_list_sections` : « Organiser » et « Ranger
  /// dans… » ne se montrent qu'à cette condition.
  bool get supportsSections => _supportsSections;

  /// Le serveur annonce `watch_list_seasons` : « Ajouter » ne propose les
  /// saisons d'une série qu'à cette condition.
  bool get supportsSeasons => _supportsSeasons;

  /// Ce que le compte peut attendre de l'assistant de liste : le bouton
  /// « Assistant » ne se montre que s'il lui est ouvert (ADR
  /// 2026-12-07-fytroz-un-assistant-compose-une-liste).
  ListAssistantAccess get assistant => _assistant;
  bool get hasLoaded => _overview != null;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  WatchListsOverview get overview => _overview ?? WatchListsOverview.empty;

  WatchListDetail? detail(int listId) => _details[listId];
  bool isLoadingDetail(int listId) => _loadingDetails.contains(listId);
  String? detailError(int listId) => _detailErrors[listId];

  /// La liste telle que le dernier résumé la connaît, parmi les siennes et
  /// celles des autres.
  WatchList? summary(int listId) {
    for (final list in [...overview.mine, ...overview.shared]) {
      if (list.id == listId) return list;
    }
    return _details[listId]?.list;
  }

  /// Pour les tests d'écran : un serveur qui tient des listes, sans aller le
  /// lui demander.
  @visibleForTesting
  void debugMarkSupported() {
    _supported = true;
    notifyListeners();
  }

  /// Pour les tests d'écran : un serveur qui range ses listes par catégories.
  @visibleForTesting
  void debugMarkSections() {
    _supportsSections = true;
    notifyListeners();
  }

  /// Pour les tests d'écran : un serveur qui range une saison seule.
  @visibleForTesting
  void debugMarkSeasons() {
    _supportsSeasons = true;
    notifyListeners();
  }

  /// Pour les tests d'écran : un serveur dont l'assistant est ouvert au
  /// compte.
  @visibleForTesting
  void debugMarkAssistant({int remaining = 20}) {
    _assistant = ListAssistantAccess(
        available: true, dailyLimit: 20, remaining: remaining);
    notifyListeners();
  }

  /// Vide les listes du serveur précédent, chargements en cours compris, puis
  /// relit celles du nouveau. Voir [HomeProvider.reset].
  void reset() {
    _overviewRequest++;
    for (final id in _detailRequests.keys.toList()) {
      _detailRequests[id] = _detailRequests[id]! + 1;
    }
    _supported = null;
    _supportsMembers = false;
    _supportsMemberRoles = false;
    _supportsSections = false;
    _supportsSeasons = false;
    _assistant = ListAssistantAccess.none;
    _overview = null;
    _isLoading = false;
    _errorMessage = null;
    _details.clear();
    _loadingDetails.clear();
    _detailErrors.clear();
    notifyListeners();
    unawaited(load());
  }

  @override
  void dispose() {
    _disposed = true;
    _overviewRequest++;
    for (final id in _detailRequests.keys.toList()) {
      _detailRequests[id] = _detailRequests[id]! + 1;
    }
    super.dispose();
  }

  /// Relit les listes. [silent] les relit sans montrer de chargement : ce qui
  /// est à l'écran reste jusqu'à la réponse.
  Future<void> load({bool silent = false}) async {
    final request = ++_overviewRequest;
    if (!silent) {
      _isLoading = true;
      _errorMessage = null;
      notifyListeners();
    }
    try {
      final supported = await apiClient.supportsWatchLists();
      if (request != _overviewRequest) return;
      _supported = supported;
      _supportsMembers =
          supported && await apiClient.supportsWatchListMembers();
      if (request != _overviewRequest) return;
      _supportsMemberRoles =
          _supportsMembers && await apiClient.supportsWatchListMemberRoles();
      if (request != _overviewRequest) return;
      _supportsSections =
          supported && await apiClient.supportsWatchListSections();
      if (request != _overviewRequest) return;
      _supportsSeasons =
          supported && await apiClient.supportsWatchListSeasons();
      if (request != _overviewRequest) return;
      // L'assistant ne retient pas les listes : il se demande à côté. Ce
      // qu'il accorde ne change qu'à ses propres demandes, qui le redisent :
      // une relecture silencieuse ne le redemande pas.
      if (supported && (!silent || !_assistant.available)) {
        unawaited(refreshAssistant());
      }
      _overview = supported
          ? await apiClient.getWatchLists()
          : WatchListsOverview.empty;
      if (request != _overviewRequest) return;
      _errorMessage = null;
    } catch (e) {
      if (request != _overviewRequest) return;
      debugPrint('WatchListsProvider: lists unavailable: $e');
      // Les listes déjà reçues restent affichées : une requête perdue ne doit
      // pas vider la page.
      if (_overview == null || !silent) {
        _errorMessage = tr(
            'Impossible de charger les listes. Vérifiez la connexion au serveur.');
      }
    } finally {
      if (request == _overviewRequest) {
        _isLoading = false;
        notifyListeners();
      }
    }
  }

  /// Charge le contenu d'une liste. Le cache se peint d'abord ; [silent] le
  /// revalide sans l'effacer.
  Future<void> loadDetail(int listId, {bool silent = false}) async {
    final request = (_detailRequests[listId] ?? 0) + 1;
    _detailRequests[listId] = request;
    if (!silent || !_details.containsKey(listId)) {
      _loadingDetails.add(listId);
      _detailErrors.remove(listId);
      notifyListeners();
    }
    try {
      final detail = await apiClient.getWatchList(listId);
      if (_detailRequests[listId] != request) return;
      _details[listId] = detail;
      _detailErrors.remove(listId);
    } catch (e) {
      if (_detailRequests[listId] != request) return;
      debugPrint('WatchListsProvider: list $listId unavailable: $e');
      _detailErrors[listId] = tr('Impossible de charger cette liste.');
    } finally {
      if (_detailRequests[listId] == request) {
        _loadingDetails.remove(listId);
        notifyListeners();
      }
    }
  }

  /// Les listes où le compte peut ranger un titre, les siennes puis celles où
  /// il est invité, chacune disant si elle a déjà [title] : ce que coche la
  /// feuille « Ajouter à une liste ».
  Future<List<WatchList>> membership(ListableTitle title) async {
    final overview = await apiClient.getWatchLists(containing: title);
    return [...overview.mine, ...overview.shared.where((l) => l.isGuestEditor)];
  }

  Future<WatchList> createList({
    required String name,
    String description = '',
    bool isShared = false,
  }) async {
    final list = await apiClient.createWatchList(
        name: name, description: description, isShared: isShared);
    unawaited(load(silent: true));
    return list;
  }

  Future<WatchList> updateList(
    WatchList list, {
    required String name,
    required String description,
    required bool isShared,
  }) async {
    final updated = await apiClient.updateWatchList(list.id,
        name: name, description: description, isShared: isShared);
    final detail = _details[list.id];
    if (detail != null) _details[list.id] = detail.copyWith(list: updated);
    notifyListeners();
    unawaited(load(silent: true));
    return updated;
  }

  Future<void> deleteList(int listId) async {
    await apiClient.deleteWatchList(listId);
    _details.remove(listId);
    unawaited(load(silent: true));
  }

  /// Range [title] dans une liste. La liste ouverte se relira à son retour à
  /// l'écran.
  Future<WatchListItem> addTitle(int listId, ListableTitle title) async {
    final item = await apiClient.addToWatchList(listId, title);
    if (_details.containsKey(listId)) {
      unawaited(loadDetail(listId, silent: true));
    }
    unawaited(load(silent: true));
    return item;
  }

  /// Retire un titre. Il disparaît de l'écran tout de suite ; s'il n'a pas pu
  /// être retiré, la liste relue le remet.
  Future<void> removeItem(int listId, int itemId) async {
    final detail = _details[listId];
    if (detail != null) {
      _details[listId] = detail.copyWith(
          items: detail.items.where((i) => i.id != itemId).toList());
      notifyListeners();
    }
    try {
      await apiClient.removeFromWatchList(listId, itemId);
    } finally {
      if (_details.containsKey(listId)) {
        unawaited(loadDetail(listId, silent: true));
      }
      unawaited(load(silent: true));
    }
  }

  /// Retire plusieurs titres d'un coup. Ils disparaissent de l'écran tout de
  /// suite ; le serveur est appelé un titre après l'autre, et ce que la liste
  /// relue remet en place est ce qui n'a pas pu l'être. Rend les éléments
  /// retirés (de quoi les remettre, [copyItems]) et combien ont échoué.
  Future<WatchListBatch> removeItems(
      int listId, List<WatchListItem> items) async {
    final ids = {for (final i in items) i.id};
    final detail = _details[listId];
    if (detail != null) {
      _details[listId] = detail.copyWith(
          items: detail.items.where((i) => !ids.contains(i.id)).toList());
      notifyListeners();
    }
    final done = <WatchListItem>[];
    var failed = 0;
    for (final item in items) {
      try {
        await apiClient.removeFromWatchList(listId, item.id);
        done.add(item);
      } catch (e) {
        failed++;
        debugPrint('WatchListsProvider: remove ${item.id} failed: $e');
      }
    }
    _refresh(listId);
    return WatchListBatch(done: done, failed: failed);
  }

  /// Range ces titres dans une autre liste. Un titre déjà dedans n'y est pas
  /// doublé (ADR-0070) : le serveur renvoie l'élément existant.
  Future<WatchListBatch> copyItems(
      int toListId, List<WatchListItem> items) async {
    final done = <WatchListItem>[];
    var failed = 0;
    for (final item in items) {
      try {
        await apiClient.addToWatchList(toListId, ListableTitle.fromItem(item));
        done.add(item);
      } catch (e) {
        failed++;
        debugPrint('WatchListsProvider: copy ${item.id} failed: $e');
      }
    }
    _refresh(toListId);
    return WatchListBatch(done: done, failed: failed);
  }

  /// Déplace ces titres : copiés dans [toListId], puis retirés de [fromListId]
  /// seulement s'ils y sont bien arrivés, pour qu'aucun ne se perde entre les
  /// deux.
  Future<WatchListBatch> moveItems(
      int fromListId, int toListId, List<WatchListItem> items) async {
    final copied = await copyItems(toListId, items);
    if (copied.done.isEmpty) return copied;
    final removed = await removeItems(fromListId, copied.done);
    return WatchListBatch(
        done: removed.done, failed: copied.failed + removed.failed);
  }

  /// Redemande au serveur s'il a un assistant, s'il est ouvert au compte et
  /// ce qu'il lui reste pour aujourd'hui. Sans réponse, ce qu'on savait reste.
  Future<void> refreshAssistant() async {
    final server = apiClient.baseUrl;
    try {
      final access = await apiClient.supportsListAssistant()
          ? await apiClient.getListAssistantAccess()
          : ListAssistantAccess.none;
      // Une réponse arrivée après un changement de serveur n'est pas la
      // sienne.
      if (_disposed || server != apiClient.baseUrl) return;
      if (access.available == _assistant.available &&
          access.remaining == _assistant.remaining &&
          access.dailyLimit == _assistant.dailyLimit) {
        return;
      }
      _assistant = access;
      notifyListeners();
    } catch (e) {
      debugPrint('WatchListsProvider: list assistant unavailable: $e');
    }
  }

  /// Note ce qu'il reste au compte après une demande à l'assistant, que sa
  /// réponse vient de dire.
  void noteAssistantRemaining(int remaining) {
    if (!_assistant.available || _assistant.remaining == remaining) return;
    _assistant = ListAssistantAccess(
      available: true,
      dailyLimit: _assistant.dailyLimit,
      remaining: remaining,
    );
    notifyListeners();
  }

  /// Ajoute d'un coup les titres de [sections] (nom de la catégorie, vide
  /// pour aucune, puis ses titres) et attend la liste relue : ce que
  /// l'appelant montre ensuite est ce que le serveur a gardé.
  Future<WatchListAddition> addBatch(
      int listId, Map<String, List<ListableTitle>> sections,
      {bool replaceSeries = false}) async {
    final added = await apiClient.addWatchListBatch(listId, sections,
        replaceSeries: replaceSeries);
    await _reread(listId);
    return added;
  }

  /// Défait un ajout groupé : ses titres, et ses catégories restées vides.
  Future<void> undoBatch(int listId, WatchListAddition added) async {
    try {
      await apiClient.undoWatchListBatch(listId, added);
    } finally {
      await _reread(listId);
    }
  }

  Future<void> _reread(int listId) async {
    unawaited(load(silent: true));
    if (_details.containsKey(listId)) await loadDetail(listId, silent: true);
  }

  /// Relit la liste ouverte et les résumés après une écriture.
  void _refresh(int listId) {
    if (_details.containsKey(listId)) {
      unawaited(loadDetail(listId, silent: true));
    }
    unawaited(load(silent: true));
  }

  /// Une écriture sur le rangement de la liste : [paint] montre le résultat
  /// tout de suite, le serveur suit, et la liste relue dit ce qu'il en est
  /// vraiment, y compris quand il a refusé.
  Future<T> _arranging<T>(
    int listId,
    Future<T> Function() write, {
    WatchListDetail Function(WatchListDetail detail)? paint,
  }) async {
    final detail = _details[listId];
    if (detail != null && paint != null) {
      _details[listId] = paint(detail);
      notifyListeners();
    }
    try {
      return await write();
    } finally {
      _refresh(listId);
    }
  }

  /// Ajoute une catégorie à la fin de la liste.
  Future<WatchListSection> createSection(int listId, String name) async {
    final section = await _arranging(
        listId, () => apiClient.createWatchListSection(listId, name));
    final detail = _details[listId];
    if (detail != null && detail.sections.every((s) => s.id != section.id)) {
      _details[listId] =
          detail.copyWith(sections: [...detail.sections, section]);
      notifyListeners();
    }
    return section;
  }

  Future<void> renameSection(int listId, int sectionId, String name) =>
      _arranging(
        listId,
        () => apiClient.renameWatchListSection(listId, sectionId, name),
        paint: (d) => d.copyWith(sections: [
          for (final s in d.sections)
            s.id == sectionId
                ? WatchListSection(id: s.id, name: name, position: s.position)
                : s,
        ]),
      );

  /// Supprime une catégorie : ses titres repassent hors catégorie, à la suite
  /// de ceux qui y sont, comme le serveur les range.
  Future<void> deleteSection(int listId, int sectionId) => _arranging(
        listId,
        () => apiClient.deleteWatchListSection(listId, sectionId),
        paint: (d) {
          final freed = [
            for (final i in d.items)
              if (i.sectionId == sectionId) i
          ]..sort(_byPosition);
          return _place(d, 0, [for (final i in freed) i.id]).copyWith(
            sections: [
              for (final s in d.sections)
                if (s.id != sectionId) s
            ],
          );
        },
      );

  /// Range les catégories dans cet ordre.
  Future<void> orderSections(int listId, List<int> sectionIds) => _arranging(
        listId,
        () => apiClient.orderWatchListSections(listId, sectionIds),
        paint: (d) {
          final byId = {for (final s in d.sections) s.id: s};
          final order = [
            for (final id in sectionIds)
              if (byId.containsKey(id)) id,
            for (final s in d.sections)
              if (!sectionIds.contains(s.id)) s.id,
          ];
          return d.copyWith(sections: [
            for (final (i, id) in order.indexed)
              WatchListSection(id: id, name: byId[id]!.name, position: i + 1),
          ]);
        },
      );

  /// Range ces titres dans la catégorie [sectionId] (0 : hors catégorie),
  /// dans cet ordre, à la suite de ceux qu'elle garde : nommer toute la
  /// catégorie la réordonne.
  Future<void> arrangeItems(int listId, int sectionId, List<int> itemIds) =>
      _arranging(
        listId,
        () => apiClient.arrangeWatchListItems(listId, sectionId, itemIds),
        paint: (d) => _place(d, sectionId, itemIds),
      );

  static int _byPosition(WatchListItem a, WatchListItem b) {
    final byPosition = a.position.compareTo(b.position);
    return byPosition != 0 ? byPosition : a.id.compareTo(b.id);
  }

  /// La règle du serveur (`placeItems`), rejouée sur ce qui est à l'écran :
  /// [moved] passe dans la catégorie, derrière ce qu'elle garde, et toute la
  /// catégorie se renumérote.
  static WatchListDetail _place(
      WatchListDetail detail, int sectionId, List<int> moved) {
    final kept = [
      for (final i in detail.items)
        if (i.sectionId == sectionId && !moved.contains(i.id)) i
    ]..sort(_byPosition);
    final order = [for (final i in kept) i.id, ...moved];
    final place = {for (final (i, id) in order.indexed) id: i + 1};
    return detail.copyWith(items: [
      for (final i in detail.items)
        place.containsKey(i.id)
            ? i.placed(sectionId: sectionId, position: place[i.id]!)
            : i,
    ]);
  }

  /// Les autres comptes du serveur, pour choisir qui inviter.
  Future<List<WatchListMember>> people() => apiClient.getWatchListPeople();

  /// Invite un compte à la liste, ou change son rôle ; la liste ouverte
  /// montre aussitôt les invités que le serveur renvoie. Le rôle ne part
  /// qu'à un serveur qui le comprend : un plus ancien fait remplir la liste.
  Future<void> addMember(int listId, int userId,
      {WatchListRole role = WatchListRole.editor}) async {
    final members = await apiClient.addWatchListMember(listId, userId,
        role: _supportsMemberRoles ? role : null);
    _setMembers(listId, members);
    unawaited(load(silent: true));
  }

  /// Retire un invité de la liste du compte.
  Future<void> removeMember(int listId, int userId) async {
    await apiClient.removeWatchListMember(listId, userId);
    final detail = _details[listId];
    if (detail != null) {
      _setMembers(listId, detail.members.where((m) => m.id != userId).toList());
    }
    unawaited(load(silent: true));
  }

  /// Quitte une liste où le compte est invité : elle disparaît de ses
  /// listes, et n'est plus lisible si elle est privée.
  Future<void> leaveList(int listId, int myUserId) async {
    await apiClient.removeWatchListMember(listId, myUserId);
    _details.remove(listId);
    unawaited(load(silent: true));
  }

  void _setMembers(int listId, List<WatchListMember> members) {
    final detail = _details[listId];
    if (detail != null) {
      _details[listId] = detail.copyWith(members: members);
      notifyListeners();
    }
  }
}

/// Ce qu'une écriture en lot a fait : les éléments passés, et combien ont
/// échoué.
class WatchListBatch {
  const WatchListBatch({required this.done, required this.failed});

  final List<WatchListItem> done;
  final int failed;

  bool get isComplete => failed == 0;
}
