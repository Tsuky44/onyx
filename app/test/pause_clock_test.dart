@TestOn('vm')
library;

import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/player/widgets/pause_clock.dart';
import 'package:onyx/theme/app_theme.dart';

/// L'heure de l'écran de pause se place par l'encre de ses chiffres : ses
/// mesures sont celles de la police embarquée, lues dans son fichier, et le
/// dessin est relu sur l'image. Où elle tombe sur l'écran est dans
/// `pause_info_layout_test.dart`.
void main() {
  final bytes = File('assets/fonts/Manrope-800.ttf').readAsBytesSync();
  final font = _Font(bytes);

  final times = [
    for (var hour = 0; hour < 24; hour++)
      for (var minute = 0; minute < 60; minute++)
        '${hour.toString().padLeft(2, '0')}:'
            '${minute.toString().padLeft(2, '0')}',
  ];

  group('les mesures de la police', () {
    test('le blanc à gauche de chaque chiffre', () {
      for (var digit = 0; digit <= 9; digit++) {
        expect(PauseClock.bearings[digit], closeTo(font.left(digit), 0.0005),
            reason: '$digit');
      }
    });

    test('toutes les heures tiennent dans la largeur, la plus large la remplit',
        () {
      var widest = 0.0;
      var longest = 0.0;
      for (final time in times) {
        final digits = [
          for (final digit in time.replaceAll(':', '').split(''))
            int.parse(digit),
        ];
        // Sans le crénage, qui ne fait que resserrer des chiffres de Manrope.
        final advances =
            digits.fold<double>(0, (sum, digit) => sum + font.advance(digit));
        final tightened = advances + font.advance(_Font.colon);
        longest = math.max(longest, tightened - 5 * PauseClock.tightening);
        widest = math.max(
          widest,
          tightened -
              4 * PauseClock.tightening -
              font.left(digits.first) -
              font.right(digits.last),
        );
      }
      expect(widest, lessThanOrEqualTo(PauseClock.widthFor(1)));
      expect(widest, greaterThan(PauseClock.widthFor(1) - 0.01));
      expect(PauseClock.advance, closeTo(longest, 0.0005));
    });

    test('la hauteur va du haut au bas des chiffres ronds', () {
      var top = 0.0;
      var bottom = 0.0;
      for (var digit = 0; digit <= 9; digit++) {
        top = math.max(top, font.top(digit));
        bottom = math.min(bottom, font.bottom(digit));
      }
      expect(PauseClock.heightFor(1), closeTo(top - bottom, 0.0005));
      expect(
        PauseClock.drop,
        closeTo((font.ascent + font.descent) / 2 - (top + bottom) / 2, 0.0005),
      );
    });

    test('les deux-points remontent au milieu des chiffres', () {
      final digits = (font.top(0) + font.bottom(0)) / 2;
      final colon = (font.top(_Font.colon) + font.bottom(_Font.colon)) / 2;
      expect(PauseClock.colonLift, closeTo(digits - colon, 0.005));
    });
  });

  group('sur l’image', () {
    const frame = ValueKey('frame');
    const size = 200.0;

    setUpAll(() async {
      final loader = FontLoader(AppTheme.fontFamily)
        ..addFont(Future.value(ByteData.sublistView(bytes)));
      await loader.load();
    });

    /// Le rectangle des pixels dessinés, en points.
    Future<Rect> inkOf(WidgetTester tester) async {
      final boundary =
          tester.renderObject<RenderRepaintBoundary>(find.byKey(frame));
      final width = boundary.size.width.round();
      final height = boundary.size.height.round();
      final pixels = await tester.runAsync(() async {
        final image = await boundary.toImage();
        try {
          return await image.toByteData();
        } finally {
          image.dispose();
        }
      });
      var ink = Rect.zero;
      for (var y = 0; y < height; y++) {
        for (var x = 0; x < width; x++) {
          // Rouge, vert, bleu, opacité.
          if (pixels!.getUint8((y * width + x) * 4 + 3) < 64) continue;
          final pixel = Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1);
          ink = ink.isEmpty ? pixel : ink.expandToInclude(pixel);
        }
      }
      return ink;
    }

    for (final time in ['00:00', '20:08', '19:26', '11:11']) {
      testWidgets('$time part de la marge et reste dans sa place, à mi-hauteur',
          (tester) async {
        await tester.pumpWidget(Directionality(
          textDirection: TextDirection.ltr,
          child: RepaintBoundary(
            key: frame,
            child: Center(
              child: DefaultTextStyle(
                style: const TextStyle(fontFamily: AppTheme.fontFamily),
                child: PauseClock(time: time, size: size),
              ),
            ),
          ),
        ));
        final place = tester.getRect(find.byType(PauseClock));
        expect(place.width, closeTo(PauseClock.widthFor(size), 0.01));
        expect(place.height, closeTo(PauseClock.heightFor(size), 0.01));

        final ink = await inkOf(tester);
        expect(ink.left, closeTo(place.left, 2));
        expect(ink.right, lessThanOrEqualTo(place.right + 2));
        expect(ink.center.dy, closeTo(place.center.dy, 2));
        // Ni rétrécie ni agrandie d'une heure à l'autre : des chiffres droits
        // font 0,72 du corps, des ronds 0,75.
        expect(ink.height, inInclusiveRange(size * 0.72 - 2, size * 0.75 + 2));
      });
    }
  });
}

