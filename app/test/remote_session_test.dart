import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/remote_control.dart';
import 'package:onyx/navigation/playback_launcher.dart';
import 'package:onyx/models/remote_state.dart';
import 'package:onyx/models/server_capabilities.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/notices/notices.dart';
import 'package:onyx/services/remote_session.dart';
import 'package:onyx/theme/app_icons.dart';
import 'package:onyx/widgets/global/device_picker.dart';
import 'package:onyx/widgets/global/remote_device_info.dart';
import 'package:onyx/widgets/global/remote_tv_picker.dart';
import 'package:onyx/widgets/global/remote_tv_playback.dart';

import 'support/notice_bench.dart';

/// Le téléphone et la télé qu'il pilote (docs/telecommande-telephone.md,
/// 3.3). Les tests tournent dans `testWidgets` pour son horloge factice.

const _salon = RemoteDevice(
    id: 4, name: 'Salon', client: 'Android TV 1.4.2', reachable: true);

const _tablette = RemoteDevice(
    id: 6,
    name: 'Tablette',
    client: 'Android 1.4.2',
    reachable: true,
    child: AccountRef(id: 3, username: 'Léa'));

RemotePlayerState _playing(int seconds) => RemotePlayerState(
      playback: RemotePlayerPhase.playing,
      media: const RemoteMediaInfo(id: 7, title: 'Dune'),
      position: Duration(seconds: seconds),
      duration: const Duration(hours: 2),
      rate: 1,
    );

class _Memory implements RemoteSessionMemory {
  final Map<String, int> saved = {};

  @override
  Future<int?> read(String account) async => saved[account];

  @override
  Future<void> write(String account, int? deviceId) async {
    if (deviceId == null) {
      saved.remove(account);
    } else {
      saved[account] = deviceId;
    }
  }
}

DioException _status(int code) => DioException(
      requestOptions: RequestOptions(path: '/'),
      response:
          Response(requestOptions: RequestOptions(path: '/'), statusCode: code),
    );

class _Api extends ApiClient {
  _Api();

  bool remoteState = true;
  RemoteDevice device = _salon;
  int deviceStatus = 200;
  int? sendStatus;
  final List<String> sent = [];
  int waits = 0;

  /// Les réponses à venir de l'attente d'état ; vide, elle attend jusqu'à
  /// l'annulation, comme le serveur jusqu'au prochain changement.
  final List<Object> answers = [];

  @override
  Future<ServerCapabilities?> remoteCapabilities() async => ServerCapabilities(
        capabilities: {
          ServerCapabilities.remoteControl,
          if (remoteState) ServerCapabilities.remoteState,
        },
      );

  @override
  Future<List<RemoteDevice>> listRemoteDevices({bool children = false}) async =>
      [device];

  final List<String> added = [];

  @override
  Future<TitleChildren> setTitleForChild(int mediaId, int childId,
      {required ChildTitleMark? mark}) async {
    added.add('$mediaId $childId ${mark?.name}');
    sendStatus = null;
    return const TitleChildren();
  }

  @override
  Future<RemoteDevice> getRemoteDevice(int id) async {
    if (deviceStatus != 200) throw _status(deviceStatus);
    return device;
  }

  @override
  Future<RemoteStateUpdate> waitRemoteDeviceState(
    int deviceId, {
    int? since,
    CancelToken? cancelToken,
  }) async {
    waits++;
    if (answers.isNotEmpty) {
      final next = answers.removeAt(0);
      if (next is DioException) throw next;
      return next as RemoteStateUpdate;
    }
    final cancelled = Completer<RemoteStateUpdate>();
    unawaited(cancelToken?.whenCancel.then((_) => cancelled.completeError(
        DioException(
            requestOptions: RequestOptions(path: '/'),
            type: DioExceptionType.cancel))));
    return cancelled.future;
  }

  @override
  Future<void> sendRemoteCommand(
    int deviceId, {
    required RemoteAction action,
    int mediaId = 0,
    Duration position = Duration.zero,
    bool fromStart = false,
    Duration delta = Duration.zero,
    String track = '',
    RemoteSettingKey? setting,
    RemotePrompt? prompt,
    bool accept = false,
  }) async {
    if (sendStatus case final code?) throw _status(code);
    sent.add('$deviceId ${action.wire} $mediaId ${position.inSeconds}'
        '${fromStart ? ' début' : ''}');
  }
}

