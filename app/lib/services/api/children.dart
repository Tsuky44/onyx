part of '../api_client.dart';

/// Les enfants d'un parent : ce qu'ils voient, leurs titres et leur temps
/// d'écran. Voir `server/handlers/child_page.go`.
mixin _ChildrenEndpoints {
  Dio get _dio;

  /// Ce que les enfants du compte en session voient d'un film ou d'une série.
  Future<TitleChildren> getTitleChildren(int mediaId) async {
    final response = await _dio.get("/api/media/$mediaId/children");
    return TitleChildren.fromJson(response.data as Map<String, dynamic>);
  }

  /// Ajoute ou cache un film ou une série à un enfant dont le compte est un
  /// parent. Null efface ce choix : l'âge du titre décide de nouveau. Rend ce
  /// que chaque enfant en voit ensuite.
  Future<TitleChildren> setTitleForChild(int mediaId, int childId,
      {required ChildTitleMark? mark}) async {
    final path = "/api/media/$mediaId/children/$childId";
    final response = await switch (mark) {
      ChildTitleMark.added => _dio.put(path),
      ChildTitleMark.hidden => _dio.put("$path/hidden"),
      null => _dio.delete(path),
    };
    return TitleChildren.fromJson(response.data as Map<String, dynamic>);
  }

  Future<ChildPage> getChildPage(int childId) async =>
      _childPage(await _dio.get("/api/me/children/$childId"));

  /// L'âge du profil, et s'il s'en tient aux titres que ses parents ajoutent.
  Future<ChildPage> setChildView(int childId,
          {required int maxAge, required bool selectionOnly}) async =>
      _childPage(await _dio.put("/api/me/children/$childId",
          data: {'max_age': maxAge, 'selection_only': selectionOnly}));

  Future<ChildPage> setChildScreenTime(int childId, ScreenRules rules) async =>
      _childPage(await _dio.put("/api/me/children/$childId/screen-time",
          data: rules.toJson()));

  /// Laisse l'enfant regarder encore [minutes], quoi que disent ses règles.
  /// Zéro reprend le temps accordé.
  Future<ChildPage> giveChildTime(int childId, int minutes) async =>
      _childPage(await _dio.post("/api/me/children/$childId/extra-time",
          data: {'minutes': minutes}));

  static ChildPage _childPage(Response<dynamic> response) =>
      ChildPage.fromJson(response.data as Map<String, dynamic>);

  /// Le temps d'écran du compte en session.
  Future<ScreenTime> getMyScreenTime() async {
    final response = await _dio.get("/api/me/screen-time");
    return ScreenTime.fromJson(response.data as Map<String, dynamic>);
  }
}
