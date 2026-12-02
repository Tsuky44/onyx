import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/storage/storage_bulk_delete.dart';

// Le déroulé d'une suppression groupée, sans écran.

StorageItem _item(int id, {int size = 10, List<String> playingBy = const []}) =>
    StorageItem(
      id: id,
      isShow: false,
      title: 'Film $id',
      size: size,
      playingBy: playingBy,
    );

const _report = StorageDeleteReport(
  filesRemoved: 1,
  bytesFreed: 0,
  mediaHub: StorageMediaHubRemoval(
      manager: 'sorraa', managerRemoved: true, requestsRemoved: 2),
);

void main() {
  /// Une suppression dont chaque titre attend qu'on le termine.
  late Map<int, Completer<StorageDeleteReport>> pending;
  late List<int> deleted;

  setUp(() {
    pending = {};
    deleted = [];
  });

  StorageBulkDelete bulkOf(List<StorageItem> targets) {
    final bulk = StorageBulkDelete(
      targets: targets,
      delete: (item) =>
          (pending[item.id] = Completer<StorageDeleteReport>()).future,
      describeError: (error) => 'refus : $error',
      describePlaying: (item) => '${item.playingBy.join(', ')} regarde',
      onDeleted: (item) => deleted.add(item.id),
    );
    return bulk;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  List<StorageDeleteStatus> statuses(StorageBulkDelete bulk) =>
      [for (final item in bulk.targets) bulk.statusOf(item)];

  test('une suppression à la fois, dans l’ordre', () async {
    final bulk = bulkOf([_item(1), _item(2)]);
    final run = bulk.run();
    await settle();
    expect(pending.keys, [1]);
    expect(bulk.running, isTrue);
    expect(bulk.current?.id, 1);
    expect(statuses(bulk),
        [StorageDeleteStatus.deleting, StorageDeleteStatus.pending]);

    pending[1]!.complete(_report);
    await settle();
    expect(pending.keys, [1, 2], reason: 'le deuxième attend le premier');
    expect(bulk.processed, 1);
    expect(deleted, [1], reason: 'la ligne part dès que le titre est supprimé');

    pending[2]!.complete(_report);
    await run;
    expect(bulk.finished, isTrue);
    expect(bulk.running, isFalse);
    expect(bulk.current, isNull);
    expect(bulk.succeeded, 2);
    expect(bulk.skipped, 0);
    expect(bulk.freedBytes, 20,
        reason: 'le poids de la liste : le gestionnaire a effacé lui-même');
    expect(bulk.requestsRemoved, 4);
  });

  test('la liste visée est figée', () async {
    final targets = [_item(1), _item(2)];
    final bulk = bulkOf(targets);
    targets.clear();
    expect(bulk.total, 2);
    expect(bulk.totalBytes, 20);
    expect(() => bulk.targets.clear(), throwsUnsupportedError);
  });

  test('un échec garde sa raison et n’arrête pas la suite', () async {
    final bulk = bulkOf([_item(1), _item(2)]);
    final run = bulk.run();
    await settle();
    pending[1]!.completeError('409');
    await settle();
    pending[2]!.complete(_report);
    await run;

    expect(statuses(bulk),
        [StorageDeleteStatus.failed, StorageDeleteStatus.done]);
    expect(bulk.reasonOf(bulk.targets.first), 'refus : 409');
    expect(bulk.failed, 1);
    expect(bulk.freedBytes, 10);
    expect(deleted, [2]);
    expect([for (final item in bulk.byOutcome) item.id], [1, 2],
        reason: 'les échecs en tête du résultat');
  });

  test('un titre en lecture compte en échec sans être demandé au serveur',
      () async {
    final bulk = bulkOf([
      _item(1, playingBy: ['Léa']),
      _item(2),
    ]);
    expect(bulk.playingCount, 1);
    final run = bulk.run();
    await settle();
    expect(pending.keys, [2]);
    pending[2]!.complete(_report);
    await run;

    expect(bulk.failed, 1);
    expect(bulk.processed, 2);
    expect(bulk.reasonOf(bulk.targets.first), 'Léa regarde');
  });

  test('interrompre termine le titre en cours, puis s’arrête', () async {
    final bulk = bulkOf([_item(1), _item(2), _item(3)]);
    final run = bulk.run();
    await settle();
    bulk.stop();
    expect(bulk.stopRequested, isTrue);
    expect(bulk.running, isTrue, reason: 'le premier n’est pas encore fini');

    pending[1]!.complete(_report);
    await run;
    expect(pending.keys, [1]);
    expect(statuses(bulk), [
      StorageDeleteStatus.done,
      StorageDeleteStatus.skipped,
      StorageDeleteStatus.skipped,
    ]);
    expect(bulk.skipped, 2);
    expect(bulk.succeeded, 1);
  });

  test('un titre supprimé ne compte jamais en échec', () async {
    final bulk = StorageBulkDelete(
      targets: [_item(1), _item(2)],
      delete: (_) async => _report,
      describeError: (error) => 'refus : $error',
      describePlaying: (_) => '',
      onDeleted: (_) => throw StateError('la page est partie'),
    );
    await bulk.run();
    expect(statuses(bulk),
        [StorageDeleteStatus.done, StorageDeleteStatus.done]);
    expect(bulk.failed, 0);
    expect(bulk.finished, isTrue, reason: 'le volet doit montrer le résultat');
  });

  test('un serveur changé en cours de route arrête tout', () async {
    final bulk = bulkOf([_item(1), _item(2)]);
    final run = bulk.run();
    await settle();
    pending[1]!.completeError(const StorageServerChanged());
    await run;

    expect(pending.keys, [1], reason: 'le même numéro y est un autre titre');
    expect(statuses(bulk),
        [StorageDeleteStatus.failed, StorageDeleteStatus.skipped]);
  });

  test('sans réponse du serveur, le titre suivant ne part pas', () async {
    final bulk = StorageBulkDelete(
      targets: [_item(1), _item(2)],
      delete: (item) =>
          (pending[item.id] = Completer<StorageDeleteReport>()).future,
      describeError: (error) => 'refus : $error',
      describePlaying: (_) => '',
      stopsOn: (error) => error == 'échéance',
    );
    final run = bulk.run();
    await settle();
    pending[1]!.completeError('échéance');
    await run;

    expect(pending.keys, [1], reason: 'il travaille peut-être encore');
    expect(statuses(bulk),
        [StorageDeleteStatus.failed, StorageDeleteStatus.skipped]);
  });

  test('abandonnée, elle s’arrête après le titre en cours et se tait',
      () async {
    final bulk = bulkOf([_item(1), _item(2)]);
    var notified = 0;
    bulk.addListener(() => notified++);
    final run = bulk.run();
    await settle();
    bulk.abandon();
    final before = notified;
    pending[1]!.complete(_report);
    await run;

    expect(pending.keys, [1]);
    expect(bulk.succeeded, 1);
    expect(notified, before, reason: 'l’écran est parti');
  });

  test('ne se lance qu’une fois', () async {
    final bulk = bulkOf([_item(1)]);
    final run = bulk.run();
    await bulk.run();
    await settle();
    expect(pending.keys, [1]);
    pending[1]!.complete(_report);
    await run;
    expect(bulk.succeeded, 1);
  });
}
