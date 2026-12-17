import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/native_video_framing.dart';
import 'package:onyx/screens/player/video_display_mode.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_chrome_theme.dart';
import 'package:onyx/screens/player/widgets/pause_clock.dart';
import 'package:onyx/screens/player/widgets/pause_info_layout.dart';
import 'package:onyx/screens/player/widgets/pause_info_veil.dart';

/// Où tombe chaque bloc de l'écran de pause, sur tous les écrans : dans
/// l'image affichée et jamais dans ses bandes noires, sans se chevaucher, dans
/// l'ordre. Deux pannes vues : sur un écran 5:4 l'heure tombait dans la bande
/// noire du haut, et sur un 21:9 tout se tassait en haut.
void main() {
  const windows = [
    // Téléviseur (mis en page sur 1280), 16:9.
    Size(1280, 720), Size(1366, 768), Size(1920, 1080), Size(3840, 2160),
    // 21:9 et 32:9.
    Size(2560, 1080), Size(3440, 1440), Size(3840, 1080), Size(5120, 1440),
    // 5:4, 4:3, 16:10.
    Size(1280, 1024), Size(1918, 1550), Size(1024, 768), Size(1600, 1200),
    Size(1440, 900), Size(2560, 1600),
    // Une fenêtre qu'on rétrécit.
    Size(1000, 700), Size(900, 560), Size(700, 520), Size(500, 400),
    Size(420, 640), Size(360, 220), Size(320, 180), Size(240, 160),
  ];
  const films = [2.39, 2.2, 16 / 9, 4 / 3];
  const contents = {
    'épisode': PauseInfoBlocks(
      episodeLine: true,
      title: true,
      meta: true,
      overview: true,
      next: true,
      endClock: true,
    ),
    'film': PauseInfoBlocks(
      meta: true,
      tagline: true,
      overview: true,
      credits: 2,
      endClock: true,
    ),
    'fiche vide': PauseInfoBlocks(),
  };

  /// Les arrondis de virgule flottante ne sont pas des débordements.
  const slack = 0.01;

  bool inside(Rect inner, Rect outer) =>
      inner.left >= outer.left - slack &&
      inner.top >= outer.top - slack &&
      inner.right <= outer.right + slack &&
      inner.bottom <= outer.bottom + slack;

  void everywhere(
    void Function(
      String name,
      Size window,
      Rect picture,
      PauseInfoLayout layout,
    ) check,
  ) {
    for (final window in windows) {
      for (final film in films) {
        for (final mode in VideoDisplayMode.values) {
          for (final content in contents.entries) {
            for (final textScale in [1.0, 1.3]) {
              final picture =
                  NativeVideoFraming.pictureRect(mode.fit, film, window);
              check(
                '$window, film $film, ${mode.name}, ${content.key}, '
                'texte x$textScale',
                window,
                picture,
                PauseInfoLayout.of(
                  window: window,
                  picture: picture,
                  blocks: content.value,
                  textScale: textScale,
                ),
              );
            }
          }
        }
      }
    }
  }

  Map<String, Rect> rectsOf(PauseInfoLayout layout) => {
        if (layout.clock case final clock?) 'clock': clock,
        for (final slot in layout.slots) slot.block.name: slot.rect,
        if (layout.status case final status?) 'status': status,
        if (layout.next case final next?) 'next': next,
        if (layout.footer case final footer?) 'footer': footer,
      };

  PauseInfoLayout layoutOf(
    Size window,
    double film, {
    VideoDisplayMode mode = VideoDisplayMode.original,
    String content = 'épisode',
  }) =>
      PauseInfoLayout.of(
        window: window,
        picture: NativeVideoFraming.pictureRect(mode.fit, film, window),
        blocks: contents[content]!,
      );

  List<PauseInfoBlock> blocksOf(PauseInfoLayout layout) =>
      [for (final slot in layout.slots) slot.block];

  test('chaque bloc tient dans l’image, jamais dans une bande noire', () {
    everywhere((name, window, picture, layout) {
      for (final MapEntry(:key, value: rect) in rectsOf(layout).entries) {
        if (key == 'footer' && layout.footerInBand) {
          // La barre du temps seule peut descendre, sous l'image et dans la
          // fenêtre.
          expect(rect.top, greaterThanOrEqualTo(picture.bottom), reason: name);
          expect(rect.bottom, lessThanOrEqualTo(window.height), reason: name);
          continue;
        }
        expect(inside(rect, picture), isTrue,
            reason: '$name : $key $rect sort de l’image $picture');
      }
    });
  });

  test('deux blocs ne se chevauchent jamais', () {
    everywhere((name, window, picture, layout) {
      final rects = rectsOf(layout).entries.toList();
      for (var i = 0; i < rects.length; i++) {
        for (var j = i + 1; j < rects.length; j++) {
          final a = rects[i].value.deflate(slack);
          expect(a.overlaps(rects[j].value), isFalse,
              reason: '$name : ${rects[i].key} et ${rects[j].key}');
        }
      }
    });
  });

  test('la fiche se lit de haut en bas, la barre dessous', () {
    everywhere((name, window, picture, layout) {
      final slots = layout.slots;
      for (var i = 1; i < slots.length; i++) {
        expect(slots[i].block.index, greaterThan(slots[i - 1].block.index),
            reason: name);
        expect(slots[i].rect.top,
            greaterThanOrEqualTo(slots[i - 1].rect.bottom - slack),
            reason: name);
      }
      final clock = layout.clock;
      if (clock != null && slots.isNotEmpty) {
        expect(
          slots.first.rect.top - clock.bottom,
          greaterThanOrEqualTo(
              PauseInfoMetrics.clockGap * layout.scale - slack),
          reason: name,
        );
      }
      final footer = layout.footer;
      final body = layout.body;
      if (footer == null || body == null) return;
      expect(footer.top, greaterThan(body.bottom), reason: name);
      expect(slots.last.rect.bottom, closeTo(body.bottom, slack), reason: name);
    });
  });

  test('la carte de l’épisode suivant finit avec la fiche, à droite', () {
    var seen = 0;
    everywhere((name, window, picture, layout) {
      final next = layout.next;
      final footer = layout.footer;
      if (next == null || footer == null) return;
      seen++;
      expect(next.bottom, closeTo(layout.body!.bottom, slack), reason: name);
      expect(next.right, closeTo(footer.right, slack), reason: name);
      expect(next.center.dx, greaterThan(picture.center.dx), reason: name);
      expect(next.top, greaterThan(layout.status!.bottom), reason: name);
    });
    expect(seen, greaterThan(0));
  });

  test('« En pause » est en haut à droite de l’image', () {
    everywhere((name, window, picture, layout) {
      final status = layout.status;
      if (status == null) return;
      expect(status.center.dx, greaterThan(picture.center.dx), reason: name);
      expect(status.bottom, lessThan(layout.footer!.top), reason: name);
      for (final slot in layout.slots) {
        expect(slot.rect.right, lessThan(status.left), reason: name);
      }
      if (layout.clock case final clock?) {
        expect(clock.right, lessThan(status.left), reason: name);
      }
    });
  });

  test('la barre reste sur l’image quand elle remplit l’écran', () {
    everywhere((name, window, picture, layout) {
      if (picture.bottom < window.height - 1) return;
      expect(layout.footerInBand, isFalse, reason: name);
    });
  });

  test('un écran ordinaire porte toute la fiche et l’épisode suivant', () {
    const full = [
      PauseInfoBlock.mark,
      PauseInfoBlock.episodeLine,
      PauseInfoBlock.title,
      PauseInfoBlock.meta,
      PauseInfoBlock.overview,
    ];
    for (final window in windows.take(14)) {
      for (final film in films) {
        final layout = layoutOf(window, film);
        final reason = '$window, film $film';
        expect(blocksOf(layout), full, reason: reason);
        expect(layout.clock, isNotNull, reason: reason);
        expect(layout.next, isNotNull, reason: reason);
        expect(layout.statusLines, 3, reason: reason);
        expect(layout.footerInBand, isFalse, reason: reason);
        expect(layout.showHint, isTrue, reason: reason);
      }
    }
  });

  test('un film montre aussi son accroche et son générique', () {
    expect(blocksOf(layoutOf(const Size(1920, 1080), 2.39, content: 'film')), [
      PauseInfoBlock.mark,
      PauseInfoBlock.meta,
      PauseInfoBlock.tagline,
      PauseInfoBlock.overview,
      PauseInfoBlock.credits,
    ]);
  });

  test('les tailles suivent l’image, pas la fenêtre', () {
    // Le même film à la même taille, sur un écran 16:9 et sur un 5:4.
    final wide = layoutOf(const Size(1280, 720), 16 / 9);
    final square = layoutOf(const Size(1280, 1024), 16 / 9);
    expect(square.scale, closeTo(wide.scale, 0.001));
    expect(square.clockSize, closeTo(wide.clockSize, 0.01));
    // De la marge du texte au bord droit de son cadre, pour « 00:00 ».
    expect(wide.clockSize, closeTo(159.01, 0.01));
    // Sur un grand écran tout grandit, moins vite que l'image.
    final huge = layoutOf(const Size(3440, 1440), 2.39);
    expect(huge.scale, greaterThan(1.8));
    expect(huge.clockSize, greaterThan(wide.clockSize * 1.8));
  });

  test('un film large sur un téléviseur garde des textes lisibles', () {
    // 535 de haut sur 1280 : des bandes ne doivent pas rapetisser le texte.
    expect(layoutOf(const Size(1280, 720), 2.39).scale, greaterThan(0.95));
  });

  test('une image trop fine rend la barre à la bande noire du bas', () {
    final layout = layoutOf(const Size(900, 560), 2.39);
    expect(layout.footerInBand, isTrue);
    // La fiche, elle, n'a rien perdu.
    expect(blocksOf(layout), contains(PauseInfoBlock.overview));
  });

  test('sur une image qui rapetisse, les blocs s’effacent dans l’ordre', () {
    // Ce qui part en premier est en tête.
    const order = [
      'overview',
      'meta',
      'episodeLine',
      'title',
      'clock',
      'mark',
    ];
    var gone = 0;
    for (var width = 1600; width >= 160; width -= 1) {
      final layout = layoutOf(Size(width.toDouble(), width * 9 / 16), 16 / 9);
      final kept = rectsOf(layout).keys;
      final missing = [
        for (final block in order)
          if (!kept.contains(block)) block,
      ];
      expect(missing, order.take(missing.length), reason: 'à $width de large');
      expect(missing.length, greaterThanOrEqualTo(gone),
          reason: 'à $width de large, un bloc est revenu');
      gone = missing.length;
    }
    // Tout est parti, la barre comprise dans les plus petites.
    expect(gone, order.length);
  });

  test('l’accroche et le générique d’un film partent avant son résumé', () {
    for (var width = 1600; width >= 160; width -= 1) {
      final kept = blocksOf(layoutOf(
        Size(width.toDouble(), width * 9 / 16),
        16 / 9,
        content: 'film',
      ));
      if (!kept.contains(PauseInfoBlock.overview)) {
        expect(kept, isNot(contains(PauseInfoBlock.tagline)));
        expect(kept, isNot(contains(PauseInfoBlock.credits)));
      }
    }
  });

  test('une image sans place ne fait rien déborder', () {
    final layout = PauseInfoLayout.of(
      window: Size.zero,
      picture: Rect.zero,
      blocks: contents['épisode']!,
    );
    expect(rectsOf(layout), isEmpty);
  });

  group('l’heure', () {
    test('est dans le cadre tracé sur l’image, contre la marge du texte', () {
      var seen = 0;
      everywhere((name, window, picture, layout) {
        final clock = layout.clock;
        if (clock == null) return;
        seen++;
        // Le tracé de l'utilisateur, en fractions de l'image. Sa gauche n'en
        // est pas : c'est la marge, plafonnée, qui la donne.
        expect(clock.top,
            greaterThanOrEqualTo(picture.top + picture.height * 0.053 - slack),
            reason: name);
        expect(clock.bottom,
            lessThanOrEqualTo(picture.top + picture.height * 0.41 + slack),
            reason: name);
        expect(clock.right,
            lessThanOrEqualTo(picture.left + picture.width * 0.391 + slack),
            reason: name);
        expect(clock.left, closeTo(layout.footer!.left, slack), reason: name);
        // Sa place est celle de ses chiffres, sans déformation.
        expect(clock.width, closeTo(PauseClock.widthFor(layout.clockSize), slack),
            reason: name);
        expect(
            clock.height, closeTo(PauseClock.heightFor(layout.clockSize), slack),
            reason: name);
        expect(layout.clockSize, greaterThan(0), reason: name);
      });
      expect(seen, greaterThan(0));
    });

    test('remplit son cadre, et y est centrée en hauteur', () {
      for (final window in const [
        Size(1280, 720),
        Size(1909, 1110),
        Size(1920, 1080),
        Size(2560, 1080),
        Size(1918, 1550),
        Size(3440, 1440),
      ]) {
        final picture = NativeVideoFraming.pictureRect(
            VideoDisplayMode.original.fit, 16 / 9, window);
        final clock = layoutOf(window, 16 / 9).clock!;
        expect(clock.right, closeTo(picture.left + picture.width * 0.39, slack),
            reason: '$window');
        expect(clock.center.dy,
            closeTo(picture.top + picture.height * (0.053 + 0.41) / 2, slack),
            reason: '$window');
      }
    });

    test('est plus grande qu’un cinquième de l’image, 4:3 excepté', () {
      // Sa taille d'avant son cadre. Une image 4:3 a un cadre plus étroit.
      for (final window in windows.take(14)) {
        for (final film in films.take(3)) {
          final picture = NativeVideoFraming.pictureRect(
              VideoDisplayMode.original.fit, film, window);
          expect(layoutOf(window, film).clockSize,
              greaterThan(picture.height * 0.2),
              reason: '$window, film $film');
        }
      }
    });

    test('rapetisse quand la fiche monte, sans passer la marge du haut', () {
      // Un film large sur un téléviseur : la fiche arrive dans le cadre.
      const window = Size(1280, 720);
      final layout = layoutOf(window, 2.39);
      final clock = layout.clock!;
      expect(layout.clockSize, lessThan(layoutOf(window, 16 / 9).clockSize));
      expect(clock.top, closeTo(layout.status!.top, slack));
      expect(layout.slots.first.rect.top - clock.bottom,
          closeTo(PauseInfoMetrics.clockGap * layout.scale, slack));
      // Le texte agrandi la rapetisse encore, sans l'effacer.
      final larger = PauseInfoLayout.of(
        window: window,
        picture: NativeVideoFraming.pictureRect(
            VideoDisplayMode.original.fit, 2.39, window),
        blocks: contents['épisode']!,
        textScale: 1.3,
      );
      expect(larger.clockSize, lessThan(layout.clockSize));
      expect(larger.clockSize, greaterThan(0));
    });

    test('sur la capture, remplit le tracé et laisse le reste à sa place', () {
      // La capture de l'utilisateur, en pixels : l'image y commence à (-2, 8),
      // et le cadre rouge y est tracé.
      const traced = Rect.fromLTRB(54, 59, 747, 455);
      final layout = PauseInfoLayout.of(
        window: const Size(1909, 1110),
        picture: const Rect.fromLTWH(-2, 8, 1918, 1078.875),
        blocks: contents['épisode']!,
      );
      final clock = layout.clock!;
      expect(inside(clock, traced), isTrue, reason: '$clock');
      expect(clock.right, greaterThan(traced.right - 2));
      expect(clock.center.dy, closeTo(traced.center.dy, 1.5));
      expect(layout.clockSize, closeTo(238.26, 0.1));

      // Ce que l'écran montrait avant que l'heure ne bouge.
      const before = {
        'mark': Rect.fromLTRB(93.9, 486.516, 941.25, 587.139),
        'episodeLine': Rect.fromLTRB(93.9, 605.675, 941.25, 630.675),
        'title': Rect.fromLTRB(93.9, 638.619, 941.25, 726.619),
        'meta': Rect.fromLTRB(93.9, 739.859, 941.25, 767.859),
        'overview': Rect.fromLTRB(93.9, 783.746, 941.25, 919.746),
        'status': Rect.fromLTRB(1555.303, 83.521, 1820.1, 180.409),
        'next': Rect.fromLTRB(1369.945, 769.379, 1820.1, 919.746),
        'footer': Rect.fromLTRB(93.9, 954.17, 1820.1, 1011.354),
      };
      final now = rectsOf(layout)..remove('clock');
      expect(now.keys, unorderedEquals(before.keys));
      for (final MapEntry(:key, value: rect) in before.entries) {
        expect(now[key]!.left, closeTo(rect.left, slack), reason: key);
        expect(now[key]!.top, closeTo(rect.top, slack), reason: key);
        expect(now[key]!.right, closeTo(rect.right, slack), reason: key);
        expect(now[key]!.bottom, closeTo(rect.bottom, slack), reason: key);
      }
    });
  });

  group('le voile', () {
    /// Le contraste d'un texte blanc d'opacité [alpha] posé sur une image
    /// toute blanche, sous un voile d'opacité [veil] : le pire cas.
    double contrastOnWhite(double veil, double alpha) {
      double linear(double v) => v <= 0.03928
          ? v / 12.92
          : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
      final background = 1 - veil;
      final text = background + (1 - background) * alpha;
      return (linear(text) + 0.05) / (linear(background) + 0.05);
    }

    test('laisse reconnaître l’image : de 55 à 65 % en son centre', () {
      everywhere((name, window, picture, layout) {
        expect(PauseInfoVeil.opacityAt(picture, picture.center),
            inInclusiveRange(0.55, 0.65),
            reason: name);
      });
    });

    test('est plus dense en bas à gauche, derrière la fiche', () {
      everywhere((name, window, picture, layout) {
        final corner = PauseInfoVeil.opacityAt(
            picture, picture.bottomLeft + const Offset(1, -1));
        expect(corner, greaterThan(0.85), reason: name);
        for (final other in [
          picture.topLeft,
          picture.topRight,
          picture.bottomRight,
          picture.center,
        ]) {
          expect(corner, greaterThan(PauseInfoVeil.opacityAt(picture, other)),
              reason: name);
        }
      });
    });

    test('garde les minutes, en gris, lisibles sur une image blanche', () {
      final alpha = PauseClock.minutesColor.a;
      everywhere((name, window, picture, layout) {
        final clock = layout.clock;
        if (clock == null) return;
        // 3 : le seuil d'un grand texte gras.
        for (final point in [
          clock.topLeft,
          clock.topRight,
          clock.bottomLeft,
          clock.bottomRight,
        ]) {
          expect(
            contrastOnWhite(PauseInfoVeil.opacityAt(picture, point), alpha),
            greaterThanOrEqualTo(3),
            reason: name,
          );
        }
      });
    });

    test('garde le contraste de chaque texte sur une image blanche', () {
      final alpha = OnyxChromeTheme.icon.a;
      everywhere((name, window, picture, layout) {
        for (final MapEntry(:key, value: rect) in rectsOf(layout).entries) {
          // La carte a son propre fond ; une bande est noire.
          if (key == 'next') continue;
          if (key == 'footer' && layout.footerInBand) continue;
          for (final point in [
            rect.topLeft,
            rect.topRight,
            rect.bottomLeft,
            rect.bottomRight,
          ]) {
            expect(
              contrastOnWhite(PauseInfoVeil.opacityAt(picture, point), alpha),
              greaterThanOrEqualTo(4.5),
              reason: '$name : $key',
            );
          }
        }
      });
    });
  });
}
