import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/player/hooks/use_episode_navigation.dart';
import 'package:onyx/screens/player/hooks/use_intro_skip_fade.dart';
import 'package:onyx/screens/player/playback/skip_segments.dart';
import 'package:onyx/screens/player/widgets/intro_fade_veil.dart';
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
/// moteur a reçu, [position] ce que la lecture rapporte, [departures] les
/// recherches qui lui sont parties.
class _Bench {
  _Bench({ApiClient? apiClient}) {
    fade = IntroSkipFade(
      setGain: (gain) async => gains.add(gain),
      position: () => position,
      mayFade: () => mayFade,
      hasArrival: (_) => arrivalReady,
      waiting: () => engineWaits,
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
        unawaited(_seekPastIntro());
      },
    );
    nav.addListener(_follow);
  }

  void _follow() => fade.follow(nav);

  Future<void> _seekPastIntro() async {
    final target = Duration(seconds: nav.introSkipTarget);
    if (await fade.beginSkip(target)) departures++;
  }

  late final IntroSkipFade fade;
  late final EpisodeNavigationController nav;

  final List<double> gains = [];
  Duration position = const Duration(seconds: 20);
  bool mayFade = true;

  /// L'image exacte de l'arrivée est chargée, et la pastille la montre.
  bool arrivalReady = false;

  /// Le moteur dit attendre son image (tampon, recherche).
  bool engineWaits = false;
  int skips = 0;
  int departures = 0;

  bool get dark => fade.veil.value.dark;

  /// La seconde dont l'image couvre l'écran, nul quand rien ne le couvre.
  int? get arrival => fade.arrival.value.target;
  double get gain => gains.isEmpty ? 1 : gains.last;

  /// La lecture est à la seconde [seconds] et le dit.
  void play(double seconds) {
    position = Duration(milliseconds: (seconds * 1000).round());
    nav.checkPosition(
      position.inSeconds,
      mediaDurationSeconds: 3000,
      pictureShown: !fade.holdsScreen,
    );
    fade.notePosition(position);
  }

  /// La pastille est pressée.
  void press() {
    unawaited(_seekPastIntro());
    nav.skipIntro();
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

    test('laisse au dernier noir le temps d’être à l’écran avant le saut', () {
      expect(IntroSkipFade.painted, greaterThan(Duration.zero));
      expect(IntroSkipFade.lead, greaterThan(IntroSkipFade.painted));
    });

    onBench('est complet quand le saut part : il part sans attendre',
        (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 5));
      expect(bench.skips, 1);
      expect(bench.departures, 1);
      expect(bench.gain, 0);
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
      expect(bench.departures, 1);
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

  group('l’image d’arrivée', () {
    /// Le temps que l'image grandisse et soit à l'écran : la recherche ne part
    /// qu'ensuite.
    final covered = IntroSkipFade.opening + IntroSkipFade.painted;

    onBench('prête, l’intro garde sa lumière jusqu’au bout : seul le son '
        's’éteint', (tester, bench) async {
      bench.arrivalReady = true;
      bench.enterIntro();
      await tester.pump(const Duration(milliseconds: 4999));
      expect(bench.dark, isFalse);
      expect(bench.arrival, isNull, reason: 'l’intro se voit encore');
      expect(bench.gain, lessThan(0.2), reason: 'le son s’éteint');
      expect(bench.skips, 0);
    });

    onBench('au saut elle grandit depuis la pastille, et la recherche part '
        'quand elle couvre l’écran', (tester, bench) async {
      bench.arrivalReady = true;
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 5));
      expect(bench.skips, 1);
      expect(bench.arrival, bench.nav.introSkipTarget);
      expect(bench.fade.arrival.value.over, IntroSkipFade.opening);
      expect(bench.departures, 0, reason: 'la recherche se verrait');

      await tester.pump(covered - _ms);
      expect(bench.departures, 0);
      await tester.pump(_ms);
      expect(bench.departures, 1);
      expect(bench.dark, isFalse, reason: 'jamais de noir avec elle');
      expect(bench.gain, 0);
      expect(bench.arrival, isNotNull, reason: 'elle tient pendant le saut');
    });

    onBench('tient l’écran jusqu’à ce que la lecture défile à l’arrivée, puis '
        's’efface et rend le son', (tester, bench) async {
      bench.arrivalReady = true;
      bench.enterIntro();
      bench.play(25);
      await tester.pump(const Duration(seconds: 5) + covered);
      expect(bench.departures, 1);

      bench.play(100);
      expect(bench.arrival, isNotNull, reason: 'annoncée, pas encore jouée');
      bench.play(100.25);
      expect(bench.arrival, isNull);
      expect(bench.fade.arrival.value.over, IntroSkipFade.back);
      await tester.pump(IntroSkipFade.back + IntroSkipFade.step);
      expect(bench.gain, 1);
    });

    onBench('pressée, la pastille la fait grandir aussitôt, et le saut attend '
        'qu’elle couvre l’écran', (tester, bench) async {
      bench.arrivalReady = true;
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 1));

      bench.press();
      expect(bench.arrival, isNotNull);
      expect(bench.dark, isFalse);
      expect(bench.fade.awaitsBlack, isTrue);
      await tester.pump(covered - _ms);
      expect(bench.departures, 0, reason: 'la recherche se verrait');
      await tester.pump(_ms);
      expect(bench.departures, 1);
      expect(bench.arrival, isNotNull);
    });

    onBench('interrompue en grandissant, elle s’efface, le son revient et le '
        'saut ne part pas', (tester, bench) async {
      bench.arrivalReady = true;
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 5));
      expect(bench.arrival, isNotNull);

      bench.fade.interrupt();
      expect(bench.arrival, isNull);
      expect(bench.fade.arrival.value.over, IntroSkipFade.back);
      await tester.pump(IntroSkipFade.back + IntroSkipFade.step);
      expect(bench.gain, 1);
      expect(bench.departures, 0);
    });

    onBench('un saut qui n’arrive jamais la retire au bout de son délai',
        (tester, bench) async {
      bench.arrivalReady = true;
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 5) + covered);
      expect(bench.departures, 1);
      await tester.pump(IntroSkipFade.landingLimit - _ms);
      expect(bench.arrival, isNotNull);
      await tester.pump(_ms);
      expect(bench.arrival, isNull);
    });

    onBench('pas prête, le noir comme avant', (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 5));
      expect(bench.dark, isTrue);
      expect(bench.arrival, isNull);
      expect(bench.departures, 1);
    });

    onBench('la sortie la retire d’un coup', (tester, bench) async {
      bench.arrivalReady = true;
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 5));
      expect(bench.arrival, isNotNull);
      bench.fade.cut();
      expect(bench.arrival, isNull);
      expect(bench.fade.arrival.value.over, Duration.zero);
    });
  });

  group('l’atterrissage', () {
    Future<void> skipAway(
      WidgetTester tester,
      _Bench bench, {
      double from = 25,
    }) async {
      bench.enterIntro();
      bench.play(from);
      await tester.pump(const Duration(seconds: 5));
      expect(bench.departures, 1);
      expect(bench.dark, isTrue);
      expect(bench.gain, 0);
    }

    onBench('rend l’image et le son quand la lecture avance hors du passage',
        (tester, bench) async {
      await skipAway(tester, bench);
      bench.play(100);
      expect(bench.dark, isTrue, reason: 'annoncée, pas encore jouée');
      bench.play(100.25);
      await expectGivenBack(tester, bench);
    });

    onBench('ne rend pas l’écran tant que le moteur dit attendre : l’anneau '
        'surgirait sur le film qui reprend', (tester, bench) async {
      await skipAway(tester, bench);
      bench.engineWaits = true;
      bench.play(100);
      bench.play(100.25);
      expect(bench.dark, isTrue, reason: 'le moteur attend encore');

      bench.engineWaits = false;
      bench.play(100.3);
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

    onBench('ne prend pas pour une lecture les quelques millisecondes entre la '
        'cible annoncée et la première image', (tester, bench) async {
      await skipAway(tester, bench);
      bench.play(100);
      bench.play(99.96);
      bench.play(100.02);
      expect(bench.dark, isTrue, reason: 'l’horloge n’a pas défilé');

      bench.play(100.06);
      await expectGivenBack(tester, bench);
    });

    onBench('ne se laisse pas tromper par des positions d’avant le saut, '
        'rapportées après l’annonce de la cible', (tester, bench) async {
      await skipAway(tester, bench);
      bench.play(100);
      bench.play(25.1);
      bench.play(25.3);
      bench.play(25.5);
      expect(bench.dark, isTrue, reason: 'c’est encore l’intro qui défile');

      bench.play(100);
      expect(bench.dark, isTrue);
      bench.play(100.1);
      await expectGivenBack(tester, bench);
    });

    onBench('à une seconde de la fin, l’intro qui joue encore ne passe pas '
        'pour l’arrivée', (tester, bench) async {
      await skipAway(tester, bench, from: 98.9);
      bench.play(99.1);
      bench.play(99.3);
      expect(bench.dark, isTrue);

      bench.play(100);
      bench.play(100.1);
      await expectGivenBack(tester, bench);
    });

    onBench('un saut au point-clé, un peu avant la cible, a atterri aussi',
        (tester, bench) async {
      await skipAway(tester, bench);
      bench.play(98.8);
      bench.play(99.1);
      await expectGivenBack(tester, bench);
    });

    onBench('une lecture lente à reprendre garde le noir et le silence',
        (tester, bench) async {
      await skipAway(tester, bench);
      for (var i = 0; i < 8; i++) {
        bench.play(100);
        await tester.pump(const Duration(milliseconds: 500));
        expect(bench.dark, isTrue);
        expect(bench.gain, 0);
      }
      bench.play(100.2);
      await expectGivenBack(tester, bench);
    });

    testWidgets('rien ne se propose avant l’image d’arrivée : l’intro qui suit '
        'un récap attend d’être à l’écran', (tester) async {
      await PlaybackPreferencesStorage.setAutoSkipRecap(true);
      await PlaybackPreferencesStorage.setAutoSkipIntro(true);
      final bench = _Bench(apiClient: _ChaptersServer());
      try {
        await bench.nav.refreshChapters();
        bench.play(10);
        expect(bench.nav.skipSegment, SkipSegment.recap);
        await tester.pump(const Duration(seconds: 5));
        expect(bench.departures, 1);

        bench.play(164);
        await tester.pump(const Duration(seconds: 3));
        bench.play(164);
        expect(bench.nav.showSkipIntro, isFalse);

        bench.play(164.2);
        expect(bench.dark, isFalse);
        bench.play(164.4);
        expect(bench.nav.showSkipIntro, isTrue);
        expect(bench.nav.skipSegment, SkipSegment.intro);
        expect(bench.nav.introCountdownSeconds,
            EpisodeNavigationController.autoSkipIntroSeconds);
      } finally {
        bench.close();
      }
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
    onBench('attend son noir, et le dit, le temps que l’image s’éteigne',
        (tester, bench) async {
      expect(bench.fade.awaitsBlack, isFalse);
      bench.enterIntro();
      bench.press();
      expect(bench.fade.awaitsBlack, isTrue);
      await tester.pump(IntroSkipFade.closing + IntroSkipFade.painted);
      await tester.pump(_ms);
      expect(bench.fade.awaitsBlack, isFalse, reason: 'le saut est parti');
      expect(bench.departures, 1);
    });

    Future<void> expectDeparture(WidgetTester tester, _Bench bench) async {
      expect(bench.dark, isTrue);
      expect(bench.fade.veil.value.over, IntroSkipFade.closing);
      expect(bench.nav.showSkipIntro, isFalse, reason: 'rangée tout de suite');
      expect(bench.departures, 0);
      await tester.pump(IntroSkipFade.closing);
      expect(bench.departures, 0, reason: 'le dernier noir reste à peindre');
      await tester.pump(IntroSkipFade.painted);
      expect(bench.departures, 1);
      expect(bench.gain, 0);

      bench.play(100);
      expect(bench.dark, isTrue);
      bench.play(100.2);
      await expectGivenBack(tester, bench);
    }

    onBench('avant le fondu, l’image s’éteint d’abord, puis le saut part',
        (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 1));
      bench.press();
      await expectDeparture(tester, bench);
    });

    onBench('pendant le fondu, le noir s’achève sans traîner',
        (tester, bench) async {
      await reachFade(tester, bench);
      bench.press();
      await expectDeparture(tester, bench);
    });

    onBench('par une touche, qui vient de rendre l’image et le son',
        (tester, bench) async {
      await reachFade(tester, bench);
      bench.nav.onUserActivity();
      expect(bench.dark, isFalse);
      bench.press();
      await expectDeparture(tester, bench);
    });

    onBench('une fois l’image noire, le saut part aussitôt',
        (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(milliseconds: 4900));
      bench.press();
      await tester.pump();
      expect(bench.departures, 1);
      expect(bench.dark, isTrue);
    });

    onBench('animations réduites : le saut coupe', (tester, bench) async {
      bench.mayFade = false;
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 1));
      bench.press();
      await tester.pump();
      expect(bench.departures, 1);
      expect(bench.dark, isFalse);
      expect(bench.gains, isEmpty);
    });

    onBench('une recherche ou une pause pendant que l’image s’éteint annule le '
        'saut', (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 1));
      bench.press();
      await tester.pump(const Duration(milliseconds: 100));
      bench.fade.interrupt();
      await expectGivenBack(tester, bench);
      await tester.pump(const Duration(seconds: 5));
      expect(bench.departures, 0);
      expect(bench.gain, 1);
    });

    onBench('l’app qui passe en arrière-plan pendant que l’image s’éteint ne '
        'retient pas le saut', (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 1));
      bench.press();
      await tester.pump(const Duration(milliseconds: 100));
      AppForeground.debugSetVisible(false);
      expect(bench.dark, isFalse);
      expect(bench.gain, 1);
      await tester.pump();
      expect(bench.departures, 1);
    });

    onBench('l’écran qui s’en va pendant que l’image s’éteint annule le saut',
        (tester, bench) async {
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 1));
      bench.press();
      await tester.pump(const Duration(milliseconds: 100));
      bench.fade.cut();
      expect(bench.dark, isFalse);
      expect(bench.gain, 1);
      await tester.pump(const Duration(seconds: 5));
      expect(bench.departures, 0);
    });
  });

  group('le voile', () {
    final veil = find.byKey(const ValueKey('intro-fade-veil'));
    double opacity(WidgetTester tester) => veil.evaluate().isEmpty
        ? 0
        : tester.widget<ColoredBox>(veil).color.a;

    /// Image par image jusqu'au départ du saut : l'opacité du voile sur la
    /// dernière image dessinée avant lui.
    Future<double> opacityAtDeparture(WidgetTester tester, _Bench bench) async {
      var shown = opacity(tester);
      for (var i = 0; i < 400 && bench.departures == 0; i++) {
        shown = opacity(tester);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(bench.departures, 1);
      return shown;
    }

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

      // Le compte à rebours arrêté : son saut éteindrait l'image à son tour.
      bench.killCountdownSilently();
      bench.fade.interrupt();
      await tester.pump();
      await tester.pump(IntroSkipFade.back);
      await tester.pump(IntroSkipFade.step);
      expect(veil, findsNothing);

      await tester.pumpWidget(const SizedBox());
    });

    onBench('est tout noir à l’écran quand le saut part de lui-même',
        (tester, bench) async {
      await tester.pumpWidget(MaterialApp(
        home: IntroFadeVeil(fade: bench.fade),
      ));
      bench.enterIntro();
      expect(await opacityAtDeparture(tester, bench), 1);
      await tester.pumpWidget(const SizedBox());
    });

    onBench('est tout noir à l’écran quand la pastille pressée fait partir le '
        'saut', (tester, bench) async {
      await tester.pumpWidget(MaterialApp(
        home: IntroFadeVeil(fade: bench.fade),
      ));
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 1));
      bench.press();
      expect(await opacityAtDeparture(tester, bench), 1);
      await tester.pumpWidget(const SizedBox());
    });

    onBench('se ferme plus vite quand la pastille est pressée en plein fondu',
        (tester, bench) async {
      await tester.pumpWidget(MaterialApp(
        home: IntroFadeVeil(fade: bench.fade),
      ));
      bench.enterIntro();
      await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity(tester), inExclusiveRange(0, 0.3));
      bench.press();
      expect(await opacityAtDeparture(tester, bench), 1);
      await tester.pumpWidget(const SizedBox());
    });

    onBench('reste noir jusqu’à l’image d’arrivée, puis se lève',
        (tester, bench) async {
      await tester.pumpWidget(MaterialApp(
        home: IntroFadeVeil(fade: bench.fade),
      ));
      bench.enterIntro();
      bench.play(25);
      expect(await opacityAtDeparture(tester, bench), 1);
      for (var i = 0; i < 20; i++) {
        bench.play(100);
        await tester.pump(const Duration(milliseconds: 100));
        expect(opacity(tester), 1);
      }
      bench.play(100.2);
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
