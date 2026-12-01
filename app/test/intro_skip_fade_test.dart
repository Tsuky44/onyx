import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/player/hooks/use_episode_navigation.dart';
import 'package:onyx/screens/player/hooks/use_intro_skip_fade.dart';
import 'package:onyx/screens/player/playback/skip_segments.dart';
import 'package:onyx/screens/player/widgets/intro_fade_veil.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_skip_intro_button.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/playback_preferences_storage.dart';
import 'package:onyx/utils/on_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Un épisode qui s'ouvre sur un récap, puis une intro.
class _ChaptersServer extends ApiClient {
  @override
  Future<List<VideoChapter>> getEpisodeChapters(int episodeId) async => [
        VideoChapter(id: 1, startTime: 0, endTime: 164, title: 'Recap'),
        VideoChapter(id: 2, startTime: 164, endTime: 252, title: 'Intro'),
        VideoChapter(id: 3, startTime: 252, endTime: 2789, title: 'Chapter 1'),
        VideoChapter(id: 4, startTime: 2789, endTime: 3000, title: 'Credits'),
      ];
}

/// Le vrai compte à rebours et le vrai fondu, câblés comme `PlayerScreen` les
/// câble. Seuls le moteur et la lecture sont faux : [gains] est ce que le
/// moteur a reçu, [position] ce que la lecture rapporte.
class _Bench {
  _Bench({ApiClient? apiClient}) {
    fade = IntroSkipFade(
      setGain: (gain) async => gains.add(gain),
      position: () => position,
      mayFade: () => mayFade,
    );
    nav = EpisodeNavigationController(
      apiClient: apiClient ?? ApiClient(),
      episodeId: 1,
      initialTimestamps: EpisodeTimestamps(
        introStart: 10,
        introEnd: 100,
        outroStart: 0,
        outroEnd: 0,
      ),
      onAutoSkipIntro: () {
        skips++;
        fade.beginSkip(Duration(seconds: nav.introSkipTarget));
      },
    );
    nav.addListener(_follow);
  }

  void _follow() => fade.follow(nav);

  late final IntroSkipFade fade;
  late final EpisodeNavigationController nav;

  final List<double> gains = [];
  Duration position = const Duration(seconds: 20);
  bool mayFade = true;
  int skips = 0;

  bool get dark => fade.veil.value.dark;
  double get gain => gains.isEmpty ? 1 : gains.last;

  /// La lecture est à la seconde [seconds] et le dit.
  void play(double seconds) {
    position = Duration(milliseconds: (seconds * 1000).round());
    fade.notePosition(position);
  }

  /// L'intro se propose : le compte à rebours part.
  void enterIntro() => nav.checkPosition(20, mediaDurationSeconds: 3000);

  /// Le compte à rebours s'arrête, et le fondu n'en sait rien.
  void killCountdownSilently() {
    nav.removeListener(_follow);
    nav.onUserActivity();
  }

  void close() {
    nav.dispose();
    fade.dispose();
  }
}

