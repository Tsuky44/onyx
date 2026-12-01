import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/native_video_framing.dart';
import 'package:onyx/screens/player/playback/visible_part.dart';
import 'package:onyx/screens/player/video_display_mode.dart';
import 'package:onyx/screens/player/widgets/next_episode_layout.dart';
import 'package:onyx/screens/player/widgets/player_video_stage.dart';
import 'package:onyx/screens/player/widgets/video_thumbnail.dart';

/// L'image rangée devant l'épisode suivant : elle remplit sa vignette sans
/// bandes noires, y va et en revient sans saut, et le moteur ne reçoit ni
/// taille ni cadrage nouveaux.
void main() {
  const screens = [
    Size(1920, 1080),
    Size(1280, 800),
    Size(1024, 768),
    Size(1918, 1550),
    Size(2560, 1080),
    Size(5120, 1440),
    Size(844, 390),
  ];
  const aspects = [2.39, 16 / 9, 4 / 3];

  VideoThumbnail thumbnailFor(
    Size screen, {
    BoxFit fit = BoxFit.contain,
    double aspect = 16 / 9,
    Rect? activeArea,
  }) =>
      VideoThumbnail(
        frame: NextEpisodeLayout(screen).videoFrame,
        picture: VideoThumbnail.pictureIn(
          screen,
          fit: fit,
          aspectRatio: aspect,
          activeArea: activeArea,
        ),
        radius: PlayerVideoStage.shrunkRadius,
      );

  Rect drawn(VideoThumbnail thumbnail, Rect rect, [double progress = 1]) =>
      MatrixUtils.transformRect(thumbnail.transformAt(progress), rect);

  bool covers(Rect outer, Rect inner) =>
      outer.left <= inner.left &&
      outer.top <= inner.top &&
      outer.right >= inner.right &&
      outer.bottom >= inner.bottom;

  for (final mode in VideoDisplayMode.values) {
    for (final aspect in aspects) {
      test('${mode.name}, ${aspect.toStringAsFixed(2)} : l’image couvre la '
          'vignette', () {
        for (final screen in screens) {
          final thumbnail =
              thumbnailFor(screen, fit: mode.fit, aspect: aspect);
          expect(
            covers(drawn(thumbnail, thumbnail.picture), thumbnail.frame),
            isTrue,
            reason: '$screen',
          );
        }
      });
    }
  }

  test('l’image n’est jamais comptée avec ses bandes', () {
    // Un 16:9 dans une fenêtre 5:4 : c'est la capture, des bandes en haut et
    // en bas.
    const screen = Size(1920, 1536);
    final picture = VideoThumbnail.pictureIn(
      screen,
      fit: BoxFit.contain,
      aspectRatio: 16 / 9,
    );
    expect(picture.width, closeTo(1920, 0.01));
    expect(picture.height, closeTo(1080, 0.01));
    expect(picture.center, (Offset.zero & screen).center);
  });

  test('les bandes du fichier que le serveur a mesurées sortent aussi', () {
    // Un 2.39 encodé en 16:9. mpv cadre la zone utile, ExoPlayer et
    // AetherEngine le cadre entier : la part retenue est de l'image chez les
    // deux, dans chaque mode.
    const area = Rect.fromLTWH(0, 0.128, 1, 0.744);
    for (final mode in VideoDisplayMode.values) {
      for (final screen in screens) {
        final picture = VideoThumbnail.pictureIn(
          screen,
          fit: mode.fit,
          aspectRatio: 16 / 9,
          activeArea: area,
        );
        expect(picture.isEmpty, isFalse);
        for (final applied in [null, area]) {
          final frame = NativeVideoFraming.frameRect(
            mode.fit,
            16 / 9,
            screen,
            activeArea: applied,
          );
          final content = Rect.fromLTWH(
            frame.left + area.left * frame.width,
            frame.top + area.top * frame.height,
            area.width * frame.width,
            area.height * frame.height,
          );
          expect(covers(content.inflate(0.01), picture), isTrue,
              reason: '$mode $screen');
        }
      }
    }
  });

  test('un rapport inconnu ou une mesure absurde laissent l’écran entier', () {
    const screen = Size(1280, 720);
    for (final aspect in [0.0, -1.0, double.nan, double.infinity]) {
      expect(
        VideoThumbnail.pictureIn(screen, fit: BoxFit.contain, aspectRatio: aspect),
        Offset.zero & screen,
      );
    }
    expect(
      VideoThumbnail.pictureIn(
        screen,
        fit: BoxFit.contain,
        aspectRatio: 16 / 9,
        activeArea: const Rect.fromLTWH(0, 0, 0.01, 0.01),
      ),
      Offset.zero & screen,
    );
  });

  test('le trajet part de l’écran tel quel et découpe exactement la vignette',
      () {
    for (final screen in screens) {
      final thumbnail = thumbnailFor(screen, aspect: 2.39);
      expect(thumbnail.transformAt(0), Matrix4.identity());
      expect(thumbnail.windowAt(0, screen).outerRect, Offset.zero & screen);
      expect(thumbnail.windowAt(0, screen).tlRadiusX, 0);
      expect(thumbnail.windowAt(1, screen).outerRect, thumbnail.frame);
      expect(thumbnail.windowAt(1, screen).tlRadiusX, 16);
    }
  });

  test('sans bandes au départ, il n’en apparaît aucune en chemin', () {
    for (final screen in screens) {
      final thumbnail = thumbnailFor(screen, fit: BoxFit.cover, aspect: 2.39);
      for (var step = 0; step <= 20; step++) {
        final progress = step / 20;
        expect(
          covers(
            drawn(thumbnail, thumbnail.picture, progress).inflate(0.01),
            thumbnail.windowAt(progress, screen).outerRect,
          ),
          isTrue,
          reason: '$screen à $progress',
        );
      }
    }
  });

  group('la scène', () {
    const screen = Size(1280, 1024);
    final film = find.byKey(const ValueKey('film'));

    Widget stage(VideoThumbnail? thumbnail, {double scale = 1}) =>
        Directionality(
          textDirection: TextDirection.ltr,
          child: PlayerVideoStage(
            scale: scale,
            thumbnail: thumbnail,
            child: const _Film(key: ValueKey('film')),
          ),
        );

    void setScreen(WidgetTester tester) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = screen;
      addTearDown(tester.view.reset);
    }

    testWidgets(
        'elle range l’image dans la vignette et la rend comme elle était, '
        'sans reconstruire la surface ni changer sa taille', (tester) async {
      setScreen(tester);
      final thumbnail = thumbnailFor(screen);
      await tester.pumpWidget(stage(null));
      final state = tester.state<_FilmState>(film);
      expect(tester.getRect(film), Offset.zero & screen);

      await tester.pumpWidget(stage(thumbnail));
      await tester.pump();
      // Pas de saut au départ.
      expect(tester.getRect(film), Offset.zero & screen);
      await tester.pumpAndSettle();
      final shown = drawn(thumbnail, Offset.zero & screen);
      expect(tester.getRect(film).left, closeTo(shown.left, 0.01));
      expect(tester.getRect(film).width, closeTo(shown.width, 0.01));
      // La taille donnée au moteur est toujours celle de l'écran.
      expect(tester.getSize(film), screen);

      await tester.pumpWidget(stage(null));
      await tester.pumpAndSettle();
      expect(tester.getRect(film), Offset.zero & screen);
      expect(tester.state<_FilmState>(film), same(state));
      expect(state.builtFor, {screen});
    });

    testWidgets('ce qui s’en voit est la vignette, pour la fenêtre de mpv',
        (tester) async {
      setScreen(tester);
      final thumbnail = thumbnailFor(screen);
      await tester.pumpWidget(stage(null));
      final box = tester.renderObject<RenderBox>(film);
      expect(visiblePartOf(box), isNull);

      await tester.pumpWidget(stage(thumbnail));
      await tester.pumpAndSettle();
      final part = visiblePartOf(box)!;
      final topLeft = box.localToGlobal(part.topLeft);
      final bottomRight = box.localToGlobal(part.bottomRight);
      expect(topLeft.dx, closeTo(thumbnail.frame.left, 0.01));
      expect(topLeft.dy, closeTo(thumbnail.frame.top, 0.01));
      expect(bottomRight.dx, closeTo(thumbnail.frame.right, 0.01));
      expect(bottomRight.dy, closeTo(thumbnail.frame.bottom, 0.01));
    });

    testWidgets('une carte de fin la rétrécit toujours à gauche',
        (tester) async {
      setScreen(tester);
      await tester.pumpWidget(stage(null));
      await tester.pumpWidget(stage(null, scale: 0.34));
      await tester.pumpAndSettle();
      final rect = tester.getRect(film);
      expect(rect.left, lessThan(screen.width * 0.02));
      expect(rect.right, lessThan(screen.width * 0.34));
      expect(rect.center.dy, closeTo(screen.height / 2, 0.01));
    });
  });
}

/// La surface du film : elle retient les tailles qu'on lui a données.
class _Film extends StatefulWidget {
  const _Film({super.key});

  @override
  State<_Film> createState() => _FilmState();
}

class _FilmState extends State<_Film> {
  final Set<Size> builtFor = {};

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          builtFor.add(constraints.biggest);
          return const SizedBox.expand();
        },
      );
}
