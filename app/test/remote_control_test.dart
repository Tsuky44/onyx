import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/models/remote_control.dart';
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
}) =>
    RemoteCommand.fromJson({
      'seq': seq,
      'action': action,
      'media_id': action == 'play' ? mediaId : 0,
      'position_seconds': position,
      'from': 'Pixel',
      if (action == 'play')
        'media': {'id': mediaId, 'type': 'movie', 'title': 'Dune'},
    });

class _Player implements RemoteControlledPlayer {
  _Player(this.mediaId);

  @override
  final int mediaId;
  final List<String> log = [];

  @override
  void applyPlaying(bool playing) => log.add(playing ? 'resume' : 'pause');

  @override
  void applySeek(Duration position) => log.add('seek ${position.inSeconds}');

  @override
  void stop() => log.add('stop');

  @override
  void openMedia(HomeMediaItem media, Duration? position) =>
      log.add('open ${media.media.id} ${position?.inSeconds}');
}

class _Api extends ApiClient {
  _Api(this.devices);

  List<Map<String, dynamic>> devices;
  final List<String> sent = [];

  @override
  Future<List<RemoteDevice>> listRemoteDevices() async =>
      devices.map(RemoteDevice.fromJson).toList();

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
    RemotePrompt? prompt,
    bool accept = false,
  }) async =>
      sent.add('$deviceId ${action.wire} $mediaId ${position.inSeconds}');
}

Map<String, dynamic> _device(
  int id,
  String name, {
  bool reachable = true,
  Map<String, dynamic>? playing,
}) =>
    {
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
        api: () => null,
        openPlayer: (media, position) =>
            opened.add('${media.media.id} ${position?.inSeconds}'),
      );
    });

    test('sans lecteur ouvert, « lire » en ouvre un', () {
      inbox.apply(_command(1, 'pause'));
      inbox.apply(_command(2, 'play', position: 90));
      inbox.apply(_command(3, 'play', mediaId: 8));
      expect(opened, ['7 90', '8 null'],
          reason: 'sans position, l’appareil reprend où en est le compte');
    });

    test('le lecteur ouvert reçoit les ordres', () {
      final player = _Player(7);
      inbox.attach(player);
      inbox.apply(_command(1, 'pause'));
      inbox.apply(_command(2, 'seek', position: 300));
      inbox.apply(_command(3, 'play', position: 400));
      inbox.apply(_command(4, 'play', mediaId: 9));
      inbox.apply(_command(5, 'stop'));
      expect(player.log,
          ['pause', 'seek 300', 'seek 400', 'resume', 'open 9 null', 'stop']);
      expect(opened, isEmpty);
    });

    test('un ordre redonné ne s’exécute pas deux fois', () {
      final player = _Player(7);
      inbox.attach(player);
      inbox.apply(_command(5, 'pause'));
      inbox.apply(_command(5, 'pause'));
      inbox.apply(_command(4, 'stop'));
      expect(player.log, ['pause']);
    });

    test('un ordre inconnu d’un serveur plus récent est ignoré', () {
      final player = _Player(7);
      inbox.attach(player);
      inbox.apply(_command(1, 'volume'));
      expect(player.log, isEmpty);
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
    expect(find.text('Prêt'), findsOneWidget);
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