RemoteStateUpdate _update(int version,
        {bool reachable = true, RemotePlayerState? state, int ageMs = 0}) =>
    RemoteStateUpdate(
      version: version,
      reachable: reachable,
      otherProfile: false,
      age: Duration(milliseconds: ageMs),
      state: state,
    );

void main() {
  setUp(NoticeBench.reset);

  late _Api api;
  late _Memory memory;
  late String? account;
  late RemoteSession session;
  late List<String> messages;
  late DateTime now;

  /// L'horloge de la session avance avec celle du test.
  Future<void> wait(WidgetTester tester, Duration d) async {
    now = now.add(d);
    await tester.pump(d);
  }

  setUp(() {
    now = DateTime(2026, 12, 3, 20);
    api = _Api();
    memory = _Memory();
    account = 'moi';
    messages = [];
    session = RemoteSession(
      api: () async => api,
      account: () => account,
      memory: memory,
      now: () => now,
    );
    session.messages.listen(messages.add);
  });

  tearDown(() => session.dispose());

  testWidgets('connectée, la télé est retenue et son état suivi',
      (tester) async {
    api.answers.add(_update(3, state: _playing(60), ageMs: 1000));
    session.accountChanged();
    await session.connect(_salon);
    await tester.pump();
    expect(memory.saved, {'moi': 4});
    expect(session.state?.media?.title, 'Dune');
    await wait(tester, const Duration(seconds: 2));
    expect(session.position.inSeconds, 63,
        reason: 'publiée il y a 1 s, reçue il y a 2 s, au rythme 1');
    session.disconnect();
    expect(memory.saved, isEmpty);
    expect(session.isConnected, isFalse);
  });

  testWidgets('un serveur sans état publié ne connecte pas', (tester) async {
    api.remoteState = false;
    session.accountChanged();
    await expectLater(
        session.connect(_salon), throwsA(isA<RemoteSessionException>()));
    expect(session.isConnected, isFalse);
  });

  testWidgets('lancer depuis le début, ou là où en est le compte',
      (tester) async {
    session.accountChanged();
    await session.connect(_salon);
    await session.play(7);
    await session.play(7, resumeAtSeconds: 0);
    await session.play(7, resumeAtSeconds: 90);
    expect(api.sent, ['4 play 7 0', '4 play 7 0 début', '4 play 7 90']);
  });

  testWidgets('la pause se voit tout de suite, la télé confirme ensuite',
      (tester) async {
    api.answers.add(_update(3, state: _playing(60)));
    session.accountChanged();
    await session.connect(_salon);
    await tester.pump();
    await session.send(RemoteAction.pause);
    expect(session.state?.playback, RemotePlayerPhase.paused);
    expect(session.position.inSeconds, 60);
    await wait(tester, const Duration(seconds: 3));
    expect(session.state?.playback, RemotePlayerPhase.playing,
        reason: 'sans confirmation, l’état de la télé reprend la main');
  });

  testWidgets('une télé sans boîte ouverte est relue à intervalle, puis lâchée',
      (tester) async {
    for (var i = 0; i < 20; i++) {
      api.answers.add(_update(0, reachable: false));
    }
    session.accountChanged();
    await session.connect(_salon);
    await tester.pump();
    await wait(tester, const Duration(seconds: 10));
    expect(api.waits, lessThan(6), reason: 'pas de boucle à vide');
    await wait(tester, const Duration(seconds: 30));
    expect(session.isConnected, isFalse);
    expect(messages.single, contains('ne répond plus'));
    expect(memory.saved, {'moi': 4},
        reason: 'retenue : elle reviendra si elle se rallume');
  });

  testWidgets('un appareil retiré du compte est oublié', (tester) async {
    api.answers.add(_status(404));
    session.accountChanged();
    await session.connect(_salon);
    await tester.pump();
    expect(session.isConnected, isFalse);
    expect(memory.saved, isEmpty);
    expect(messages.single, contains('plus connecté à ce compte'));
  });

  testWidgets('à l’ouverture, la télé retenue revient si elle est allumée',
      (tester) async {
    memory.saved['moi'] = 4;
    session.accountChanged();
    await tester.pump();
    expect(session.device?.id, 4);

    final other = RemoteSession(
        api: () async => api, account: () => 'moi', memory: memory);
    addTearDown(other.dispose);
    api.device = const RemoteDevice(
        id: 4, name: 'Salon', client: 'Android TV 1.4.2', reachable: false);
    other.accountChanged();
    await tester.pump();
    expect(other.isConnected, isFalse, reason: 'éteinte : rien');
  });

  testWidgets('changer de compte lâche la télé de l’autre', (tester) async {
    session.accountChanged();
    await session.connect(_salon);
    account = 'quelqu’un';
    session.accountChanged();
    await tester.pump();
    expect(session.isConnected, isFalse);
    expect(memory.saved, {'moi': 4}, reason: 'elle reste retenue pour moi');
  });

  test('la fenêtre range à part les appareils où Onyx est fermé', () {
    const devices = [
      RemoteDevice(
          id: 1, name: 'Bureau', client: 'Windows 1.4', reachable: true),
      RemoteDevice(
          id: 2, name: 'Chambre', client: 'webOS 1.4', reachable: false),
      RemoteDevice(id: 3, name: 'Salon', client: 'tvOS 1.4', reachable: true),
      RemoteDevice(
          id: 4, name: 'Pixel', client: 'Android 1.4', reachable: true),
    ];
    List<int> online({int? selectedId}) => [
          for (final d in devices)
            if (devicePickerIsOnline(d, selectedId: selectedId)) d.id,
        ];
    expect(online(), [1, 3, 4],
        reason: 'télé, ordinateur, téléphone ; la télé éteinte est repliée');
    expect(online(selectedId: 2), [1, 2, 3, 4],
        reason: 'celui qu’on pilote reste, pour s’en déconnecter');
    expect(remoteDeviceIsTv(devices[1]), isTrue);
    expect(remoteDeviceIcon(devices[0]), AppIcons.computer);
    expect(remoteDeviceIcon(devices[3]), AppIcons.phone);
  });

  test('ce que dit la ligne d’un appareil', () {
    const other = RemoteDevice(
        id: 3,
        name: 'Salon',
        client: 'Android TV',
        reachable: true,
        otherProfile: true);
    expect(remoteTargetStatus(other, connected: false),
        'Utilisé par quelqu’un d’autre');
    expect(remoteTargetStatus(_salon, connected: true), 'Connecté');
    expect(remoteTargetStatus(_salon, connected: false), 'Prêt');
    const off =
        RemoteDevice(id: 5, name: 'Chambre', client: 'webOS', reachable: false);
    expect(remoteTargetStatus(off, connected: true),
        'Ne répond pas pour l’instant');
  });

  testWidgets('l’appareil d’un enfant ne se retient pas', (tester) async {
    session.accountChanged();
    await session.connect(_salon);
    await session.connect(_tablette);
    await tester.pump();
    expect(memory.saved.values, [4],
        reason: 'au prochain lancement, seule la télé du compte revient');
    session.disconnect();
    await tester.pump();
    expect(memory.saved.values, [4]);
  });

  testWidgets('toucher cet appareil-ci arrête de piloter', (tester) async {
    session.accountChanged();
    await session.connect(_salon);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: RemoteTvPicker(session: session, api: api)),
    ));
    await tester.pump();
    expect(find.text('Piloté'), findsOneWidget);
    expect(find.text('Ouvrir la télécommande'), findsOneWidget);

    await tester.tap(find.text('Les lectures restent ici'));
    await tester.pump();
    expect(session.isConnected, isFalse);
    // Démonte la fenêtre pour que sa minuterie s'arrête.
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('une lecture demandée, télé connectée', () {
    Media media(int id) => Media(
        id: id,
        type: MediaType.movie,
        title: 'Dune',
        duration: 0,
        createdAt: DateTime(2026));

    Future<BuildContext> mount(WidgetTester tester) async {
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: Builder(builder: (c) {
          context = c;
          return const SizedBox();
        })),
      ));
      return context;
    }

    testWidgets('part sur la télé, et le dit', (tester) async {
      final context = await mount(tester);
      session.accountChanged();
      await session.connect(_salon);
      final handled = await playOnConnectedTv(
          context, session, PlaybackRequest(media(7), resumeAtSeconds: 90));
      await tester.pump();
      expect(handled, isTrue);
      expect(api.sent, ['4 play 7 90']);
      expect(NoticeBench.message, 'Lecture sur Salon');
      expect(NoticeBench.shown?.actionLabel, 'Télécommande');
    });

    testWidgets('le message s’efface seul, malgré son action', (tester) async {
      // Une action le gardait à l'écran jusqu'au toucher : il couvrait le
      // mini-lecteur et le bas de la télécommande (essais du 2026-12-03).
      final context = await mount(tester);
      session.accountChanged();
      await session.connect(_salon);
      // La bulle vit le temps qu'on lui donne, action ou non : la couche le
      // tient (test/notice_layer_test.dart).
      await playOnConnectedTv(context, session, PlaybackRequest(media(7)));
      await tester.pump();
      expect(NoticeBench.message, 'Lecture sur Salon');
      expect(NoticeCenter.instance.confirmation?.duration,
          const Duration(seconds: 4));

      api.sendStatus = 409;
      await playOnConnectedTv(context, session, PlaybackRequest(media(7)));
      await tester.pump();
      expect(NoticeBench.shown?.actionLabel, 'Lire ici');
      expect(NoticeCenter.instance.confirmation?.duration,
          const Duration(seconds: 6));
    });

    testWidgets('une vidéo de l’appareil reste ici', (tester) async {
      final context = await mount(tester);
      session.accountChanged();
      await session.connect(_salon);
      final handled =
          await playOnConnectedTv(context, session, PlaybackRequest(media(-3)));
      await tester.pump();
      expect(handled, isFalse);
      expect(api.sent, isEmpty);
    });

    testWidgets('un envoi raté propose « Lire ici » sans lire en silence',
        (tester) async {
      final context = await mount(tester);
      session.accountChanged();
      await session.connect(_salon);
      api.sendStatus = 409;
      final handled =
          await playOnConnectedTv(context, session, PlaybackRequest(media(7)));
      await tester.pump();
      expect(handled, isTrue);
      expect(NoticeBench.message, 'Onyx n’est plus ouvert sur Salon.');
      expect(NoticeBench.shown?.actionLabel, 'Lire ici');
    });

    testWidgets('le temps d’écran écoulé de l’enfant se dit à son parent',
        (tester) async {
      final context = await mount(tester);
      session.accountChanged();
      await session.connect(_tablette);
      api.sendStatus = 423;
      await playOnConnectedTv(context, session, PlaybackRequest(media(7)));
      await tester.pump();
      expect(NoticeBench.message, contains('Le temps d’écran de Léa'));
      expect(NoticeBench.message, contains('Mes enfants'));
    });

    testWidgets('un titre caché à l’enfant se propose avant de se lancer',
        (tester) async {
      final context = await mount(tester);
      session.accountChanged();
      await session.connect(_tablette);
      api.sendStatus = 403;
      final handled =
          playOnConnectedTv(context, session, PlaybackRequest(media(7)));
      await tester.pumpAndSettle();
      expect(find.text('Ce titre est caché à Léa'), findsOneWidget);
      await tester.tap(find.text('Ajouter et lancer'));
      await tester.pumpAndSettle();
      expect(await handled, isTrue);
      expect(api.added, ['7 3 added']);
      expect(api.sent, ['6 play 7 0']);
      expect(NoticeBench.message, 'Lecture sur Tablette');
    });

    testWidgets('sans télé connectée, la lecture reste ici', (tester) async {
      final context = await mount(tester);
      final handled =
          await playOnConnectedTv(context, session, PlaybackRequest(media(7)));
      expect(handled, isFalse);
    });
  });
}