const _ms = Duration(milliseconds: 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await PlaybackPreferencesStorage.setAutoSkipIntro(false);
    await PlaybackPreferencesStorage.setAutoSkipRecap(false);
  });

  tearDown(() => AppForeground.debugSetVisible(true));

  /// Un test sur le banc, le réglage allumé. Le banc se range avant la fin du
  /// test : une minuterie encore armée y serait une erreur.
  void onBench(
    String description,
    Future<void> Function(WidgetTester tester, _Bench bench) body,
  ) {
    testWidgets(description, (tester) async {
      await PlaybackPreferencesStorage.setAutoSkipIntro(true);
      final bench = _Bench();
      try {
        await body(tester, bench);
      } finally {
        bench.close();
      }
    });
  }

  /// Le compte à rebours, jusqu'au milieu du fondu.
  Future<void> reachFade(WidgetTester tester, _Bench bench) async {
    bench.enterIntro();
    await tester.pump(const Duration(seconds: 3));
    expect(bench.dark, isTrue);
    await tester.pump(const Duration(milliseconds: 900));
    expect(bench.gain, inExclusiveRange(0, 1));
  }

  /// Tout est revenu : l'image, et le son au volume de la personne.
  Future<void> expectGivenBack(WidgetTester tester, _Bench bench) async {
    expect(bench.dark, isFalse);
    expect(bench.fade.veil.value.over, IntroSkipFade.back);
    await tester.pump(IntroSkipFade.back + IntroSkipFade.step);
    expect(bench.gain, 1);
  }

  group('le fondu', () {
    onBench('éteint l’image et le son sur les deux dernières secondes, et a '
        'fini avant le saut', (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(milliseconds: 2900));
      expect(bench.dark, isFalse);
      expect(bench.gains, isEmpty);

      await tester.pump(const Duration(milliseconds: 100));
      expect(bench.dark, isTrue);
      expect(
        bench.fade.veil.value.over,
        IntroSkipFade.window - IntroSkipFade.lead,
      );

      await tester.pump(IntroSkipFade.window - IntroSkipFade.lead);
      expect(bench.gain, 0);
      expect(bench.skips, 0, reason: 'le silence devance le saut');
      for (var i = 1; i < bench.gains.length; i++) {
        expect(bench.gains[i], lessThanOrEqualTo(bench.gains[i - 1]));
      }
      expect(bench.gains.length, lessThanOrEqualTo(30),
          reason: 'pas de rafale d’appels au moteur');
    });

    test('devance l’image d’arrivée, qui s’ouvre sur du noir', () {
      const countdown =
          Duration(seconds: EpisodeNavigationController.autoSkipIntroSeconds);
      expect(
        IntroSkipFade.lead,
        greaterThan(countdown * (1 - OnyxSkipIntroButton.arrivalAt)),
      );
    });

    test('rend le son en 200 à 400 ms', () {
      expect(IntroSkipFade.back.inMilliseconds, inInclusiveRange(200, 400));
    });

    onBench('ne tient pas le compte à rebours : le saut part à l’heure',
        (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(milliseconds: 4999));
      expect(bench.skips, 0);
      await tester.pump(_ms);
      expect(bench.skips, 1);
    });

    onBench('n’existe pas quand le système réduit les animations : le saut '
        'coupe', (tester, bench) async {
      bench.mayFade = false;
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 5));
      expect(bench.skips, 1);
      expect(bench.dark, isFalse);
      expect(bench.gains, isEmpty);
    });

    testWidgets('vaut aussi pour « Passer le récap »', (tester) async {
      await PlaybackPreferencesStorage.setAutoSkipRecap(true);
      final bench = _Bench(apiClient: _ChaptersServer());
      try {
        await bench.nav.refreshChapters();
        bench.nav.checkPosition(10, mediaDurationSeconds: 3000);
        expect(bench.nav.skipSegment, SkipSegment.recap);
        await tester.pump(const Duration(milliseconds: 4700));
        expect(bench.dark, isTrue);
        expect(bench.gain, 0);
      } finally {
        bench.close();
      }
    });
  });

  group('l’atterrissage', () {
    Future<void> skipAway(WidgetTester tester, _Bench bench) async {
      bench.enterIntro();
      bench.play(25);
      await tester.pump(const Duration(seconds: 5));
      expect(bench.skips, 1);
      expect(bench.dark, isTrue);
      expect(bench.gain, 0);
    }

    onBench('rend l’image et le son quand la lecture avance hors du passage',
        (tester, bench) async {
      await skipAway(tester, bench);
      await tester.pump(IntroSkipFade.minHold);
      expect(bench.dark, isTrue, reason: 'pas encore arrivée');

      bench.play(100);
      expect(bench.dark, isTrue, reason: 'annoncée, pas encore jouée');
      bench.play(100.25);
      await expectGivenBack(tester, bench);
    });

    onBench('ne croit pas une session HLS qui annonce la cible avant d’y être',
        (tester, bench) async {
      await skipAway(tester, bench);
      bench.play(100);
      await tester.pump(const Duration(seconds: 2));
      bench.play(100);
      bench.play(100);
      await tester.pump(const Duration(seconds: 1));
      expect(bench.dark, isTrue, reason: 'la session s’ouvre encore');

      bench.play(100.1);
      await expectGivenBack(tester, bench);
    });

    onBench('laisse à l’image d’arrivée le temps de couvrir l’écran',
        (tester, bench) async {
      await skipAway(tester, bench);
      bench.play(100);
      bench.play(100.1);
      expect(bench.dark, isTrue, reason: 'le film se verrait autour d’elle');

      await tester.pump(IntroSkipFade.minHold);
      await expectGivenBack(tester, bench);
    });

    onBench('un saut au point-clé, un peu avant la cible, a atterri aussi',
        (tester, bench) async {
      await skipAway(tester, bench);
      await tester.pump(IntroSkipFade.minHold);
      bench.play(98.8);
      bench.play(99.1);
      await expectGivenBack(tester, bench);
    });

    onBench('un saut qui n’arrive jamais rend tout au bout de son délai',
        (tester, bench) async {
      await skipAway(tester, bench);
      await tester.pump(IntroSkipFade.landingLimit - _ms);
      expect(bench.dark, isTrue);
      await tester.pump(_ms);
      await expectGivenBack(tester, bench);
    });

    onBench('un saut perdu, l’intro qui joue toujours, rend tout sans attendre '
        'le délai', (tester, bench) async {
      await skipAway(tester, bench);
      bench.play(26);
      bench.play(27.5);
      expect(bench.dark, isTrue);
      bench.play(28.5);
      await expectGivenBack(tester, bench);
    });

    onBench('un saut refusé rend tout aussitôt', (tester, bench) async {
      await skipAway(tester, bench);
      bench.fade.interrupt();
      await expectGivenBack(tester, bench);
    });

    onBench('une séance qui ramène la lecture en arrière rend tout',
        (tester, bench) async {
      await skipAway(tester, bench);
      await tester.pump(IntroSkipFade.minHold);
      bench.play(5);
      bench.play(5.2);
      await expectGivenBack(tester, bench);
    });
  });

  group('rend l’image et le son aussitôt', () {
    onBench('sous la souris, et recommence avec le compte à rebours suivant',
        (tester, bench) async {
      await reachFade(tester, bench);
      bench.nav.holdIntroAutoSkip(true);
      await expectGivenBack(tester, bench);

      await tester.pump(const Duration(seconds: 10));
      expect(bench.gain, 1);

      bench.nav.holdIntroAutoSkip(false);
      await tester.pump(const Duration(milliseconds: 2900));
      expect(bench.dark, isFalse, reason: 'le compte repart de zéro');
      await tester.pump(const Duration(milliseconds: 1800));
      expect(bench.dark, isTrue);
      expect(bench.gain, 0);
    });

    onBench('quand une touche gèle le compte à rebours', (tester, bench) async {
      await reachFade(tester, bench);
      bench.nav.onUserActivity();
      await expectGivenBack(tester, bench);
      await tester.pump(const Duration(seconds: 10));
      expect(bench.gain, 1);
      expect(bench.skips, 0);
    });

    onBench('quand le réglage est coupé', (tester, bench) async {
      await reachFade(tester, bench);
      await PlaybackPreferencesStorage.setAutoSkipIntro(false);
      await tester.pump(const Duration(milliseconds: 100));
      await expectGivenBack(tester, bench);
      await tester.pump(const Duration(seconds: 5));
      expect(bench.skips, 0);
      expect(bench.nav.showSkipIntro, isTrue, reason: 'la pastille reste');
    });

    onBench('pour une pause, une recherche ou une panne, sans rééteindre à la '
        'seconde suivante', (tester, bench) async {
      await reachFade(tester, bench);
      bench.fade.interrupt();
      await expectGivenBack(tester, bench);
      await tester.pump(const Duration(milliseconds: 700));
      expect(bench.dark, isFalse);
      expect(bench.gain, 1);
    });

    onBench('quand la lecture sort du passage', (tester, bench) async {
      await reachFade(tester, bench);
      bench.nav.checkPosition(400, mediaDurationSeconds: 3000);
      await expectGivenBack(tester, bench);
    });

    onBench('en arrière-plan, sans fondu : rien ne garantit une minuterie',
        (tester, bench) async {
      await reachFade(tester, bench);
      AppForeground.debugSetVisible(false);
      expect(bench.dark, isFalse);
      expect(bench.fade.veil.value.over, Duration.zero);
      expect(bench.gain, 1);

      // Le compte à rebours court toujours : il n'éteint plus rien.
      await tester.pump(const Duration(seconds: 1));
      expect(bench.gain, 1);
    });

    onBench('quand l’écran s’en va ou change d’épisode', (tester, bench) async {
      await reachFade(tester, bench);
      bench.fade.cut();
      expect(bench.dark, isFalse);
      expect(bench.gain, 1);
      final calls = bench.gains.length;
      await tester.pump(const Duration(milliseconds: 500));
      expect(bench.gains.length, calls, reason: 'plus rien ne court');
    });

    onBench('pendant l’atterrissage aussi', (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 5));
      expect(bench.dark, isTrue);
      bench.fade.cut();
      expect(bench.dark, isFalse);
      expect(bench.gain, 1);
    });

    onBench('si le compte à rebours s’arrête sans le dire',
        (tester, bench) async {
      await reachFade(tester, bench);
      bench.killCountdownSilently();
      await tester.pump(const Duration(seconds: 3));
      expect(bench.dark, isFalse);
      expect(bench.gain, 1);
    });

    onBench('quand le moteur refuse le gain, l’image suit quand même',
        (tester, bench) async {
      final fade = IntroSkipFade(
        setGain: (_) => throw UnimplementedError(),
        position: () => Duration.zero,
        mayFade: () => true,
      );
      bench.nav.addListener(() => fade.follow(bench.nav));
      bench.enterIntro();
      await tester.pump(const Duration(milliseconds: 4700));
      expect(fade.veil.value.dark, isTrue);
      expect(tester.takeException(), isNull);
      fade.dispose();
    });
  });

  group('la pastille pressée à la main', () {
    onBench('avant le fondu, le saut coupe comme avant', (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 1));
      bench.fade.beginSkip(const Duration(seconds: 100));
      bench.nav.skipIntro();
      await tester.pump(const Duration(seconds: 5));
      expect(bench.dark, isFalse);
      expect(bench.gains, isEmpty);
    });

    onBench('pendant le fondu, le noir tient jusqu’à l’atterrissage, puis tout '
        'revient', (tester, bench) async {
      await reachFade(tester, bench);
      bench.fade.beginSkip(const Duration(seconds: 100));
      bench.nav.skipIntro();
      expect(bench.dark, isTrue);

      await tester.pump(IntroSkipFade.minHold);
      bench.play(100);
      bench.play(100.2);
      await expectGivenBack(tester, bench);
    });
  });

  group('le voile', () {
    final veil = find.byKey(const ValueKey('intro-fade-veil'));
    double opacity(WidgetTester tester) =>
        tester.widget<ColoredBox>(veil).color.a;

    onBench('couvre l’image, pas la pastille, et ne prend aucun geste',
        (tester, bench) async {
      var taps = 0;
      await tester.pumpWidget(MaterialApp(
        home: Stack(children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
            ),
          ),
          Positioned.fill(child: IntroFadeVeil(fade: bench.fade)),
        ]),
      ));
      expect(veil, findsNothing, reason: 'rien à dessiner hors fondu');

      bench.enterIntro();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 850));
      expect(opacity(tester), closeTo(0.5, 0.1));
      await tester.pump(const Duration(milliseconds: 900));
      expect(opacity(tester), 1);

      await tester.tapAt(const Offset(40, 40));
      expect(taps, 1);

      bench.fade.interrupt();
      await tester.pump();
      await tester.pump(IntroSkipFade.back);
      await tester.pump(IntroSkipFade.step);
      expect(veil, findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    onBench('se retire d’un coup quand l’écran s’en va', (tester, bench) async {
      await tester.pumpWidget(MaterialApp(
        home: IntroFadeVeil(fade: bench.fade),
      ));
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      expect(veil, findsOneWidget);

      bench.fade.cut();
      await tester.pump();
      await tester.pump();
      expect(veil, findsNothing);

      await tester.pumpWidget(const SizedBox());
    });
  });
}
