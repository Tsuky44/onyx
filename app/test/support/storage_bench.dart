import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_row.dart';
import 'package:onyx/screens/settings/storage/storage_target.dart';
import 'package:onyx/services/api_client.dart';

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
  static DioException refusal(int status, String message) {
    final options = RequestOptions(path: '/api/admin/storage');
    return DioException(
      requestOptions: options,
      type: DioExceptionType.badResponse,
      response: Response<Object?>(
        requestOptions: options,
        statusCode: status,
        data: {'error': message},
      ),
    );
  }
}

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
      size: 4 * storageGo,
      addedAt: now.subtract(const Duration(days: 20)),
      lastPlayedAt: now.subtract(const Duration(days: 1, hours: 1)),
    ),
    StorageItem(
      id: 3,
      isShow: false,
      title: 'Chinatown',
      size: 2 * storageGo,
      addedAt: now.subtract(const Duration(days: 10)),
    ),
    const StorageItem(
      id: 4,
      isShow: true,
      title: 'Dark',
      size: 80 * storageGo,
      episodeCount: 18,
    ),
  ];
}

StorageList storageList({
  List<StorageItem>? items,
  bool requests = true,
  bool tracking = true,
}) =>
    StorageList(
      items: items ?? storageLibrary(),
      requestsAvailable: requests,
      trackingChoice: tracking,
    );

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
