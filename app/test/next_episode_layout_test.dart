import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/widgets/next_episode_layout.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';

/// La page de l'épisode suivant, « face à face » : deux images 16:9, le texte,
/// les boutons, le logo et Retour, dans toutes les formes d'écran. Rien ne se
/// recouvre, rien ne sort, et les maquettes retenues se retrouvent à leurs
/// cotes.
void main() {
  const tv = OnyxChromeMetrics.tv();
  const hand = OnyxChromeMetrics.handheld();
  const tablet = OnyxChromeMetrics.handheld(gutter: 28);

  NextEpisodeLayout screen(
    double width,
    double height, {
    EdgeInsets insets = EdgeInsets.zero,
    OnyxChromeMetrics chrome = const OnyxChromeMetrics.wide(),
    bool backButton = true,
    double windowInset = 0,
    double textScale = 1,
  }) =>
      NextEpisodeLayout(
        Size(width, height),
        insets: insets,
        chrome: chrome,
        backButton: backButton,
        windowInset: windowInset,
        textScaler: TextScaler.linear(textScale),
      );

  final screens = <String, NextEpisodeLayout Function(double textScale)>{
    '16:9 téléviseur': (t) => screen(1280, 720,
        chrome: tv, backButton: false, textScale: t),
    '16:9 Full HD': (t) => screen(1920, 1080, textScale: t),
    '16:9 portable': (t) => screen(1366, 768, textScale: t),
    '16:9 fenêtre à 200 %': (t) => screen(960, 540, textScale: t),
    '16:9 4K': (t) => screen(3840, 2160, textScale: t),
    '16:10': (t) => screen(1280, 800, textScale: t),
    '3:2': (t) => screen(1500, 1000, textScale: t),
    '4:3': (t) => screen(1024, 768, textScale: t),
    '5:4': (t) => screen(1280, 1024, textScale: t),
    '5:4 de la capture': (t) => screen(1918, 1550, textScale: t),
    '21:9': (t) => screen(2560, 1080, textScale: t),
    '21:9 large': (t) => screen(3440, 1440, textScale: t),
    '32:9': (t) => screen(5120, 1440, textScale: t),
    'Mac': (t) => screen(1512, 982, windowInset: 40, textScale: t),
    'Mac en 16:9': (t) => screen(1280, 720, windowInset: 40, textScale: t),
    'tablette': (t) => screen(1180, 820, chrome: tablet, textScale: t),
    'iPad': (t) => screen(1366, 1024,
        chrome: tablet,
        insets: const EdgeInsets.only(top: 24, bottom: 20),
        textScale: t),
    'très petit téléphone couché': (t) =>
        screen(568, 320, chrome: hand, textScale: t),
    'petit téléphone couché': (t) =>
        screen(667, 375, chrome: hand, textScale: t),
    'téléphone couché': (t) => screen(740, 360, chrome: hand, textScale: t),
    'téléphone 20:9': (t) => screen(915, 412, chrome: hand, textScale: t),
    'téléphone à encoche': (t) => screen(844, 390,
        chrome: hand,
        insets: const EdgeInsets.fromLTRB(47, 0, 47, 21),
        textScale: t),
    'fenêtre étroite': (t) => screen(500, 900,
        chrome: const OnyxChromeMetrics.compact(), textScale: t),
  };

  /// Tout ce que la page pose, par son nom.
  Map<String, Rect> placesOf(NextEpisodeLayout layout) => {
        if (layout.backButton case final back?) 'retour': back,
        'logo': layout.logo,
        'vignette': layout.video,
        if (layout.videoLabel case final label?) 'libellé': label,
        'image': layout.image,
        'texte': layout.text,
        'lire': layout.play,
        'plus tard': layout.later,
      };

  for (final MapEntry(key: name, value: build) in screens.entries) {
    for (final textScale in const [1.0, 1.6]) {
      test('$name, texte à $textScale : rien ne se recouvre, rien ne sort', () {
        final layout = build(textScale);
        final page = (Offset.zero & layout.size).inflate(0.01);
        final places = placesOf(layout).entries.toList();
        for (var i = 0; i < places.length; i++) {
          final rect = places[i].value;
          expect(rect.width, greaterThanOrEqualTo(0), reason: places[i].key);
          expect(rect.height, greaterThanOrEqualTo(0), reason: places[i].key);
          expect(rect.left, greaterThanOrEqualTo(page.left),
              reason: places[i].key);
          expect(rect.top, greaterThanOrEqualTo(page.top),
              reason: places[i].key);
          expect(rect.right, lessThanOrEqualTo(page.right),
              reason: places[i].key);
          expect(rect.bottom, lessThanOrEqualTo(page.bottom),
              reason: places[i].key);
          for (var j = i + 1; j < places.length; j++) {
            expect(
              rect.deflate(0.01).overlaps(places[j].value.deflate(0.01)),
              isFalse,
              reason: '${places[i].key} sur ${places[j].key}',
            );
          }
        }
      });
    }

    test('$name : deux images 16:9, la vignette plus petite', () {
      final layout = build(1);
      for (final rect in [layout.video, layout.image]) {
        expect(rect.width / rect.height, closeTo(16 / 9, 1e-6));
      }
      expect(layout.video.width, lessThan(layout.image.width * 0.73));
      expect(layout.video.width, greaterThanOrEqualTo(160));
      expect(layout.video.right, lessThan(layout.image.left));
    });

    test('$name : « Lire » aux deux tiers, à la taille d’un doigt', () {
      final layout = build(1);
      expect(layout.play.width, closeTo(layout.later.width * 2, 0.01));
      expect(layout.play.height, greaterThanOrEqualTo(48));
      expect(layout.later.height, layout.play.height);
      expect(layout.later.width, greaterThanOrEqualTo(96));
      expect(layout.play.right, lessThan(layout.later.left));
      // La grande image se touche aussi : un disque qu'un doigt trouve.
      expect(layout.discSize, greaterThanOrEqualTo(64));
      expect(layout.image.height, greaterThanOrEqualTo(150));
    });

    test('$name : le titre et une ligne de résumé ont leur place', () {
      final layout = build(1);
      final need = layout.labelSize * NextEpisodeLayout.labelLine +
          layout.textGap * 2 +
          layout.titleSize * layout.titleLine +
          layout.overviewSize * layout.overviewLine;
      expect(layout.text.height, greaterThanOrEqualTo(need));
    });
  }

  test('la maquette 16:9, à ses cotes', () {
    final layout = screens['16:9 téléviseur']!(1);
    expect(layout.tall, isFalse);
    expect(layout.logo.topLeft, const Offset(53, 40));
    expect(layout.logo.height, 60);
    expect(layout.backButton, isNull);
    expect(layout.video.left, closeTo(56, 0.5));
    expect(layout.video.top, closeTo(124, 0.5));
    expect(layout.video.width, closeTo(420, 0.5));
    expect(layout.image.right, closeTo(1224, 0.5));
    expect(layout.image.width, closeTo(708, 0.5));
    expect(layout.play.height, 84);
    expect(layout.play.bottom, closeTo(676, 0.5));
    expect(layout.titleSize, 50);
    expect(layout.videoLabel, isNull);
  });

  test('la maquette 5:4, à ses cotes', () {
    final layout = screen(1200, 970);
    expect(layout.tall, isTrue);
    expect(layout.video.width, closeTo(400, 0.5));
    expect(layout.image.width, closeTo(664, 0.5));
    expect(layout.image.top, closeTo(160, 0.5));
    expect(layout.video.bottom, closeTo(layout.image.bottom, 0.01));
    expect(layout.videoLabel!.bottom, lessThan(layout.video.top));
    expect(layout.videoLabel!.top, greaterThan(layout.image.top));
    expect(layout.play.left, closeTo(56, 0.5));
    expect(layout.later.right, closeTo(1144, 0.5));
    expect(layout.play.height, 88);
    expect(layout.later.bottom, closeTo(914, 0.5));
    expect(layout.titleSize, 72);
  });

  test('la vignette : un tiers de la largeur, au format large comme au haut',
      () {
    for (final size in const [Size(1280, 720), Size(1366, 768), Size(1920, 1080)]) {
      final layout = NextEpisodeLayout(size);
      expect(layout.video.width / size.width, inInclusiveRange(0.32, 0.34));
    }
    for (final size in const [Size(1200, 970), Size(1280, 1024), Size(1918, 1550)]) {
      final layout = NextEpisodeLayout(size);
      expect(layout.video.width / size.width, inInclusiveRange(0.33, 0.36));
    }
  });

  test('en 21:9 et en 32:9, la page garde sa forme, centrée', () {
    for (final size in const [Size(2560, 1080), Size(3440, 1440), Size(5120, 1440)]) {
      final layout = NextEpisodeLayout(size);
      expect(layout.tall, isFalse);
      expect(layout.video.left, closeTo(size.width - layout.image.right, 0.5));
      expect(layout.image.right - layout.video.left,
          lessThan(size.height * 1.9));
    }
  });

  test('le logo est à la place du lecteur, à côté de Retour', () {
    final pointer = screen(1920, 1080);
    expect(pointer.logo.left, 32 + 44 + 8);
    expect(pointer.logo.height, 38);
    expect(pointer.backButton!.center.dy, pointer.logo.center.dy);
    final phone = screen(844, 390,
        chrome: hand, insets: const EdgeInsets.fromLTRB(47, 0, 47, 21));
    expect(phone.logo.left, 47 + 16 + 44 + 8);
    expect(phone.logo.height, 28);
    // Les feux d'un Mac le descendent, et le contenu avec lui.
    final mac = screen(1280, 720, windowInset: 40);
    expect(mac.logo.top, 40 + screen(1280, 720).logo.top);
    expect(mac.video.top, greaterThan(mac.logo.bottom));
  });

  test('un texte agrandi fait passer un 16:10 au format haut', () {
    expect(screen(1280, 800).tall, isFalse);
    expect(screen(1280, 800, textScale: 2).tall, isTrue);
    expect(screen(1280, 720, textScale: 2).tall, isFalse);
  });

  test('sur un téléviseur, mise en page sur 1280 puis ramenée à l’écran', () {
    final layout = screens['16:9 téléviseur']!(1);
    final drawn = layout.videoAt(1.5);
    expect(drawn.left, closeTo(layout.video.left * 1.5, 0.01));
    expect(drawn.width, closeTo(630, 0.5));
  });

  test('une fenêtre minuscule ou vide ne casse rien', () {
    for (final size in const [Size.zero, Size(1, 1), Size(200, 120), Size(120, 400)]) {
      for (final rect in placesOf(NextEpisodeLayout(size)).values) {
        expect(rect.isFinite, isTrue, reason: '$size');
        expect(rect.width, greaterThanOrEqualTo(0), reason: '$size');
        expect(rect.height, greaterThanOrEqualTo(0), reason: '$size');
      }
    }
  });

  group('le texte', () {
    /// Un titre de [width] points de large à sa taille de référence (50), dans
    /// une colonne de 400.
    NextEpisodeTextFit fit({
      required double height,
      required double width,
      int overviewLines = 5,
      bool keepOverview = true,
    }) =>
        NextEpisodeTextFit.of(
          height: height,
          titleSize: 50,
          label: 20,
          gap: 12,
          overviewLine: 25,
          overviewLines: overviewLines,
          linesAt: (size) => (width * size / 50 / 400).ceil(),
          lineAt: (size) => size * 1.04,
          keepOverview: keepOverview,
        );

    test('un titre court garde sa taille, le résumé prend le reste', () {
      final text = fit(height: 294, width: 380);
      expect((text.titleSize, text.titleLines), (50, 1));
      expect(text.overviewLines, 5);
    });

    test('un titre de plus de deux lignes rapetisse jusqu’à y tenir', () {
      final text = fit(height: 294, width: 900);
      expect(text.titleLines, 2);
      expect(text.titleSize, lessThan(50));
      expect(text.titleSize, greaterThanOrEqualTo(50 * 0.68));
    });

    test('un titre sans fin est coupé à deux lignes, sans devenir illisible',
        () {
      final text = fit(height: 294, width: 20000);
      expect(text.titleLines, 2);
      expect(text.titleSize, closeTo(50 * 0.68, 0.01));
    });

    test('il rapetisse pour garder deux lignes de résumé', () {
      // Deux lignes à 50 ne laisseraient qu'une ligne de résumé.
      final text = fit(height: 190, width: 500);
      expect(text.overviewLines, greaterThanOrEqualTo(2));
      expect(text.titleSize, lessThan(50));
    });

    test('sur un téléphone couché, le résumé s’efface le premier', () {
      final text = fit(height: 140, width: 500, keepOverview: false);
      expect((text.titleSize, text.titleLines), (50, 2));
      expect(text.overviewLines, 0);
    });

    test('sans résumé, rien ne lui est gardé', () {
      final text = fit(height: 140, width: 500, overviewLines: 0);
      expect((text.titleSize, text.titleLines, text.overviewLines), (50, 2, 0));
    });

    test('il ne dépasse jamais sa place', () {
      for (final height in [60.0, 90.0, 120.0, 200.0, 294.0, 600.0]) {
        for (final width in [100.0, 380.0, 700.0, 1200.0, 9000.0]) {
          final text = fit(height: height, width: width);
          final used = 20 +
              12 +
              text.titleLines * text.titleSize * 1.04 +
              (text.overviewLines > 0 ? 12 + text.overviewLines * 25 : 0);
          expect(used, lessThanOrEqualTo(height + 0.5),
              reason: 'titre de $width dans $height');
        }
      }
    });
  });
}
