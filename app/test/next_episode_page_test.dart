import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/player/hooks/use_episode_navigation.dart';
import 'package:onyx/screens/player/widgets/next_episode_layout.dart';
import 'package:onyx/screens/player/widgets/next_episode_page.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/theme/focus_fill.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tv_nav_harness.dart';

/// La page de l'épisode suivant, au générique : l'épisode qui vient en plein
/// cadre, le générique en vignette en haut à droite, le compte à rebours du
/// lecteur dans l'anneau de « Lire » sans que la page le tienne elle-même, et
/// « Plus tard » qui la range pour de bon.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  /// [words] allonge le titre et le résumé, pour ce qui dépend de leur place.
  HomeMediaItem next({int words = 0}) => HomeMediaItem(
        media: Media(
          id: 44,
          type: MediaType.episode,
          title: 'L’Île absente${' encore' * words}',
          duration: 3060,
          seasonNumber: 1,
          episodeNumber: 4,
          isAvailable: true,
          overview: 'Une tempête coupe l’île du continent.${' Encore.' * words}',
          createdAt: DateTime(2026),
        ),
        currentPositionSeconds: 0,
        duration: 3060,
        isFinished: false,
        showId: 7,
        showTitle: 'Phare Nord',
      );

  Widget page({
    int? countdown = 5,
    bool frozen = false,
    HomeMediaItem? episode,
    VoidCallback? onPlayNext,
    VoidCallback? onLater,
  }) =>
      Provider<ApiClient>.value(
        value: ApiClient(),
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            children: [
              NextEpisodePage(
                nextEpisode: episode ?? next(),
                currentLabel: 'S1, E3 · Le Gardien',
                countdownSeconds: countdown,
                frozen: frozen,
                onPlayNext: onPlayNext ?? () {},
                onLater: onLater ?? () {},
              ),
            ],
          ),
        ),
      );

  /// L'anneau du compte à rebours, par ce qu'il annonce.
  Finder ring(String label) => find.byWidgetPredicate((widget) =>
      widget is Semantics && (widget.properties.label ?? '').startsWith(label));

  void setScreen(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  testWidgets(
      'elle nomme l’épisode qui vient en bas à gauche, le générique rangé en '
      'vignette en haut à droite', (tester) async {
    setScreen(tester, const Size(1280, 720));
    await tester.pumpWidget(MaterialApp(home: page()));
    await tester.pump();

    expect(find.text('ÉPISODE SUIVANT'), findsOneWidget);
    expect(find.text('L’Île absente'), findsOneWidget);
    expect(find.text('Phare Nord · S01E04 · 51min'), findsOneWidget);
    expect(find.text('S1, E3 · Le Gardien'), findsOneWidget);
    expect(find.text('Une tempête coupe l’île du continent.'), findsOneWidget);

    final video = const NextEpisodeLayout(Size(1280, 720)).videoFrame;
    // La vignette : un tiers de la largeur en 16:9, à 64 du bord droit et 56
    // du haut.
    expect(video.width, closeTo(422.4, 0.5));
    expect(video.height, closeTo(237.6, 0.5));
    expect(video.right, closeTo(1216, 0.5));
    expect(video.top, closeTo(56, 0.5));
    final title = tester.getRect(find.text('L’Île absente'));
    expect(title.left, closeTo(80, 0.5));
    expect(title.top, greaterThan(video.bottom));
    // Le nom de l'épisode qui finit est écrit au pied de sa vignette.
    expect(video.contains(tester.getCenter(find.text('S1, E3 · Le Gardien'))),
        isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      '« Lire » porte les secondes du lecteur ; gelé, il ne dit plus que '
      '« Lire »', (tester) async {
    setScreen(tester, const Size(1280, 720));
    await tester.pumpWidget(MaterialApp(home: page(countdown: 3)));
    await tester.pump();
    expect(find.text('Lire dans 3 s'), findsOneWidget);
    expect(ring('Lecture dans 3 s'), findsOneWidget);

    await tester
        .pumpWidget(MaterialApp(home: page(countdown: 3, frozen: true)));
    await tester.pump();
    expect(find.text('Lire dans 3 s'), findsNothing);
    expect(find.text('Lire'), findsOneWidget);
    expect(ring('Lecture automatique en pause'), findsOneWidget);
  });

  testWidgets(
      'sans compte à rebours (la minuterie s’arrête après cet épisode), pas '
      'd’anneau, mais toujours les deux réponses', (tester) async {
    setScreen(tester, const Size(1280, 720));
    await tester.pumpWidget(MaterialApp(home: page(countdown: null)));
    await tester.pump();

    expect(ring('Lecture'), findsNothing);
    expect(find.text('Lire'), findsOneWidget);
    expect(find.text('Plus tard'), findsOneWidget);
  });

  testWidgets('« Lire » enchaîne, « Plus tard » range', (tester) async {
    setScreen(tester, const Size(1280, 720));
    var played = 0;
    var later = 0;
    await tester.pumpWidget(MaterialApp(
      home: page(onPlayNext: () => played++, onLater: () => later++),
    ));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('next-episode-play')));
    await tester.tap(find.text('Plus tard'));
    expect((played, later), (1, 1));
  });

  // Le titre et le résumé les plus longs : c'est la place que la géométrie
  // réserve au texte, et la vignette s'en écarte.
  for (final size in const [
    Size(1280, 1024),
    Size(1024, 768),
    Size(1280, 720),
    Size(960, 540),
    Size(2560, 1080),
    Size(740, 360),
  ]) {
    testWidgets(
        'à ${size.width.round()} × ${size.height.round()}, le texte le plus '
        'long tient dans sa place et ne touche pas la vignette',
        (tester) async {
      setScreen(tester, size);
      await tester.pumpWidget(MaterialApp(
        home: page(countdown: null, episode: next(words: 60)),
      ));
      await tester.pump();

      final layout = NextEpisodeLayout(size);
      final text =
          tester.getRect(find.byKey(const ValueKey('next-episode-text')));
      expect(text.left, closeTo(layout.textLeft, 0.5));
      expect(text.bottom, closeTo(size.height - layout.textBottom, 0.5));
      expect(text.top, greaterThanOrEqualTo(layout.textBlock.top - 0.5));
      expect(text.overlaps(layout.videoFrame), isFalse);
      // Le nom de l'épisode qui finit reste au pied de sa vignette, et donc
      // le trou du fond avec elle.
      expect(
        layout.videoFrame
            .contains(tester.getCenter(find.text('S1, E3 · Le Gardien'))),
        isTrue,
      );
    });
  }

  testWidgets('elle garde sa forme sur un téléphone tenu en largeur',
      (tester) async {
    setScreen(tester, const Size(740, 360));
    await tester.pumpWidget(MaterialApp(home: page()));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final later = tester.getRect(find.text('Plus tard'));
    expect(later.right, lessThanOrEqualTo(740));
    expect(later.bottom, lessThanOrEqualTo(360));
  });

  group('sur un téléviseur', () {
    TvNavHarness.forEachEngine((engine) {
      testWidgets(
          'la télécommande arrive sur « Lire », seule commande blanche, et '
          'droite mène à « Plus tard »', (tester) async {
        var later = 0;
        final nav = await TvNavHarness.pump(
          tester,
          page(onLater: () => later++),
          engine: engine,
        );
        await tester.pumpAndSettle();

        final lit = find.byWidgetPredicate((widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color == FocusFill.fill);
        expect(lit, findsOneWidget);
        expect(find.descendant(of: lit, matching: find.text('Lire dans 5 s')),
            findsOneWidget);

        await nav.press(TraversalDirection.right);
        await tester.pumpAndSettle();
        await nav.select();
        expect(later, 1);
      });
    });
  });

  group('« Plus tard »', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    EpisodeNavigationController controller({VoidCallback? onAutoPlay}) =>
        EpisodeNavigationController(
          apiClient: ApiClient(),
          episodeId: 1,
          initialTimestamps: EpisodeTimestamps(
            introStart: 0,
            introEnd: 0,
            outroStart: 2900,
            outroEnd: 3000,
          ),
          onAutoPlay: onAutoPlay,
        )..nextEpisode = next();

    testWidgets('la page arrive au générique, avec son compte à rebours',
        (tester) async {
      var played = 0;
      final nav = controller(onAutoPlay: () => played++);
      addTearDown(nav.dispose);

      nav.checkPosition(100, mediaDurationSeconds: 3000);
      expect(nav.showNextEpisodePage, isFalse);

      nav.checkPosition(2910, mediaDurationSeconds: 3000);
      expect(nav.showNextEpisodePage, isTrue);
      expect(nav.outroAutoPlayActive, isTrue);
      expect(nav.outroCountdownSeconds,
          EpisodeNavigationController.nextEpisodeCountdownSeconds);

      // 13 s, pas 5 : le temps de lire le résumé et d'atteindre « Plus tard ».
      await tester.pump(const Duration(seconds: 12));
      expect(played, 0);
      await tester.pump(const Duration(seconds: 1));
      expect(played, 1);
    });

    testWidgets(
        'elle se range pour de bon : la position suivante, toujours au '
        'générique, ne la relève pas et n’enchaîne rien', (tester) async {
      var played = 0;
      final nav = controller(onAutoPlay: () => played++);
      addTearDown(nav.dispose);
      nav.checkPosition(2910, mediaDurationSeconds: 3000);

      nav.deferNextEpisode();
      expect(nav.showNextEpisodePage, isFalse);
      expect(nav.outroAutoPlayActive, isFalse);

      for (final second in [2911, 2912, 2950]) {
        nav.checkPosition(second, mediaDurationSeconds: 3000);
      }
      await tester.pump(const Duration(seconds: 10));

      expect(nav.showNextEpisodePage, isFalse);
      expect(played, 0);
      // Le bouton « Épisode suivant » du chrome, lui, reste.
      expect(nav.nextEpisode, isNotNull);
    });
  });
}
