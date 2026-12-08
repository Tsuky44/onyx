part of '../api_client.dart';

/// Les listes du compte : « À regarder plus tard » et les siennes, partagées
/// ou non (ADR-0070), et les comptes invités à les remplir ou à les voir
/// (ADR-0127, ADR-0129).
mixin _WatchListEndpoints {
  Dio get _dio;
  String get baseUrl;

  /// Les serveurs qui ont annoncé `watch_lists` sur `/api/ping`. Un « non »
  /// n'est pas retenu : le serveur peut être mis à jour pendant que l'app est
  /// ouverte.
  final Set<String> _serversWithWatchLists = {};

  /// Le serveur actif sait-il tenir des listes ?
  Future<bool> supportsWatchLists() async {
    final server = baseUrl;
    if (_serversWithWatchLists.contains(server)) return true;
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    if (info == null || !info.supports(ServerCapabilities.watchLists)) {
      return false;
    }
    _serversWithWatchLists.add(server);
    return true;
  }

  /// Le serveur actif laisse-t-il inviter des comptes à remplir une liste ?
  /// Même règle que [supportsWatchLists] : un « non » n'est pas retenu.
  Future<bool> supportsWatchListMembers() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.watchListMembers);
  }

  /// Le serveur actif sait-il inviter à voir seulement (ADR-0129) ? Un
  /// serveur plus ancien ignorerait le rôle et donnerait le droit d'écrire :
  /// l'app ne propose « Voir » qu'à cette condition.
  Future<bool> supportsWatchListMemberRoles() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null &&
        info.supports(ServerCapabilities.watchListMemberRoles);
  }

  /// Le serveur actif range-t-il une liste par catégories ? Un « non » n'est
  /// pas retenu, comme pour [supportsWatchLists].
  Future<bool> supportsWatchListSections() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.watchListSections);
  }

  /// Le serveur actif range-t-il une saison seule dans une liste ? Un « non »
  /// n'est pas retenu, comme pour [supportsWatchLists].
  Future<bool> supportsWatchListSeasons() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.watchListSeasons);
  }

  /// Les saisons d'une série qu'on peut ranger une à une : par sa fiche du
  /// serveur ([mediaId]) ou par son identifiant TMDB.
  Future<List<WatchListSeason>> getWatchListSeasons(
      {int mediaId = 0, int tmdbId = 0}) async {
    final response = await _dio.get('/api/list-seasons', queryParameters: {
      if (mediaId > 0) 'media_id': mediaId else 'tmdb_id': tmdbId,
    });
    return WatchListSeason.listFromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Les listes du compte et celles que les autres partagent. Avec
  /// [containing], chacune des listes du compte dit si elle a déjà ce titre.
  Future<WatchListsOverview> getWatchLists({ListableTitle? containing}) async {
    final response =
        await _dio.get('/api/lists', queryParameters: containing?.probe);
    return WatchListsOverview.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  Future<WatchListDetail> getWatchList(int id) async {
    final response = await _dio.get('/api/lists/$id');
    return WatchListDetail.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  Future<WatchList> createWatchList({
    required String name,
    String description = '',
    bool isShared = false,
  }) async {
    final response = await _dio.post('/api/lists', data: {
      'name': name,
      'description': description,
      'is_shared': isShared,
    });
    return WatchList.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  /// Renomme une liste, change sa description ou son partage. « À regarder
  /// plus tard » ne garde que le partage.
  Future<WatchList> updateWatchList(
    int id, {
    required String name,
    required String description,
    required bool isShared,
  }) async {
    final response = await _dio.put('/api/lists/$id', data: {
      'name': name,
      'description': description,
      'is_shared': isShared,
    });
    return WatchList.fromJson(Map<String, dynamic>.from(response.data as Map));
  }

  Future<void> deleteWatchList(int id) async {
    await _dio.delete('/api/lists/$id');
  }

  /// Range un titre dans une liste. Un titre déjà présent revient tel quel.
  Future<WatchListItem> addToWatchList(int listId, ListableTitle title) async {
    final response =
        await _dio.post('/api/lists/$listId/items', data: title.toJson());
    return WatchListItem.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  Future<void> removeFromWatchList(int listId, int itemId) async {
    await _dio.delete('/api/lists/$listId/items/$itemId');
  }

  /// Ajoute une catégorie à la fin de la liste.
  Future<WatchListSection> createWatchListSection(
      int listId, String name) async {
    final response =
        await _dio.post('/api/lists/$listId/sections', data: {'name': name});
    return WatchListSection.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  Future<void> renameWatchListSection(
      int listId, int sectionId, String name) async {
    await _dio
        .put('/api/lists/$listId/sections/$sectionId', data: {'name': name});
  }

  /// Supprime une catégorie ; ses titres restent dans la liste, hors
  /// catégorie.
  Future<void> deleteWatchListSection(int listId, int sectionId) async {
    await _dio.delete('/api/lists/$listId/sections/$sectionId');
  }

  /// Range les catégories dans cet ordre.
  Future<void> orderWatchListSections(int listId, List<int> sectionIds) async {
    await _dio
        .put('/api/lists/$listId/sections', data: {'section_ids': sectionIds});
  }

  /// Range ces titres dans la catégorie [sectionId] (0 : hors catégorie),
  /// dans cet ordre, à la suite de ceux qu'elle garde.
  Future<void> arrangeWatchListItems(
      int listId, int sectionId, List<int> itemIds) async {
    await _dio.put('/api/lists/$listId/items',
        data: {'section_id': sectionId, 'item_ids': itemIds});
  }

  /// Les autres comptes du serveur : ceux qu'on peut inviter.
  Future<List<WatchListMember>> getWatchListPeople() async {
    final response = await _dio.get('/api/list-people');
    return _readMembers(response.data);
  }

  /// Invite un compte à la liste, à la remplir ou à la voir, ou change son
  /// rôle ; renvoie tous les invités. Sans [role], le corps reste vide, comme
  /// le comprend un serveur d'avant les rôles.
  Future<List<WatchListMember>> addWatchListMember(int listId, int userId,
      {WatchListRole? role}) async {
    final response = await _dio.put('/api/lists/$listId/members/$userId',
        data: role == null ? null : {'role': role.wire});
    return _readMembers(response.data);
  }

  /// Retire un invité, ou quitte la liste quand [userId] est le compte
  /// lui-même.
  Future<void> removeWatchListMember(int listId, int userId) async {
    await _dio.delete('/api/lists/$listId/members/$userId');
  }

  // ==================== AJOUTS GROUPÉS ET ASSISTANT ====================
  // L'assistant d'une liste propose des titres à la demande, et l'app les
  // ajoute par lots une fois validés (ADR
  // 2026-12-07-fytroz-un-assistant-compose-une-liste).

  /// Le serveur actif sait-il ajouter des titres par lots et répondre à
  /// l'assistant ? Un « non » n'est pas retenu : il peut être mis à jour
  /// pendant que l'app est ouverte.
  Future<bool> supportsListAssistant() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null && info.supports(ServerCapabilities.listAssistant);
  }

  /// Ce que le compte peut attendre de l'assistant : ouvert ou non, et ce
  /// qu'il lui reste pour aujourd'hui.
  Future<ListAssistantAccess> getListAssistantAccess() async {
    final response = await _dio.get('/api/list-assistant');
    return ListAssistantAccess.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Pose à l'assistant la conversation en cours ([messages], du plus ancien
  /// au plus récent, le dernier étant du compte). Il répond par une
  /// proposition : rien n'est écrit dans la liste.
  ///
  /// La réponse peut prendre du temps, le service étant gratuit : le délai
  /// est celui du serveur, pas celui des appels ordinaires.
  Future<ListAssistantAnswer> askListAssistant(
      int listId, List<Map<String, String>> messages) async {
    final response = await _dio.post(
      '/api/lists/$listId/assistant',
      data: {'messages': messages},
      options: Options(extra: const {
        ApiClient.receiveTimeoutKey: Duration(seconds: 90),
      }),
    );
    return ListAssistantAnswer.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Le serveur actif recommande-t-il quoi regarder ? Un « non » n'est pas
  /// retenu, comme pour [supportsListAssistant].
  Future<bool> supportsRecommendations() async {
    final ping = await _dio.get('/api/ping');
    final info = ServerCapabilities.tryParse(ping.data);
    return info != null &&
        info.supports(ServerCapabilities.assistantRecommendations);
  }

  /// Demande à l'assistant quoi regarder, à la suite de la conversation
  /// [messages]. [serverOnly] s'en tient à ce que le serveur a ;
  /// [useHistory] joint à la demande les derniers titres que le compte a
  /// terminés (faux, rien de lui ne sort du serveur). Même délai que
  /// [askListAssistant].
  Future<RecommendationAnswer> askRecommendations(
    List<Map<String, String>> messages, {
    bool serverOnly = false,
    bool useHistory = true,
  }) async {
    final response = await _dio.post(
      '/api/assistant/recommendations',
      data: {
        'messages': messages,
        'server_only': serverOnly,
        'use_history': useHistory,
      },
      options: Options(extra: const {
        ApiClient.receiveTimeoutKey: Duration(seconds: 90),
      }),
    );
    return RecommendationAnswer.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Ajoute plusieurs titres d'un coup, rangés par catégorie ([sections] :
  /// nom de la catégorie, vide pour aucune, puis ses titres). La réponse dit
  /// ce qui a été créé, pour pouvoir le défaire.
  ///
  /// [replaceSeries] : une série entière déjà dans la liste en sort quand
  /// l'ajout range au moins une de ses saisons.
  Future<WatchListAddition> addWatchListBatch(
      int listId, Map<String, List<ListableTitle>> sections,
      {bool replaceSeries = false}) async {
    final response = await _dio.post('/api/lists/$listId/batch', data: {
      if (replaceSeries) 'replace_series': true,
      'sections': [
        for (final entry in sections.entries)
          {
            'name': entry.key,
            'items': [for (final title in entry.value) title.toJson()],
          },
      ],
    });
    return WatchListAddition.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  /// Défait un ajout groupé : ses titres et ses catégories restées vides
  /// sortent, les séries qu'il avait remplacées reviennent.
  Future<void> undoWatchListBatch(
      int listId, WatchListAddition batch) async {
    await _dio.post('/api/lists/$listId/batch/undo', data: batch.toJson());
  }

  /// Demande d'un coup les titres de la liste [listId] ([scope] : tous, ou ce
  /// que le serveur n'a pas). Le serveur parle au compagnon titre par titre,
  /// quatre à la fois : une longue liste prend quelques minutes, d'où le délai.
  Future<WatchListRequestResult> requestWatchList(
      int listId, WatchListRequestScope scope) async {
    final response = await _dio.post(
      '/api/lists/$listId/request',
      data: {'scope': scope.wire},
      options: Options(extra: const {
        ApiClient.receiveTimeoutKey: Duration(minutes: 5),
      }),
    );
    return WatchListRequestResult.fromJson(
        Map<String, dynamic>.from(response.data as Map));
  }

  static List<WatchListMember> _readMembers(Object? data) => (data
              as List<dynamic>? ??
          const [])
      .map((e) => WatchListMember.fromJson(Map<String, dynamic>.from(e as Map)))
      .toList();
}
