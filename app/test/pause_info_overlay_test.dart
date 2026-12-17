import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/player/pause_info_content.dart';
import 'package:onyx/screens/player/playback/native_video_framing.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/screens/player/widgets/pause_clock.dart';
import 'package:onyx/screens/player/widgets/pause_info_overlay.dart';
import 'package:onyx/screens/player/widgets/pause_info_veil.dart';
import 'package:onyx/widgets/global/app_network_image.dart';

/// L'écran de pause monté : ce qu'il montre, où, et ce qu'il ne fait pas (pas
/// un geste pris, pas un réveil hors de l'image). Sa géométrie, écran par
/// écran, est dans `pause_info_layout_test.dart`.
void main() {
  const episode = PauseInfoContent(
    isEpisode: true,
    title: 'Marée basse',
    showTitle: 'Les Veilleurs',
    episodeLine: 'Saison 2 · Épisode 4',
    meta: ['52min', 'Drame'],
    rating: 7.7,
    overview: 'Un résumé.',
    remaining: '31min restantes',
    endClock: '22:47',
    progress: 0.41,
    chapterMarks: [0, 0.12, 0.27, 0.58, 0.79],
    nextEpisodeTitle: 'Le Phare',
    nextEpisodeMeta: 'S02E05 · 47min',
  );
  const film = PauseInfoContent(
    isEpisode: false,
    title: 'Le Dernier Phare',
    meta: ['2024', 'Drame', '2h 7min'],
    rating: 7.8,
    tagline: 'Une accroche.',
    overview: 'Un résumé assez long pour remplir plusieurs lignes. '
        'Un résumé assez long pour remplir plusieurs lignes. '
        'Un résumé assez long pour remplir plusieurs lignes.',
    director: 'Claire Varenne',
    cast: 'Inès Morel, Thomas Ardent',
    remaining: '1h 12min restantes',
    endClock: '23:41',
    progress: 0.43,
  );

  Finder key(String name) => find.byKey(ValueKey('pause-info-$name'));

  Rect pictureOf(Size window, double aspect) =>
      NativeVideoFraming.pictureRect(BoxFit.contain, aspect, window);

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 720),
    double aspect = 16 / 9,
    PauseInfoContent content = episode,
    DateTime Function()? clock,
    bool visible = true,
    bool isTv = true,
    TextScaler textScaler = TextScaler.noScaling,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: textScaler),
          child: Material(
            type: MaterialType.transparency,
            child: PauseInfoOverlay(
              content: content,
              visible: visible,
              isTv: isTv,
              pictureIn: (window) => pictureOf(window, aspect),
              clock: clock ?? () => DateTime(2026, 12, 1, 22, 16, 30),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  PauseClock clockOf(WidgetTester tester) =>
      tester.widget<PauseClock>(key('clock'));

  testWidgets('l’écran d’un film tient et ne prend aucun geste',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var tapped = 0;
    await tester.pumpWidget(MaterialApp(
      home: Stack(children: [
        Positioned.fill(
          child: GestureDetector(onTap: () => tapped++),
        ),
        Positioned.fill(
          child: PauseInfoOverlay(
            content: film,
            visible: true,
            isTv: true,
            pictureIn: (window) => Offset.zero & window,
          ),
        ),
      ]),
    ));
    await tester.pump(const Duration(seconds: 1));

    expect(tester.takeException(), isNull);
    // Sans logo, le nom du film s'écrit à sa place.
    expect(find.text('Le Dernier Phare'), findsOneWidget);
    expect(find.text('« Une accroche. »'), findsOneWidget);
    expect(find.text('OK'), findsOneWidget);
    // Un clic traverse jusqu'à l'image, qui relance la lecture.
    await tester.tapAt(const Offset(640, 360));
    expect(tapped, 1);
  });

  testWidgets(
      'à gauche, sur la même marge : l’heure en haut ; en bas la série, '
      'l’épisode, son titre, la ligne de dates, le résumé', (tester) async {
    await pump(tester);

    final rects = [
      tester.getRect(key('clock')),
      tester.getRect(key('mark-name')),
      tester.getRect(key('eyebrow')),
      tester.getRect(key('title')),
      tester.getRect(find.text('52min  ·  Drame')),
      tester.getRect(key('overview')),
    ];
    for (var i = 1; i < rects.length; i++) {
      expect(rects[i].top, greaterThanOrEqualTo(rects[i - 1].bottom));
      expect(rects[i].left, closeTo(rects[0].left, 0.5));
    }
    expect(clockOf(tester).time, '22:16');
    expect(find.text('SAISON 2 · ÉPISODE 4'), findsOneWidget);
    expect(find.text('7.7'), findsOneWidget);
    // Un résumé d'une ligne laisse la fiche descendre jusqu'à la barre.
    expect(tester.getRect(key('bar')).top - rects.last.bottom, closeTo(26, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'en bas à droite l’épisode suivant, sur le bas du résumé ; en haut à '
      'droite « En pause », la date et la fin', (tester) async {
    await pump(tester);

    final next = tester.getRect(key('next'));
    expect(find.text('Le Phare'), findsOneWidget);
    expect(next.bottom, closeTo(tester.getRect(key('overview')).bottom, 1));
    expect(next.right, closeTo(tester.getRect(key('bar')).right, 1));

    final status = tester.getRect(key('status'));
    expect(find.text('Fin vers 22:47'), findsOneWidget);
    expect(find.text('mardi 1 décembre'), findsOneWidget);
    expect(status.right, closeTo(next.right, 1));
    expect(status.bottom, lessThan(next.top));
  });

  testWidgets(
      'sur un écran 5:4, rien ne tombe dans les bandes noires d’un film '
      'large', (tester) async {
    const window = Size(1918, 1550);
    await pump(tester, size: window, aspect: 2.2);

    final picture = pictureOf(window, 2.2).inflate(0.5);
    for (final name in [
      'clock',
      'mark-name',
      'eyebrow',
      'title',
      'overview',
      'status',
      'next',
      'bar',
    ]) {
      final rect = tester.getRect(key(name));
      expect(picture.contains(rect.topLeft), isTrue, reason: '$name $rect');
      expect(picture.contains(rect.bottomRight), isTrue, reason: '$name $rect');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('sur un écran 21:9, la fiche descend en bas de l’image',
      (tester) async {
    const window = Size(3440, 1440);
    await pump(tester, size: window, aspect: 2.2);

    expect(tester.getRect(key('overview')).bottom, greaterThan(1440 * 0.8));
    expect(tester.getRect(key('next')).bottom, greaterThan(1440 * 0.8));
    // Et le haut de l'écran ne porte que l'heure et « En pause ».
    expect(tester.getRect(key('clock')).bottom, lessThan(1440 * 0.41));
    expect(tester.getRect(key('mark-name')).top, greaterThan(1440 * 0.41));
    // Le film ne prend pas toute la largeur : ses côtés restent vides.
    final picture = pictureOf(window, 2.2);
    expect(tester.getRect(key('clock')).left, greaterThan(picture.left));
    expect(tester.getRect(key('next')).right, lessThan(picture.right));
  });

  for (final size in const [
    Size(1280, 720),
    Size(3840, 1080),
    Size(1280, 1024),
    Size(1024, 768),
    Size(700, 520),
    Size(420, 640),
    Size(320, 180),
  ]) {
    testWidgets('rien ne déborde à $size, texte agrandi compris',
        (tester) async {
      for (final content in [episode, film]) {
        for (final aspect in [2.39, 16 / 9, 4 / 3]) {
          await pump(
            tester,
            size: size,
            aspect: aspect,
            content: content,
            textScaler: const TextScaler.linear(1.6),
          );
          expect(tester.takeException(), isNull, reason: 'film $aspect');
        }
      }
    });
  }

  testWidgets('le logo de la série prend la place de son nom', (tester) async {
    await pump(
      tester,
      content: const PauseInfoContent(
        isEpisode: true,
        title: 'Marée basse',
        showTitle: 'Les Veilleurs',
        logoUrl: 'https://image.tmdb.org/t/p/w500/veilleurs.png',
        episodeLine: 'Saison 2 · Épisode 4',
      ),
    );

    final image = tester.widget<AppNetworkImage>(find.descendant(
      of: key('logo'),
      matching: find.byType(AppNetworkImage),
    ));
    expect(image.url, 'https://image.tmdb.org/t/p/w500/veilleurs.png');
    // Ni étiré ni réduit à rien : le logo a sa place, sous l'heure.
    expect(tester.getSize(key('logo')).height, greaterThan(60));
    expect(tester.getRect(key('logo')).top,
        greaterThanOrEqualTo(tester.getRect(key('clock')).bottom));
    // Son titre reste celui de l'épisode.
    expect(tester.widget<Text>(key('title')).data, 'Marée basse');
  });

  testWidgets('le voile est celui de l’image, pas de la fenêtre',
      (tester) async {
    const window = Size(1280, 1024);
    await pump(tester, size: window, aspect: 2);
    expect(
      tester.widget<PauseInfoVeil>(find.byType(PauseInfoVeil)).picture,
      pictureOf(window, 2),
    );
  });

  testWidgets('l’heure avance à la minute, sans attendre un geste',
      (tester) async {
    var now = DateTime(2026, 12, 1, 22, 16, 30);
    await pump(tester, clock: () => now);
    expect(clockOf(tester).time, '22:16');

    now = DateTime(2026, 12, 1, 22, 17);
    await tester.pump(const Duration(seconds: 30));
    expect(clockOf(tester).time, '22:17');
  });

  testWidgets(
      'l’heure garde sa place et sa taille d’une minute à l’autre, et quand le '
      'résumé s’allonge', (tester) async {
    await pump(tester, clock: () => DateTime(2026, 12, 1, 0, 0));
    final place = tester.getRect(key('clock'));
    final size = clockOf(tester).size;
    expect(size, greaterThan(0));

    await pump(tester, clock: () => DateTime(2026, 12, 1, 11, 11));
    expect(tester.getRect(key('clock')), place);
    expect(clockOf(tester).size, size);

    final title = tester.getRect(key('title'));
    await pump(
      tester,
      content: PauseInfoContent(
        isEpisode: true,
        title: episode.title,
        showTitle: episode.showTitle,
        episodeLine: episode.episodeLine,
        meta: episode.meta,
        overview: film.overview,
        endClock: episode.endClock,
        nextEpisodeTitle: episode.nextEpisodeTitle,
      ),
    );
    // La fiche monte, l'heure ne bouge pas.
    expect(tester.getRect(key('title')).top, lessThan(title.top));
    expect(tester.getRect(key('clock')), place);
  });

  testWidgets('les heures en blanc, les minutes en gris, deux-points entre les deux',
      (tester) async {
    await pump(tester);
    Finder digits(String text) => find.descendant(
        of: find.byType(PauseClock), matching: find.text(text));
    expect(tester.widget<Text>(digits(':')).style?.color,
        PauseClock.minutesColor);
    expect(tester.widget<Text>(digits('22')).style?.color, Colors.white);
    expect(tester.widget<Text>(digits('16')).style?.color,
        PauseClock.minutesColor);
    // Sur une même ligne, les heures à gauche.
    final hours = tester.getRect(digits('22'));
    final minutes = tester.getRect(digits('16'));
    expect(hours.top, closeTo(minutes.top, 0.5));
    expect(hours.right, lessThanOrEqualTo(minutes.left));
  });

  testWidgets('un lecteur d’écran entend l’heure en toutes lettres',
      (tester) async {
    await pump(tester);
    expect(
      find.byWidgetPredicate((widget) =>
          widget is Semantics &&
          widget.excludeSemantics &&
          widget.properties.label == 'Il est 22:16'),
      findsOneWidget,
    );
  });

  testWidgets('invisible, l’écran ne tient aucune horloge', (tester) async {
    await pump(tester, visible: false);
    // Aucun réveil en attente : la pause entière peut durer sans rien
    // rallumer.
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('la barre du bas porte les chapitres du lecteur',
      (tester) async {
    await pump(tester);
    final bar = key('bar');
    // Toute la largeur de l'image, moins les marges (5 % de chaque côté).
    expect(tester.getSize(bar).width, closeTo(1280 - 2 * 1280 * 0.05, 0.1));
    // Cinq chapitres : cinq traits, dont trois entamés à 41 %.
    expect(
      bar,
      paints
        ..rrect(color: OnyxChromeTheme.progressTrack)
        ..rrect(color: OnyxChromeTheme.progressPlayed)
        ..rrect(color: OnyxChromeTheme.progressTrack)
        ..rrect(color: OnyxChromeTheme.progressPlayed)
        ..rrect(color: OnyxChromeTheme.progressTrack)
        ..rrect(color: OnyxChromeTheme.progressPlayed)
        ..rrect(color: OnyxChromeTheme.progressTrack)
        ..rrect(color: OnyxChromeTheme.progressTrack),
    );
  });

  testWidgets('la touche qui reprend : OK sur un téléviseur, Espace ailleurs',
      (tester) async {
    await pump(tester, isTv: false);
    expect(find.text('Espace'), findsOneWidget);
    expect(find.text('OK'), findsNothing);
  });

  testWidgets(
      'dans une petite fenêtre la carte de l’épisode suivant s’efface, la '
      'fiche garde sa colonne', (tester) async {
    await pump(tester, size: const Size(500, 400));
    expect(find.text('Le Phare'), findsNothing);
    expect(find.text('Marée basse'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
