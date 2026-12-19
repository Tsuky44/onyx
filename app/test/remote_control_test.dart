import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/remote_control.dart';
import 'package:onyx/models/remote_state.dart';
import 'package:onyx/screens/remote/remote_control_screen.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/remote_control_inbox.dart';
import 'package:onyx/widgets/global/send_to_device_sheet.dart';

/// Envoyer un média sur un autre appareil du compte, et le piloter.

RemoteCommand _command(
  int seq,
  String action, {
  int mediaId = 7,
  int position = 0,
  bool fromStart = false,
  int delta = 0,
  String track = '',
  String setting = '',
  String prompt = '',
  bool accept = false,
  String from = 'Pixel',
}) =>
    RemoteCommand.fromJson({
      'seq': seq,
      'action': action,
      'media_id': action == 'play' ? mediaId : 0,
      'position_seconds': position,
      'from_start': fromStart,
      'delta_seconds': delta,
      'track': track,
      if (setting.isNotEmpty) 'setting': setting,
      'prompt': prompt,
      'accept': accept,
      'from': from,
      if (action == 'play')
        'media': {'id': mediaId, 'type': 'movie', 'title': 'Dune'},
    });

class _Player implements RemoteControlledPlayer {
  _Player(this.mediaId);

  @override
  final int mediaId;
  final List<String> log = [];

  /// À part : l'annonce « Piloté depuis » n'est pas un ordre.
  final List<String> notices = [];
  RemotePlayerState state = RemotePlayerState.idle;

  @override
  void applyPlaying(bool playing) => log.add(playing ? 'resume' : 'pause');

  @override
  void applySeek(Duration position) => log.add('seek ${position.inSeconds}');

  @override
  void applySeekBy(Duration delta) => log.add('seekBy ${delta.inSeconds}');

  @override
  void skipIntro() => log.add('skipIntro');

  @override
  void nextEpisode() => log.add('next');

  @override
  void previousEpisode() => log.add('previous');

  @override
  void selectAudio(String track) => log.add('audio $track');

  @override
  void selectSubtitle(String track) => log.add('subtitle "$track"');

  @override
  void answer(RemotePrompt prompt, {required bool accept}) =>
      log.add('answer ${prompt.wire} $accept');

  @override
  void selectSetting(RemoteSettingKey key, String choice) =>
      log.add('${key.wire} $choice');

  @override
  void notice(String message) => notices.add(message);

  @override
  void stop() => log.add('stop');

  @override
  void openMedia(HomeMediaItem media, Duration? position) =>
      log.add('open ${media.media.id} ${position?.inSeconds}');

  @override
  RemotePlayerState snapshot() => state;
}

class _Api extends ApiClient {
  _Api(this.devices);

  List<Map<String, dynamic>> devices;
  final List<String> sent = [];

  /// Les titres ajoutés à un enfant, et si le dernier envoi lui est caché.
  final List<String> added = [];
  bool hidden = false;

  @override
  Future<List<RemoteDevice>> listRemoteDevices({bool children = false}) async =>
      [
        for (final device in devices.map(RemoteDevice.fromJson))
          if (children || device.child == null) device,
      ];

  @override
  Future<TitleChildren> setTitleForChild(int mediaId, int childId,
      {required ChildTitleMark? mark}) async {
    added.add('$mediaId $childId ${mark?.name}');
    hidden = false;
    return const TitleChildren();
  }

  @override
  Future<RemoteDevice> getRemoteDevice(int id) async =>
      RemoteDevice.fromJson(devices.firstWhere((d) => d['id'] == id));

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
    if (hidden) {
      final request = RequestOptions(path: '/');
      throw DioException(
          requestOptions: request,
          response: Response(requestOptions: request, statusCode: 403));
    }
    sent.add('$deviceId ${action.wire} $mediaId ${position.inSeconds}'
        '${fromStart ? ' début' : ''}');
  }
}

