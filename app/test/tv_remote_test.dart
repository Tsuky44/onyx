import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/media_details.dart';
import 'package:onyx/models/remote_control.dart';
import 'package:onyx/models/remote_state.dart';
import 'package:onyx/models/server_capabilities.dart';
import 'package:onyx/screens/remote/remote_control_screen.dart';
import 'package:onyx/screens/remote/tv_remote_panels.dart';
import 'package:onyx/screens/remote/tv_remote_screen.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/remote_session.dart';
import 'package:onyx/widgets/global/detail_actions.dart';
import 'package:onyx/widgets/global/remote_device_info.dart';
import 'package:onyx/widgets/global/remote_mini_player.dart';

/// Le mini-lecteur et la télécommande de la télé pilotée
/// (docs/telecommande-telephone.md, 5.4 à 5.6).

const _salon = RemoteDevice(
    id: 4, name: 'Salon', client: 'Android TV 1.4.2', reachable: true);

const _episode = RemoteMediaInfo(
  id: 31,
  title: 'Le Départ',
  showTitle: 'Shōgun',
  season: 1,
  episode: 2,
);

RemotePlayerState _state({
  RemotePlayerPhase playback = RemotePlayerPhase.playing,
  RemoteMediaInfo? media = _episode,
  bool skipIntro = false,
  RemoteEpisodeRef? next,
  RemotePrompt? prompt,
  int promptSeconds = 0,
}) =>
    RemotePlayerState(
      playback: playback,
      media: media,
      position: const Duration(minutes: 10),
      duration: const Duration(minutes: 50),
      rate: playback == RemotePlayerPhase.playing ? 1 : 0,
      skipIntro: skipIntro,
      nextEpisode: next,
      audio: const [
        RemoteTrack(id: 'a0', label: 'Japonais', selected: true),
        RemoteTrack(id: 'a1', label: 'Français'),
      ],
      subtitles: const [RemoteTrack(id: 's0', label: 'Français')],
      prompt: prompt,
      promptSeconds: promptSeconds,
      settings: const [
        RemoteSetting(key: RemoteSettingKey.quality, choices: [
          RemoteTrack(
              id: 'auto', label: 'Auto', detail: '1080p', selected: true),
          RemoteTrack(id: '720p', label: '720p'),
        ]),
        RemoteSetting(key: RemoteSettingKey.speed, choices: [
          RemoteTrack(id: '1', label: 'Normale', selected: true),
          RemoteTrack(id: '1.5', label: '1.5×'),
        ]),
      ],
    );

class _Memory implements RemoteSessionMemory {
  @override
  Future<int?> read(String account) async => null;

  @override
  Future<void> write(String account, int? deviceId) async {}
}

class _Api extends ApiClient {
  _Api(this.first);

  final RemotePlayerState first;
  final List<String> sent = [];
  bool _answered = false;

  @override
  Future<ServerCapabilities?> remoteCapabilities() async =>
      ServerCapabilities(capabilities: {
        ServerCapabilities.remoteControl,
        ServerCapabilities.remoteState,
      });

  @override
  Future<RemoteStateUpdate> waitRemoteDeviceState(
    int deviceId, {
    int? since,
    CancelToken? cancelToken,
  }) async {
    if (!_answered) {
      _answered = true;
      return RemoteStateUpdate(
          version: 1,
          reachable: true,
          otherProfile: false,
          age: Duration.zero,
          state: first);
    }
    // Ensuite, comme le serveur, rien jusqu'au prochain changement.
    final cancelled = Completer<RemoteStateUpdate>();
    unawaited(cancelToken?.whenCancel.then((_) => cancelled.completeError(
        DioException(
            requestOptions: RequestOptions(path: '/'),
            type: DioExceptionType.cancel))));
    return cancelled.future;
  }

  /// Pas de fiche : la télécommande garde l'affiche.
  @override
  Future<MediaDetails> getMediaDetails(int mediaId) async =>
      throw StateError('pas de fiche dans ce test');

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
    sent.add([
      action.wire,
      if (delta != Duration.zero) '${delta.inSeconds}',
      if (action == RemoteAction.setAudio || action == RemoteAction.setSubtitle)
        '"$track"',
      if (setting != null) '${setting.wire} $track',
      if (prompt != null) '${prompt.wire} $accept',
    ].join(' '));
  }
}

