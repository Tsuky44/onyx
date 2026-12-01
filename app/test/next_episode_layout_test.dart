import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/widgets/next_episode_layout.dart';

/// La vignette de l'épisode qui finit : toujours 16:9, dans l'écran, plus
/// grande qu'avant et jamais sur le bloc de texte, quelle que soit la forme de
/// la fenêtre. Elle prenait celle de la fenêtre, presque carrée en 5:4.
void main() {
  const screens = <String, NextEpisodeLayout>{
    '16:9 Full HD': NextEpisodeLayout(Size(1920, 1080)),
    '16:9 portable': NextEpisodeLayout(Size(1366, 768)),
    '16:9 téléviseur': NextEpisodeLayout(Size(1280, 720)),
    '16:9 fenêtre à 200 %': NextEpisodeLayout(Size(960, 540)),
    '16:10': NextEpisodeLayout(Size(1280, 800)),
    '4:3': NextEpisodeLayout(Size(1024, 768)),
    '5:4': NextEpisodeLayout(Size(1280, 1024)),
    '5:4 de la capture': NextEpisodeLayout(Size(1918, 1550)),
    '21:9': NextEpisodeLayout(Size(2560, 1080)),
    '21:9 large': NextEpisodeLayout(Size(3440, 1440)),
    '32:9': NextEpisodeLayout(Size(5120, 1440)),
    'tablette': NextEpisodeLayout(Size(1180, 820)),
    'petit téléphone couché': NextEpisodeLayout(Size(667, 375)),
    'téléphone couché': NextEpisodeLayout(Size(740, 360)),
    'téléphone 20:9': NextEpisodeLayout(Size(915, 412)),
    'téléphone à encoche': NextEpisodeLayout(
      Size(844, 390),
      insets: EdgeInsets.fromLTRB(47, 0, 47, 21),
    ),
  };

  for (final MapEntry(key: name, value: layout) in screens.entries) {
    final screen = Offset.zero & layout.size;

    test('$name : 16:9, dans l’écran, hors de l’encoche', () {
      final frame = layout.videoFrame;
      expect(frame.width / frame.height, closeTo(16 / 9, 1e-6));
      expect(screen.contains(frame.topLeft), isTrue);
      expect(screen.contains(frame.bottomRight), isTrue);
      expect(frame.right, lessThanOrEqualTo(screen.right - layout.insets.right));
      expect(frame.center.dx, greaterThan(screen.center.dx));
      expect(frame.center.dy, lessThan(screen.center.dy));
    });

    test('$name : elle ne touche pas le bloc de texte', () {
      expect(layout.videoFrame.overlaps(layout.textBlock), isFalse);
    });

    test('$name : assez grande pour lire un générique, et plus qu’avant', () {
      final frame = layout.videoFrame;
      expect(frame.width, greaterThanOrEqualTo(190));
      // L'ancienne : 26 % de l'écran dans les deux sens, moins sa marge.
      final before = Offset.zero &
          Size(layout.size.width * 0.26 - 13.52,
              layout.size.height * 0.26 - 13.52);
      expect(frame.width * frame.height,
          greaterThan(before.width * before.height));
      // Et jamais plus de la moitié de la hauteur.
      expect(frame.height, lessThan(layout.size.height / 2));
    });
  }

  test('en 16:9, un tiers de la largeur', () {
    for (final size in const [Size(1280, 720), Size(1366, 768), Size(1920, 1080)]) {
      final share = NextEpisodeLayout(size).videoFrame.width / size.width;
      expect(share, inInclusiveRange(0.30, 0.34));
    }
  });

  test('un texte système agrandi la fait reculer, pas se faire recouvrir', () {
    const large = TextScaler.linear(1.6);
    for (final layout in screens.values) {
      final scaled = NextEpisodeLayout(
        layout.size,
        insets: layout.insets,
        textScaler: large,
      );
      expect(scaled.textBlock.height, greaterThan(layout.textBlock.height));
      expect(scaled.videoFrame.overlaps(scaled.textBlock), isFalse);
    }
  });

  test('sur un téléviseur, mise en page sur 1280 puis ramenée à l’écran', () {
    final drawn = const NextEpisodeLayout(Size(1280, 720)).videoFrameAt(1.5);
    final native = const NextEpisodeLayout(Size(1920, 1080)).videoFrame;
    expect(drawn.width, closeTo(native.width, 0.01));
    expect(drawn.right, closeTo(native.right, 0.01));
    expect(drawn.top, closeTo(native.top, 0.01));
  });

  test('une fenêtre minuscule ou vide ne casse rien', () {
    for (final size in const [Size.zero, Size(1, 1), Size(200, 120), Size(500, 900)]) {
      final frame = NextEpisodeLayout(size).videoFrame;
      expect(frame.isFinite, isTrue);
      expect(frame.width, lessThanOrEqualTo(size.width));
    }
  });
}