Map<String, dynamic> _device(
  int id,
  String name, {
  bool reachable = true,
  Map<String, dynamic>? playing,
  bool ofLea = false,
}) =>
    {
      if (ofLea) 'child': {'id': 3, 'username': 'Léa'},
      'id': id,
      'name': name,
      'client': 'Android TV 1.4.2',
      'reachable': reachable,
      if (playing != null) 'playing': playing,
    };

const _dune = {
  'media_id': 7,
  'title': 'Dune',
  'position_seconds': 120,
  'duration_seconds': 6000,
  'paused': false,
};

void main() {
  group('la boîte de la télécommande', () {
    late List<String> opened;
    late RemoteControlInbox inbox;

    setUp(() {
      opened = [];
      inbox = RemoteControlInbox(
        listeners: () => const [],
        openPlayer: (media, position) =>
            opened.add('${media.media.id} ${position?.inSeconds}'),
      );
    });

    test('sans lecteur ouvert, « lire » en ouvre un', () {
      inbox.receive(_command(1, 'pause'));
      inbox.receive(_command(2, 'play', position: 90));
      inbox.receive(_command(3, 'play', mediaId: 8));
      expect(opened, ['7 90', '8 null'],
          reason: 'sans position, l’appareil reprend où en est le compte');
    });

    test('le lecteur ouvert reçoit les ordres', () {
      final player = _Player(7);
      inbox.attach(player);
      inbox.receive(_command(1, 'pause'));
      inbox.receive(_command(2, 'seek', position: 300));
      inbox.receive(_command(3, 'play', position: 400));
      inbox.receive(_command(4, 'play', mediaId: 9));
      inbox.receive(_command(5, 'stop'));
      expect(player.log,
          ['pause', 'seek 300', 'seek 400', 'resume', 'open 9 null', 'stop']);
      expect(opened, isEmpty);
    });

    test('un ordre redonné ne s’exécute pas deux fois', () {
      final player = _Player(7);
      inbox.attach(player);
      inbox.receive(_command(5, 'pause'));
      inbox.receive(_command(5, 'pause'));
      inbox.receive(_command(4, 'stop'));
      expect(player.log, ['pause']);
    });

    test('un ordre inconnu d’un serveur plus récent est ignoré', () {
      final player = _Player(7);
      inbox.attach(player);
      inbox.receive(_command(1, 'volume'));
      expect(player.log, isEmpty);
    });

    test('chaque ordre fait le geste de la touche du même nom', () {
      final player = _Player(7);
      inbox.attach(player);
      inbox.receive(_command(1, 'seek_by', delta: -10));
      inbox.receive(_command(2, 'skip_intro'));
      inbox.receive(_command(3, 'next_episode'));
      inbox.receive(_command(4, 'previous_episode'));
      inbox.receive(_command(5, 'set_audio', track: 'a1'));
      inbox.receive(_command(6, 'set_subtitle'));
      inbox.receive(_command(7, 'answer', prompt: 'next_up', accept: true));
      inbox.receive(_command(8, 'answer'));
      inbox.receive(
          _command(9, 'set_setting', setting: 'quality', track: '720p'));
      inbox
          .receive(_command(10, 'set_setting', setting: 'volume', track: '11'));
      inbox.receive(_command(11, 'set_setting', setting: 'speed'));
      expect(player.log, [
        'seekBy -10',
        'skipIntro',
        'next',
        'previous',
        'audio a1',
        'subtitle ""',
        'answer next_up true',
        'quality 720p',
      ]);
    });

    test('« depuis le début » repart de zéro, ouvert ou non', () {
      final player = _Player(7);
      inbox.receive(_command(1, 'play', fromStart: true, position: 300));
      expect(opened, ['7 0']);
      inbox.attach(player);
      inbox.receive(_command(2, 'play', fromStart: true));
      expect(player.log, ['seek 0', 'resume']);
    });

    test('le téléphone qui pilote s’annonce une fois, même avant le lecteur',
        () {
      inbox.receive(_command(1, 'play', from: 'Pixel'));
      final player = _Player(7);
      inbox.attach(player);
      inbox.receive(_command(2, 'pause', from: 'Pixel'));
      inbox.receive(_command(3, 'resume', from: 'iPhone'));
      expect(player.notices, ['Piloté depuis Pixel', 'Piloté depuis iPhone']);
    });

    test('chaque compte a ses numéros', () {
      final player = _Player(7);
      inbox.attach(player);
      inbox.receive(_command(5, 'pause'), key: 'a');
      inbox.receive(_command(5, 'resume'), key: 'b');
      expect(player.log, ['pause', 'resume']);
    });
  });

  group('un compte que la télé n’affiche pas', () {
    late List<String> events;
    late bool switches;
    late RemoteControlInbox inbox;

    setUp(() {
      events = [];
      switches = true;
      inbox = RemoteControlInbox(
        listeners: () => const [],
        openPlayer: (media, position) =>
            events.add('open ${media.media.id} ${position?.inSeconds}'),
        switchTo: (accountId) async {
          events.add('switch $accountId');
          return switches;
        },
      );
    });

    test('« lire » quitte le lecteur, passe sur ce compte, puis ouvre',
        () async {
      final player = _Player(3);
      inbox.attach(player);
      inbox.receive(_command(1, 'play', position: 60),
          key: 'b', shown: false, accountId: 'b');
      await pumpEventQueue();
      expect(player.log, ['stop']);
      expect(events, ['switch b', 'open 7 60']);
    });

    test('le reste viserait le lecteur de quelqu’un d’autre', () async {
      final player = _Player(3);
      inbox.attach(player);
      for (final action in ['pause', 'stop', 'seek', 'next_episode']) {
        inbox.receive(_command(events.length + 1, action),
            key: 'b', shown: false, accountId: 'b');
      }
      await pumpEventQueue();
      expect(player.log, isEmpty);
      expect(events, isEmpty);
    });

    test('un passage refusé n’ouvre rien', () async {
      switches = false;
      inbox.receive(_command(1, 'play'),
          key: 'b', shown: false, accountId: 'b');
      await pumpEventQueue();
      expect(events, ['switch b']);
    });
  });

  group('pendant un passage d’épisode', () {
    test('le dernier lecteur ouvert reçoit les ordres', () {
      final inbox =
          RemoteControlInbox(listeners: () => const [], openPlayer: (_, __) {});
      final first = _Player(7);
      final second = _Player(8);
      inbox.attach(first);
      inbox.attach(second);
      inbox.receive(_command(1, 'pause'));
      expect(first.log, isEmpty);
      expect(second.log, ['pause']);
      inbox.detach(second);
      inbox.detach(first);
      inbox.receive(_command(2, 'pause'));
      expect(second.log, ['pause']);
    });
  });

  testWidgets('la feuille envoie sur un appareil prêt, pas sur un fermé',
      (tester) async {
    final api = _Api([
      _device(1, 'Salon'),
      _device(2, 'Chambre', reachable: false),
    ]);
    SendToDeviceResult? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async => result = await showSendToDeviceSheet(context,
              api: api,
              mediaId: 7,
              position: () => const Duration(seconds: 42)),
          child: const Text('ouvrir'),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.text('Continuer sur…'), findsOneWidget);
    expect(find.text('En lecture ici'), findsOneWidget);
    expect(find.text('Prêt'), findsOneWidget);
    expect(find.text('Chambre'), findsNothing,
        reason: 'un appareil fermé est replié en bas');

    await tester.tap(find.text('1 appareil hors ligne'));
    await tester.pump();
    expect(find.text('Ouvrez Onyx sur cet appareil'), findsOneWidget);
    await tester.tap(find.text('Chambre'));
    await tester.pump();
    expect(api.sent, isEmpty);

    await tester.tap(find.text('Salon'));
    await tester.pumpAndSettle();
    expect(api.sent, ['1 play 7 42']);
    expect(result?.sent, isTrue);
    expect(result?.device.id, 1);
  });

  testWidgets('remplacer une lecture en cours se demande d’abord',
      (tester) async {
    final api = _Api([_device(1, 'Salon', playing: _dune)]);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showSendToDeviceSheet(context,
              api: api, mediaId: 9, resumeAt: const Duration(minutes: 3)),
          child: const Text('ouvrir'),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.text('Lire sur…'), findsOneWidget);

    await tester.tap(find.text('Depuis le début'));
    await tester.pump();
    await tester.tap(find.text('Salon'));
    await tester.pump();
    expect(api.sent, isEmpty, reason: 'Salon lit Dune : on demande');
    expect(find.text('Remplacer la lecture en cours sur cet appareil ?'),
        findsOneWidget);

    await tester.tap(find.text('Remplacer'));
    await tester.pumpAndSettle();
    expect(api.sent, ['1 play 9 0 début']);
  });

  group('les appareils d’un enfant', () {
    Future<void> open(WidgetTester tester, _Api api) async {
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showSendToDeviceSheet(context,
                api: api, mediaId: 9, resumeAt: const Duration(minutes: 3)),
            child: const Text('ouvrir'),
          ),
        ),
      ));
      await tester.tap(find.text('ouvrir'));
      await tester.pumpAndSettle();
    }

    testWidgets('se rangent sous son nom', (tester) async {
      await open(
          tester,
          _Api([
            _device(1, 'Salon'),
            _device(2, 'Tablette', ofLea: true),
            _device(3, 'Chambre', reachable: false, ofLea: true),
          ]));
      expect(find.text('ONYX OUVERT · 1'), findsOneWidget);
      expect(find.text('APPAREILS DE LÉA · 1'), findsOneWidget);
      expect(find.text('Reprend où en est Léa'), findsOneWidget,
          reason: '« Reprendre à 3:00 » est la place du parent');

      await tester.tap(find.text('1 appareil hors ligne'));
      await tester.pump();
      expect(find.text('Chambre · Léa'), findsOneWidget);

      await tester.tap(find.text('Depuis le début'));
      await tester.pump();
      expect(find.text('Reprend où en est Léa'), findsNothing);
    });

    testWidgets('un titre caché s’ajoute, puis se lance', (tester) async {
      final api = _Api([_device(2, 'Tablette', ofLea: true)])..hidden = true;
      await open(tester, api);
      expect(find.text('ONYX OUVERT · 0'), findsNothing);

      // La ligne tourne tant que la question est posée : pas de pumpAndSettle.
      Future<void> pick() async {
        await tester.tap(find.text('Tablette'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
      }

      await pick();
      expect(find.text('Ce titre est caché à Léa'), findsOneWidget);
      await tester.tap(find.text('Annuler'));
      await tester.pumpAndSettle();
      expect(api.added, isEmpty);
      expect(api.sent, isEmpty);
      expect(find.text('Lire sur…'), findsOneWidget,
          reason: 'la feuille reste, pour choisir un autre appareil');

      await pick();
      await tester.tap(find.text('Ajouter et lancer'));
      await tester.pumpAndSettle();
      expect(api.added, ['9 3 added']);
      expect(api.sent, ['2 play 9 0']);
      expect(find.text('Lire sur…'), findsNothing);
    });
  });

  testWidgets('la télécommande attend le média envoyé, puis le pilote',
      (tester) async {
    final api = _Api([_device(1, 'Salon')]);
    await tester.pumpWidget(MaterialApp(
      home: RemoteControlScreen(
        api: api,
        device: RemoteDevice.fromJson(_device(1, 'Salon')),
        expectedMediaId: 7,
      ),
    ));
    await tester.pump();
    expect(find.text('Lancement sur Salon…'), findsOneWidget);

    api.devices = [_device(1, 'Salon', playing: _dune)];
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('Dune'), findsOneWidget);

    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(api.sent.single, startsWith('1 pause 0 12'));
    expect(find.byTooltip('Lecture'), findsOneWidget,
        reason: 'l’écran suit le doigt sans attendre le serveur');

    // Démonte l'écran pour que sa minuterie s'arrête.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