/// Ce qu'il faut d'un fichier TrueType pour mesurer un chiffre, en cadratins.
class _Font {
  _Font(Uint8List bytes) : _data = ByteData.sublistView(bytes) {
    final count = _data.getUint16(4);
    for (var i = 0; i < count; i++) {
      final record = 12 + i * 16;
      final tag = String.fromCharCodes(bytes, record, record + 4);
      _tables[tag] = _data.getUint32(record + 8);
    }
  }

  final ByteData _data;
  final Map<String, int> _tables = {};

  /// « : » suit « 9 » dans la table des caractères : il se mesure comme un
  /// dixième chiffre.
  static const int colon = 10;

  double get ascent => _em(_data.getInt16(_table('hhea') + 4));

  /// Négatif, sous la ligne de base.
  double get descent => _em(_data.getInt16(_table('hhea') + 6));

  double advance(int digit) => _em(_data.getUint16(_metrics(digit)));
  double left(int digit) => _em(_data.getInt16(_metrics(digit) + 2));
  double right(int digit) =>
      advance(digit) - _em(_data.getInt16(_outline(digit) + 6));
  double top(int digit) => _em(_data.getInt16(_outline(digit) + 8));
  double bottom(int digit) => _em(_data.getInt16(_outline(digit) + 4));

  int _table(String tag) => _tables[tag]!;

  double _em(int units) => units / _data.getUint16(_table('head') + 18);

  int _metrics(int digit) => _table('hmtx') + _glyph(digit) * 4;

  /// Le contour d'un chiffre : le nombre de ses tracés, puis sa boîte (gauche,
  /// bas, droite, haut).
  int _outline(int digit) {
    final glyph = _glyph(digit);
    final long = _data.getInt16(_table('head') + 50) == 1;
    final offset = long
        ? _data.getUint32(_table('loca') + glyph * 4)
        : _data.getUint16(_table('loca') + glyph * 2) * 2;
    return _table('glyf') + offset;
  }

  /// Le glyphe d'un chiffre, par la table des caractères au format 4.
  int _glyph(int digit) {
    final code = 0x30 + digit;
    final cmap = _table('cmap');
    var map = -1;
    for (var i = 0; i < _data.getUint16(cmap + 2); i++) {
      final offset = cmap + _data.getUint32(cmap + 4 + i * 8 + 4);
      if (_data.getUint16(offset) == 4) map = offset;
    }
    final segments = _data.getUint16(map + 6) ~/ 2;
    for (var i = 0; i < segments; i++) {
      if (code > _data.getUint16(map + 14 + i * 2)) continue;
      final start = _data.getUint16(map + 16 + (segments + i) * 2);
      final delta = _data.getUint16(map + 16 + (segments * 2 + i) * 2);
      final rangeAt = map + 16 + (segments * 3 + i) * 2;
      final range = _data.getUint16(rangeAt);
      final glyph = range == 0
          ? code
          : _data.getUint16(rangeAt + range + (code - start) * 2);
      return (glyph + delta) & 0xffff;
    }
    throw StateError('la police n’a pas de $digit');
  }
}
