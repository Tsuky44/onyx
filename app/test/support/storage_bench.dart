import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/pages/storage_page.dart';
import 'package:onyx/screens/settings/storage/storage_open_title.dart';
import 'package:onyx/screens/settings/storage/storage_row.dart';
import 'package:onyx/screens/settings/storage/storage_target.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:provider/provider.dart';

/// Le banc des tests du gestionnaire de stockage : un serveur en mémoire et de
/// quoi désigner une ligne, sa case et sa suppression.

/// Un serveur qui tient une liste, répond quand on le lui dit et retient ce
/// qu'on lui demande de supprimer.
class StorageFakeApi extends ApiClient {
  StorageFakeApi(this.list);

  StorageList list;
  final Map<int, StorageDetails> details = {};

  /// Les suppressions demandées : le numéro, et l'arrêt du suivi.
  final List<(int id, bool stopTracking)> deletes = [];

  /// Ce que le serveur refuse, par numéro.
  final Map<int, Object> failures = {};

  /// Non nul : chaque suppression attend qu'on la termine, par numéro.
  Map<int, Completer<void>>? holds;

  /// Le compte actif de l'app.
  String? account = 'a';

  /// L'adresse où partent les requêtes.
  String server = 'http://maison.local';

  /// Le nombre de lectures de la liste, et du détail de chaque titre.
  int reads = 0;
  int detailReads = 0;

  @override
  String get baseUrl => server;

  @override
  String? get accountId => account;

  @override
  Future<StorageList> getAdminStorage() async {
    reads++;
    return list;
  }

  @override
  Future<StorageDetails> getAdminStorageDetails(int mediaId) async {
    detailReads++;
    return details[mediaId] ??
        StorageDetails(id: mediaId, isShow: false, title: 'Film');
  }

  @override
  Future<MediaDetails> getMediaDetails(int mediaId) async =>
      throw Exception('hors ligne');

  @override
  Future<StorageDeleteReport> deleteAdminStorage(
    int mediaId, {
    bool stopTracking = true,
  }) async {
    deletes.add((mediaId, stopTracking));
    final holds = this.holds;
    if (holds != null) {
      final hold = Completer<void>();
      holds[mediaId] = hold;
      await hold.future;
    }
    final failure = failures[mediaId];
    if (failure != null) {
      Error.throwWithStackTrace(failure, StackTrace.current);
    }
    return const StorageDeleteReport(filesRemoved: 1, bytesFreed: 1000000000);
  }

  /// Le refus du serveur : son code et son message prêt à afficher.
  /// [uncertain] : il ne sait pas si le titre est parti.
  static DioException refusal(int status, String message,
          {bool uncertain = false}) =>
      answer(status, {'error': message, if (uncertain) 'uncertain': true});

  /// Une réponse d'erreur et son corps, quel qu'il soit : la page d'un proxy
  /// posé devant le serveur est un texte.
  static DioException answer(int status, Object? body) {
    final options = RequestOptions(path: '/api/admin/storage');
    return DioException(
      requestOptions: options,
      type: DioExceptionType.badResponse,
      response: Response<Object?>(
        requestOptions: options,
        statusCode: status,
        data: body,
      ),
    );
  }
}

/// La page d'erreur que Cloudflare met à la place d'un 502 ou d'un 504.
const String storageProxyPage =
    '<!DOCTYPE html><title>502: Bad gateway</title>';

const int storageGo = 1000 * 1000 * 1000;

/// Trois films et une série. Alien : le plus lourd, vu il y a longtemps,
/// demandé ; Brazil : vu hier ; Chinatown : jamais lancé.
List<StorageItem> storageLibrary({List<String> playing = const []}) {
  final now = DateTime.now();
  return [
    StorageItem(
      id: 1,
      isShow: false,
      title: 'Alien',
      tmdbId: 348,
      size: 12 * storageGo,
      addedAt: now.subtract(const Duration(days: 900)),
      lastPlayedAt: now.subtract(const Duration(days: 800)),
      playingBy: playing,
      requests: [
        StorageRequest(
          requester: 'max',
          status: 'available',
          requestedAt: now.subtract(const Duration(days: 1000)),
        ),
      ],
    ),
    StorageItem(
      id: 2,
      isShow: false,
      title: 'Brazil',
      tmdbId: 68,
      size: 4 * storageGo,
      addedAt: now.subtract(const Duration(days: 20)),
      lastPlayedAt: now.subtract(const Duration(days: 1, hours: 1)),
    ),
    StorageItem(
      id: 3,
      isShow: false,
      title: 'Chinatown',
      tmdbId: 829,
      size: 2 * storageGo,
      addedAt: now.subtract(const Duration(days: 10)),
    ),
    const StorageItem(
      id: 4,
      isShow: true,
      title: 'Dark',
      tmdbId: 70523,
      size: 80 * storageGo,
      episodeCount: 18,
    ),
  ];
}

StorageList storageList({
  List<StorageItem>? items,
  bool requests = true,
  bool tracking = true,
  String blocked = '',
  StorageSpace? space,
}) =>
    StorageList(
      items: items ?? storageLibrary(),
      requestsAvailable: requests,
      trackingChoice: tracking,
      deletionBlocked: blocked,
      space: space,
    );

/// [count] films, du plus lourd au plus léger : une liste qui défile.
List<StorageItem> storageFilms(int count) => [
      for (var i = 0; i < count; i++)
        StorageItem(
          id: i + 1,
          isShow: false,
          title: 'Film ${i + 1}',
          size: (count - i) * storageGo,
        ),
    ];

/// Une fenêtre trop étroite pour la fiche à côté de la liste : la liste en une
/// colonne, celle où tournent les tests de ce que font les commandes.
const Size kStorageWindow = Size(900, 900);

/// Monte la page comme dans les réglages, dans une fenêtre de [size].
Future<StorageFakeApi> pumpStoragePage(
  WidgetTester tester, {
  Size size = kStorageWindow,
  StorageList? list,
  double textScale = 1,
  bool reducedMotion = false,
  StorageTitleOpener? openTitle,
  void Function(StorageFakeApi api)? prepare,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  final platform = tester.platformDispatcher;
  platform.textScaleFactorTestValue = textScale;
  addTearDown(platform.clearTextScaleFactorTestValue);
  if (reducedMotion) {
    platform.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
  }

  final api = StorageFakeApi(list ?? storageList());
  prepare?.call(api);
  await tester.pumpWidget(Provider<ApiClient>.value(
    value: api,
    child: MaterialApp(
      home: Scaffold(
        body: SettingsLayout(
          isWide: size.width >= 840,
          openSection: (_) {},
          child: StoragePage(openTitle: openTitle ?? (_, __) {}),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  return api;
}

/// Les titres des lignes à l'écran, de haut en bas.
List<String> shownTitles(WidgetTester tester) => [
      for (final row in tester.widgetList<StorageRow>(find.byType(StorageRow)))
        row.item.title,
    ];

Finder rowOf(String title) => find.byWidgetPredicate(
    (widget) => widget is StorageRow && widget.item.title == title);

/// Amène la ligne de [title] sous l'en-tête épinglé : sur un téléphone, elle
/// commence plus bas que l'écran.
Future<void> revealRow(WidgetTester tester, String title) async {
  await tester.scrollUntilVisible(rowOf(title), 80,
      scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
}

Finder checkboxOf(String title) => find.descendant(
    of: rowOf(title), matching: find.byType(StorageCheckbox));

Finder deleteOf(String title) =>
    find.descendant(of: rowOf(title), matching: find.byType(IconButton));
