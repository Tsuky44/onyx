import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/media_request.dart';
import 'package:onyx/models/my_request.dart';
import 'package:onyx/services/notices/notice.dart';
import 'package:onyx/services/notices/notice_history_store.dart';
import 'package:onyx/services/notices/notices.dart';
import 'package:onyx/services/notices/request_arrivals.dart';

/// Les messages naissent du geste, ce qui arrive seul va dans la cloche, et
/// rien ne se pose sur un film (ADR
/// 2026-12-08-fytroz-notifications-ancrees-et-cloche).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ValueNotifier<bool> player;
  late DateTime now;
  late MemoryNoticeHistoryStore store;
  late NoticeCenter center;

  setUp(() {
    player = ValueNotifier<bool>(false);
    now = DateTime(2026, 12, 8, 20);
    store = MemoryNoticeHistoryStore();
    center = NoticeCenter(
      clock: () => now,
      playerOpen: player,
      store: store,
    );
  });

  tearDown(() {
    center.dispose();
    player.dispose();
  });

  const watched = Notice(message: '22 épisodes marqués vus');
  const arrived = Notice(message: 'Dune est disponible');

  test('une réponse à un geste ne va pas dans la cloche', () {
    center.confirm(watched);

    expect(center.confirmation?.notice.message, '22 épisodes marqués vus');
    expect(center.history, isEmpty);
    expect(center.flight, isNull);
  });

  test('une annonce va dans la cloche, vole vers elle et la fait osciller',
      () {
    center.announce(arrived);

    expect(center.history.single.message, 'Dune est disponible');
    expect(center.unread, 1);
    final flight = center.flight!;
    expect(center.confirmation, isNull);

    center.flightLanded(flight.id);
    expect(center.flight, isNull);
    expect(center.landings, 1);
  });

  test('deux annonces identiques à la suite n’en font qu’une', () {
    center.announce(arrived);
    now = now.add(const Duration(seconds: 2));
    center.announce(arrived);

    expect(center.history, hasLength(1));
  });

  test('rien ne se montre pendant une lecture ; à la fermeture, la dernière '
      'réponse fraîche revient et les annonces se résument en une', () {
    player.value = true;
    center.confirm(watched);
    center.announce(arrived);
    center.announce(const Notice(message: 'Salon TV ne répond plus'));

    expect(center.suspended, isTrue);
    expect(center.confirmation, isNull);
    expect(center.flight, isNull);
    expect(center.history, hasLength(2),
        reason: 'la cloche range tout de suite, même sous le film');

    now = now.add(const Duration(seconds: 5));
    player.value = false;

    expect(center.suspended, isFalse);
    expect(center.confirmation?.notice.message, '22 épisodes marqués vus');
    expect(center.confirmation?.anchor, isNull,
        reason: 'le bouton touché n’est plus là : la bulle monte du bas');
    expect(center.flight?.notice.message, '2 notifications pendant ta lecture');
  });

  test('une réponse retenue plus de dix secondes est jetée à la fermeture',
      () {
    player.value = true;
    center.confirm(watched);
    now = now.add(const Duration(minutes: 40));
    player.value = false;

    expect(center.confirmation, isNull);
  });

  test('un échec pendant une lecture ne se perd pas : il va dans la cloche',
      () {
    player.value = true;
    center.confirm(const Notice(
      message: 'Impossible d’envoyer la demande.',
      tone: NoticeTone.error,
    ));

    expect(center.history.single.tone, NoticeTone.error);
    player.value = false;
    expect(center.flight?.notice.message, 'Impossible d’envoyer la demande.');
  });

  test('la bulle à l’écran attend avec le reste quand un lecteur s’ouvre', () {
    center.confirm(watched);
    player.value = true;

    expect(center.confirmation, isNull);
    now = now.add(const Duration(seconds: 3));
    player.value = false;
    expect(center.confirmation?.notice.message, '22 épisodes marqués vus');
  });

  test('l’historique suit le compte, et ouvrir la cloche, c’est avoir vu',
      () async {
    await center.useAccount('salon');
    center.announce(arrived);
    expect(store.saved['salon'], hasLength(1));

    await center.useAccount('chambre');
    expect(center.history, isEmpty);

    await center.useAccount('salon');
    expect(center.history.single.message, 'Dune est disponible');
    expect(center.unread, 1);

    center.markAllRead();
    expect(center.unread, 0);
    expect(store.saved['salon']!.single.read, isTrue);
  });

  test('replier une attente ne replie pas la bulle qui l’a remplacée', () {
    final waiting = center.confirm(
        const Notice(message: 'Demande de 12 titres en cours…'));
    center.confirm(watched);
    center.dismiss(waiting);
    expect(center.confirmation?.notice.message, '22 épisodes marqués vus');

    final again = center.confirm(
        const Notice(message: 'Demande de 12 titres en cours…'));
    center.dismiss(again);
    expect(center.confirmation, isNull);
  });

  test('une ligne de la cloche se relit telle qu’elle a été écrite', () {
    final entry = NoticeEntry(
      id: 'a',
      message: 'Dune est disponible',
      detail: 'Ta demande est arrivée sur le serveur.',
      tone: NoticeTone.success,
      at: now,
    );
    final back = NoticeEntry.fromJson(entry.toJson())!;

    expect(back.message, entry.message);
    expect(back.detail, entry.detail);
    expect(back.tone, NoticeTone.success);
    expect(back.at, now);
    expect(NoticeEntry.fromJson('abîmé'), isNull);
  });

  group('un titre demandé devenu disponible', () {
    MyRequest request(MyRequestStatus status) => MyRequest(
          tmdbId: 438631,
          mediaType: RequestMediaType.movie,
          title: 'Dune',
          posterPath: null,
          seasons: const [],
          status: status,
          requestedAt: null,
          progress: null,
        );

    test('est annoncé quand il passe à disponible', () {
      expect(
        newlyAvailable(
          [request(MyRequestStatus.processing)],
          [request(MyRequestStatus.available)],
        ),
        hasLength(1),
      );
    });

    test('ne l’est pas au premier passage, ni deux fois', () {
      expect(newlyAvailable(const [], [request(MyRequestStatus.available)]),
          isEmpty);
      expect(
        newlyAvailable(
          [request(MyRequestStatus.available)],
          [request(MyRequestStatus.available)],
        ),
        isEmpty,
      );
    });
  });
}
