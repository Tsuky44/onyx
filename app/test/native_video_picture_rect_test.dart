import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/screens/player/playback/native_video_framing.dart';

/// Où est l'image à l'écran, ses bandes noires exclues : ce sur quoi se posent
/// les blocs de l'écran de pause.
void main() {
  const tv = Size(1280, 720);

  /// Un film 2,39 encodé en 16:9 : ses bandes sont dans le fichier.
  const baked = Rect.fromLTRB(0, 0.128, 1, 0.872);

  void expectRect(Rect actual, Rect expected) {
    expect(actual.left, closeTo(expected.left, 0.5));
    expect(actual.top, closeTo(expected.top, 0.5));
    expect(actual.right, closeTo(expected.right, 0.5));
    expect(actual.bottom, closeTo(expected.bottom, 0.5));
  }

  test('un film large laisse ses bandes en haut et en bas', () {
    expectRect(
      NativeVideoFraming.pictureRect(BoxFit.contain, 2, tv),
      const Rect.fromLTRB(0, 40, 1280, 680),
    );
  });

  test('un film 4:3 laisse ses bandes sur les côtés', () {
    expectRect(
      NativeVideoFraming.pictureRect(BoxFit.contain, 4 / 3, tv),
      const Rect.fromLTRB(160, 0, 1120, 720),
    );
  });

  test('un cadrage qui rogne remplit la fenêtre, sans en sortir', () {
    for (final aspect in [4 / 3, 16 / 9, 2.39]) {
      expectRect(
        NativeVideoFraming.pictureRect(BoxFit.cover, aspect, tv),
        Offset.zero & tv,
      );
    }
    // Remplir la hauteur d'un 4:3 garde ses côtés.
    expectRect(
      NativeVideoFraming.pictureRect(BoxFit.fitHeight, 4 / 3, tv),
      const Rect.fromLTRB(160, 0, 1120, 720),
    );
    expectRect(
      NativeVideoFraming.pictureRect(BoxFit.fitHeight, 2.39, tv),
      Offset.zero & tv,
    );
  });

  test('des bandes incrustées ne sont pas l’image', () {
    // Le moteur qui cadre la zone utile : elle est centrée et entière.
    expectRect(
      NativeVideoFraming.pictureRect(BoxFit.contain, 16 / 9, tv,
          activeArea: baked),
      const Rect.fromLTRB(0, 92.2, 1280, 627.8),
    );
    // Celui qui cadre le fichier : la même, à sa place dans le cadre.
    expectRect(
      NativeVideoFraming.pictureRect(BoxFit.contain, 16 / 9, tv,
          activeArea: baked, framesArea: false),
      const Rect.fromLTRB(0, 92.2, 1280, 627.8),
    );
    // Sur un écran 21:9, le premier l'agrandit et pas le second.
    const ultrawide = Size(2560, 1080);
    final framed = NativeVideoFraming.pictureRect(
        BoxFit.contain, 16 / 9, ultrawide,
        activeArea: baked);
    final whole = NativeVideoFraming.pictureRect(
        BoxFit.contain, 16 / 9, ultrawide,
        activeArea: baked, framesArea: false);
    expect(framed.width, closeTo(2560, 0.5));
    expect(whole.width, closeTo(1920, 0.5));
    expect(whole.height, closeTo(1080 * 0.744, 0.5));
  });

  test('sans image connue, c’est la fenêtre', () {
    expect(NativeVideoFraming.pictureRect(BoxFit.contain, 0, tv),
        Offset.zero & tv);
    expect(
        NativeVideoFraming.pictureRect(BoxFit.contain, 16 / 9, Size.zero)
            .isEmpty,
        isTrue);
  });
}