void main() {
  late _Api api;
  late RemoteSession session;

  Future<void> connect(WidgetTester tester, RemotePlayerState state) async {
    api = _Api(state);
    session = RemoteSession(
        api: () async => api, account: () => 'moi', memory: _Memory());
    session.accountChanged();
    await session.connect(_salon);
    await tester.pump();
  }

  /// Démonte les écrans (et leurs minuteries) puis lâche la session.
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
    RemoteSession.instance = null;
  }

  Future<void> openRemote(WidgetTester tester) async {
    await tester
        .pumpWidget(MaterialApp(home: TvRemoteScreen(session: session)));
    await tester.pump();
  }

  testWidgets('le mini-lecteur ne paraît que quand la télé lit un titre',
      (tester) async {
    expect(RemoteMiniPlayer.showsFor(null), isFalse);
    await connect(
        tester, _state(playback: RemotePlayerPhase.idle, media: null));
    expect(RemoteMiniPlayer.showsFor(session), isFalse);
    await finish(tester);

    await connect(tester, _state());
    expect(RemoteMiniPlayer.showsFor(session), isTrue);
    final visibility = RemoteMiniPlayerVisibility(session);
    expect(visibility.value, isTrue);
    session.disconnect();
    expect(visibility.value, isFalse, reason: 'déconnecté, il s’en va');
    visibility.dispose();
    await finish(tester);
  });

  testWidgets('le mini-lecteur dit quoi et où, et met en pause',
      (tester) async {
    await connect(tester, _state());
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: RemoteMiniPlayer(session: session)),
    ));
    expect(find.text('Shōgun'), findsOneWidget);
    expect(find.text('Salon · S1 · É2 · Le Départ'), findsOneWidget);
    await tester.tap(find.byTooltip('Pause'));
    await tester.pump();
    expect(api.sent, ['pause']);
    expect(find.byTooltip('Lecture'), findsOneWidget,
        reason: 'la pause se voit avant la confirmation de la télé');
    await finish(tester);
  });

  testWidgets('la télécommande montre l’épisode et envoie ±10 s',
      (tester) async {
    await connect(tester, _state());
    await openRemote(tester);
    expect(find.text('Shōgun'), findsOneWidget);
    expect(find.text('S1 · É2 · Le Départ'), findsOneWidget);
    expect(find.text('Passer l’intro'), findsNothing);
    final next = tester.widget<IconButton>(find.ancestor(
        of: find.byIcon(Icons.skip_next_rounded),
        matching: find.byType(IconButton)));
    expect(next.onPressed, isNull, reason: 'pas d’épisode suivant annoncé');

    await tester.tap(find.byTooltip('Avancer de 10 secondes'));
    await tester.tap(find.byTooltip('Reculer de 10 secondes'));
    await tester.pump();
    expect(api.sent, ['seek_by 10', 'seek_by -10']);
    await finish(tester);
  });

  testWidgets('« Passer l’intro » et l’épisode suivant, quand la télé les a',
      (tester) async {
    await connect(
        tester,
        _state(
            skipIntro: true,
            next: const RemoteEpisodeRef(id: 32, title: 'Le Retour')));
    await openRemote(tester);
    await tester.tap(find.text('Passer l’intro'));
    await tester.tap(find.byTooltip('Épisode suivant'));
    await tester.pump();
    expect(api.sent, ['skip_intro', 'next_episode']);
    await finish(tester);
  });

  testWidgets('la question de la télé se répond d’ici', (tester) async {
    await connect(
        tester,
        _state(
            prompt: RemotePrompt.nextUp,
            promptSeconds: 8,
            next: const RemoteEpisodeRef(id: 32, title: 'Le Retour')));
    await openRemote(tester);
    expect(find.text('Épisode suivant · Le Retour'), findsOneWidget);
    expect(find.text('Lecture dans 8 s'), findsOneWidget);
    await tester.tap(find.text('Lancer'));
    await tester.pump();
    expect(api.sent, ['answer next_up true']);
    await finish(tester);
  });

  testWidgets('le compte à rebours de la question avance', (tester) async {
    var now = DateTime(2026, 12, 3, 21);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TvRemotePromptCard(
          prompt: RemotePrompt.nextUp,
          seconds: 8,
          onAnswer: (_) {},
          now: () => now,
        ),
      ),
    ));
    now = now.add(const Duration(seconds: 3));
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TvRemotePromptCard(
          prompt: RemotePrompt.nextUp,
          seconds: 8,
          onAnswer: (_) {},
          now: () => now,
        ),
      ),
    ));
    expect(find.text('Lecture dans 5 s'), findsOneWidget);
  });

  Future<void> openSettings(WidgetTester tester) async {
    await tester.ensureVisible(find.text('Paramètres'));
    await tester.tap(find.text('Paramètres'));
    await tester.pumpAndSettle();
  }

  testWidgets('la qualité de la télé se change d’ici, cochée tout de suite',
      (tester) async {
    await connect(tester, _state());
    await openRemote(tester);
    await openSettings(tester);
    await tester.ensureVisible(find.text('720p'));
    await tester.tap(find.text('720p'));
    await tester.pump();
    expect(api.sent, ['set_setting quality 720p']);
    final chosen = session.state!.setting(RemoteSettingKey.quality)!.selected;
    expect(chosen?.id, '720p',
        reason: 'le choix se voit avant la confirmation de la télé');
    await finish(tester);
  });

  testWidgets('les autres réglages s’ouvrent en liste', (tester) async {
    await connect(tester, _state());
    await openRemote(tester);
    await openSettings(tester);
    await tester.ensureVisible(find.text('Vitesse de lecture'));
    await tester.tap(find.text('Vitesse de lecture'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('1.5×'));
    await tester.pumpAndSettle();
    expect(api.sent, ['set_setting speed 1.5']);
    expect(find.text('Normale'), findsNothing,
        reason: 'la feuille se ferme, et la ligne dit déjà le nouveau choix');
    expect(find.text('1.5×'), findsOneWidget);
    await finish(tester);
  });

  testWidgets('les sous-titres se coupent depuis les paramètres',
      (tester) async {
    await connect(tester, _state());
    await openRemote(tester);
    await openSettings(tester);
    await tester.ensureVisible(find.text('Sous-titres'));
    await tester.tap(find.text('Sous-titres'));
    await tester.pumpAndSettle();
    // La ligne dit déjà « Désactivés » : le dernier est celui de la feuille.
    await tester.tap(find.text('Désactivés').last);
    await tester.pumpAndSettle();
    expect(api.sent, ['set_subtitle ""']);
    await finish(tester);
  });

  testWidgets('arrêter la lecture ferme la télécommande', (tester) async {
    await connect(tester, _state());
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () =>
              openTvRemote(Navigator.of(context), session: session),
          child: const Text('ouvrir'),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.byType(TvRemoteScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Plus d’options'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arrêter la lecture'));
    await tester.pumpAndSettle();
    expect(api.sent, ['stop']);
    expect(find.byType(TvRemoteScreen), findsNothing);
    await finish(tester);
  });

  testWidgets('la télé pilotée ouvre la télécommande complète', (tester) async {
    await connect(tester, _state());
    RemoteSession.instance = session;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => openRemoteControl(Navigator.of(context),
              api: api, device: _salon),
          child: const Text('ouvrir'),
        ),
      ),
    ));
    await tester.tap(find.text('ouvrir'));
    await tester.pumpAndSettle();
    expect(find.byType(TvRemoteScreen), findsOneWidget);
    expect(find.byType(RemoteControlScreen), findsNothing);
    await finish(tester);
  });

  testWidgets('envoyer sur un appareil le connecte, comme le piloter',
      (tester) async {
    api = _Api(_state());
    session = RemoteSession(
        api: () async => api, account: () => 'moi', memory: _Memory());
    session.accountChanged();
    RemoteSession.instance = session;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => connectAndOpenRemoteControl(Navigator.of(context),
              api: api, device: _salon, expectedMediaId: 31),
          child: const Text('envoyer'),
        ),
      ),
    ));
    expect(session.isConnected, isFalse);
    await tester.tap(find.text('envoyer'));
    await tester.pumpAndSettle();
    expect(session.device?.id, _salon.id);
    expect(find.byType(TvRemoteScreen), findsOneWidget);
    expect(find.byType(RemoteControlScreen), findsNothing);
    await finish(tester);
  });

  testWidgets('connecté, le bouton de la fiche dit où la lecture part',
      (tester) async {
    await connect(tester, _state());
    RemoteSession.instance = session;
    Widget actions({bool followsTv = true}) => MaterialApp(
          home: Scaffold(
            body: DetailActions(
              playLabel: 'Lecture',
              onPlay: () {},
              followsTv: followsTv,
            ),
          ),
        );
    await tester.pumpWidget(actions());
    expect(find.text('Lecture · Salon'), findsOneWidget);
    await tester.pumpWidget(actions(followsTv: false));
    expect(find.text('Lecture'), findsOneWidget,
        reason: 'un lien partagé se lit toujours ici');
    await finish(tester);
  });

  test('les lignes d’un titre lu', () {
    expect(remoteMediaHeadline(_episode), 'Shōgun');
    expect(remoteMediaDetail(_episode), 'S1 · É2 · Le Départ');
    const movie = RemoteMediaInfo(id: 7, title: 'Dune');
    expect(remoteMediaHeadline(movie), 'Dune');
    expect(remoteMediaDetail(movie), isNull);
  });
}
