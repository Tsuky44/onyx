import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/subtitle_bitmap_overlay.dart';
import 'package:onyx_player_apple/onyx_player_apple.dart';

/// Un sous-titre image arrive en fractions du canevas du disque : il doit
/// tomber sur l'image à la place que le disque lui donne, et y rester entier.
/// Un PNG d'un point, transparent.
const _pixel =
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==';

void main() {
  OnyxAppleSubtitleBitmap bitmap({
    double top = 0.85,
    double height = 0.1,
    double canvasWidth = 1920,
    double canvasHeight = 1080,
  }) =>
      OnyxAppleSubtitleBitmap(
        png: base64Decode(_pixel),
        left: 0.25,
        top: top,
        width: 0.5,
        height: height,
        canvasWidth: canvasWidth,
        canvasHeight: canvasHeight,
      );

  Rect place(OnyxAppleSubtitleBitmap image, Size video) =>
      SubtitleBitmapOverlay.placementOf(image, video);

  void expectRect(Rect actual, Rect expected) {
    expect(actual.left, closeTo(expected.left, 1e-6));
    expect(actual.top, closeTo(expected.top, 1e-6));
    expect(actual.width, closeTo(expected.width, 1e-6));
    expect(actual.height, closeTo(expected.height, 1e-6));
  }

  test('un canevas de la taille de l’image se pose tel quel', () {
    const expected = Rect.fromLTWH(0.25, 0.85, 0.5, 0.1);
    expectRect(place(bitmap(), const Size(1920, 1080)), expected);
    // Un 4K porte souvent des PGS en 1080p : même forme, même place.
    expectRect(place(bitmap(), const Size(3840, 2160)), expected);
  });

  test('taille inconnue : les fractions valent pour l’image', () {
    const expected = Rect.fromLTWH(0.25, 0.85, 0.5, 0.1);
    expectRect(place(bitmap(), Size.zero), expected);
    expectRect(
      place(bitmap(canvasWidth: 0, canvasHeight: 0), const Size(1920, 804)),
      expected,
    );
  });

  test('un film rogné de ses bandes garde la taille du texte', () {
    // 1080 lignes de canevas sur 810 d'image : 4/3, centré.
    final placed = place(bitmap(top: 0.5), const Size(1920, 810));
    expectRect(placed, const Rect.fromLTWH(0.25, 0.5, 0.5, 0.4 / 3));
  });

  test('une réplique écrite dans la bande du bas remonte dans l’image', () {
    final placed = place(bitmap(top: 0.9), const Size(1920, 810));
    expect(placed.bottom, closeTo(1, 1e-6));
    expect(placed.height, closeTo(0.4 / 3, 1e-6));
  });

  testWidgets('la réplique est peinte à sa taille, pas à un point', (
    tester,
  ) async {
    final bitmaps = ValueNotifier([bitmap()]);
    addTearDown(bitmaps.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 640,
            height: 360,
            child: SubtitleBitmapOverlay(
              bitmaps: bitmaps,
              videoSize: const Size(1920, 1080),
            ),
          ),
        ),
      ),
    );
    final painted = tester.getSize(find.byType(Image));
    expect(painted.width, closeTo(320, 0.01));
    expect(painted.height, closeTo(36, 0.01));
  });
}
