import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/player/hooks/use_episode_navigation.dart';
import 'package:onyx/screens/player/widgets/next_episode_layout.dart';
import 'package:onyx/screens/player/widgets/next_episode_page.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/theme/focus_fill.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tv_nav_harness.dart';

/// La page de l'épisode suivant, au générique, « face à face » : le générique
/// dans sa vignette, l'image de l'épisode qui vient en face, le compte à
/// rebours du lecteur dans l'anneau de son disque sans que la page le tienne
/// elle-même, et « Plus tard » qui la range pour de bon.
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
    NextEpisodeLayout? layout,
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
                layout: layout ?? NextEpisodeLayout(const Size(1280, 720)),
                nextEpisode: episode ?? next(),
                showTitle: 'Phare Nord',
                currentLabel: 'S1 E3 Le Gardien',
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
      'en 16:9, la vignette et le texte à gauche, la grande image et les '
      'boutons à droite', (tester) async {
    setScreen(tester, const Size(1280, 720));
    final layout = NextEpisodeLayout(const Size(1280, 720));
    await tester.pumpWidget(MaterialApp(home: page(layout: layout)));
    await tester.pump();

    // Sans logo, le nom de la série à sa place.
    expect(find.text('Phare Nord'), findsOneWidget);
    expect(find.text('ÉPISODE SUIVANT · S1 E4 · 51 MIN'), findsOneWidget);
    expect(find.text('L’Île absente'), findsOneWidget);
    expect(find.text('Une tempête coupe l’île du continent.'), findsOneWidget);

    // Le nom de l'épisode qui finit est écrit au pied de sa vignette.
    expect(
      layout.video
          .contains(tester.getCenter(find.text('En cours · S1 E3 Le Gardien'))),
      isTrue,
    );
    final title = tester.getRect(find.text('L’Île absente'));
    expect(title.left, closeTo(layout.video.left, 0.5));
    expect(title.top, greaterThan(layout.video.bottom));
    final play =
        tester.getRect(find.byKey(const ValueKey('next-episode-play')));
    expect(play.top, greaterThan(layout.image.bottom));
    expect(play.left, closeTo(layout.image.left, 0.5));
    expect(play.height, closeTo(60, 0.5));
    final later =
        tester.getRect(find.byKey(const ValueKey('next-episode-later')));
    expect(later.right, closeTo(layout.image.right, 0.5));
    expect(play.width, closeTo(later.width * 2, 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'en 5:4, les deux images en haut, le texte et les boutons dessous, dans '
      'leurs colonnes', (tester) async {
    setScreen(tester, const Size(1200, 970));
    final layout = NextEpisodeLayout(const Size(1200, 970));
    await tester.pumpWidget(MaterialApp(home: page(layout: layout)));
    await tester.pump();

    // Le libellé passe au-dessus de la vignette, en capitales.
    final label =
        tester.getRect(find.text('EN COURS · S1 E3 LE GARDIEN'));
    expect(label.bottom, lessThan(layout.video.top));
    final title = tester.getRect(find.text('L’Île absente'));
    expect(title.top, greaterThan(layout.image.bottom));
    expect(title.left, closeTo(56, 0.5));
    final play =
        tester.getRect(find.byKey(const ValueKey('next-episode-play')));
    expect(play.left, closeTo(layout.video.left, 0.5));
    expect(play.right, closeTo(layout.video.right, 0.5));
    final later =
        tester.getRect(find.byKey(const ValueKey('next-episode-later')));
    expect(later.left, closeTo(layout.image.left, 0.5));
    expect(tester.takeException(), isNull);
  });

  // La fenêtre de l'essai : titre de 115, boutons de 141, nom de la série
  // de 17.
  testWidgets(
      'à 1918 × 1550, le titre et les boutons ne s’emballent pas, et le nom de '
      'la série suit le logo', (tester) async {
    const size = Size(1918, 1550);
    setScreen(tester, size);
    final layout = NextEpisodeLayout(size);
    await tester.pumpWidget(MaterialApp(home: page(layout: layout)));
    await tester.pump();

    double sizeOf(Finder text) => tester.widget<Text>(text).style!.fontSize!;
    expect(sizeOf(find.byKey(const ValueKey('next-episode-title'))),
        closeTo(69.6, 0.1));
    expect(sizeOf(find.byKey(const ValueKey('next-episode-overview'))),
        closeTo(21.6, 0.1));
    expect(sizeOf(find.byKey(const ValueKey('next-episode-show'))),
        closeTo(layout.logo.height * 0.46, 0.01));
    expect(sizeOf(find.byKey(const ValueKey('next-episode-show'))),
        greaterThan(40));
    expect(sizeOf(find.text('Lire dans 5 s')), closeTo(24, 0.1));
    for (final key in ['next-episode-play', 'next-episode-later']) {
      expect(tester.getSize(find.byKey(ValueKey(key))).height,
          closeTo(72, 0.5));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('toucher la grande image lance l’épisode', (tester) async {
    setScreen(tester, const Size(1280, 720));
    var played = 0;
    var later = 0;
    final layout = NextEpisodeLayout(const Size(1280, 720));
    await tester.pumpWidget(MaterialApp(
      home: page(
        layout: layout,
        onPlayNext: () => played++,
        onLater: () => later++,
      ),
    ));
    await tester.pump();

    await tester.tapAt(layout.image.center);
    expect((played, later), (1, 0));
    // La page arrête tout ce qui n'est pas une cible : un toucher sur son
    // fond n'atteint pas le film dessous.
    await tester.tapAt(const Offset(1270, 10));
    expect((played, later), (1, 0));
  });

  testWidgets('un lecteur d’écran n’entend qu’un « Lire »', (tester) async {
    setScreen(tester, const Size(1280, 720));
    await tester.pumpWidget(MaterialApp(home: page()));
    await tester.pump();
    final image = tester.widget<GestureDetector>(
        find.byKey(const ValueKey('next-episode-image')));
    expect(image.excludeFromSemantics, isTrue);
    expect(ring('Lecture dans 5 s'), findsOneWidget);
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

  // Le titre et le résumé les plus longs, et le texte du système agrandi.
  for (final size in const [
    Size(1918, 1550),
    Size(1280, 1024),
    Size(1024, 768),
    Size(800, 600),
    Size(1280, 800),
    Size(1920, 1080),
    Size(1280, 720),
    Size(960, 540),
    Size(2560, 1080),
    Size(740, 360),
    Size(640, 360),
    Size(568, 320),
  ]) {
    for (final textScale in const [1.0, 1.6]) {
      testWidgets(
          'à ${size.width.round()} × ${size.height.round()}, texte à '
          '$textScale : le plus long tient dans sa place', (tester) async {
        setScreen(tester, size);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(
            tester.platformDispatcher.clearTextScaleFactorTestValue);
        final layout = NextEpisodeLayout(
          size,
          textScaler: TextScaler.linear(textScale),
        );
        await tester.pumpWidget(MaterialApp(
          home: page(layout: layout, episode: next(words: 60)),
        ));
        await tester.pump();

        expect(tester.takeException(), isNull);
        final text =
            tester.getRect(find.byKey(const ValueKey('next-episode-text')));
        expect(text.left, closeTo(layout.text.left, 0.5));
        expect(text.right, lessThanOrEqualTo(layout.text.right + 0.5));
        expect(text.height, lessThanOrEqualTo(layout.text.height + 1));
        final label = find.byKey(const ValueKey('next-episode-current'));
        expect(
          (layout.videoLabel ?? layout.video)
              .inflate(0.5)
              .contains(tester.getCenter(label)),
          isTrue,
        );
      });
    }
  }

  testWidgets('elle garde sa forme sur un téléphone tenu en largeur',
      (tester) async {
    const size = Size(740, 360);
    setScreen(tester, size);
    final layout = NextEpisodeLayout(
      size,
      chrome: const OnyxChromeMetrics.handheld(),
    );
    await tester.pumpWidget(MaterialApp(home: page(layout: layout)));
    await tester.pump();

    expect(tester.takeException(), isNull);
    final later =
        tester.getRect(find.byKey(const ValueKey('next-episode-later')));
    expect(later.right, lessThanOrEqualTo(740));
    expect(later.bottom, lessThanOrEqualTo(360));
    expect(later.height, greaterThanOrEqualTo(48));
  });

  group('sur un téléviseur', () {
    TvNavHarness.forEachEngine((engine) {
      testWidgets(
          'la télécommande arrive sur « Lire », seule commande blanche, et '
          'droite mène à « Plus tard »', (tester) async {
        var later = 0;
        final nav = await TvNavHarness.pump(
          tester,
          page(
            layout: NextEpisodeLayout(
              const Size(1920, 1080),
              chrome: const OnyxChromeMetrics.tv(),
              backButton: false,
            ),
            onLater: () => later++,
          ),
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

        // La vignette et l'image ne sont pas des cibles : Haut et Bas restent
        // sur « Lire ».
        await nav.press(TraversalDirection.up);
        await nav.press(TraversalDirection.down);
        await tester.pumpAndSettle();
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

      // 8 s, et l'épisode part à 0, pas à 1 : le zéro reste un instant.
      await tester.pump(const Duration(seconds: 7));
      expect(nav.outroCountdownSeconds, 1);
      await tester.pump(const Duration(seconds: 1));
      expect(nav.outroCountdownSeconds, 0);
      expect(played, 0);
      await tester.pump(EpisodeNavigationController.nextEpisodeZeroBeat);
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
