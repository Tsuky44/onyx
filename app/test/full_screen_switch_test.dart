import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/utils/full_screen_switch.dart';

/// Une fenêtre dont le plein écran répond en différé, comme un appel natif.
class _SlowWindow {
  bool fullScreen = false;
  final List<bool> writes = [];

  Future<bool> read() async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    return fullScreen;
  }

  Future<void> write(bool value) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    writes.add(value);
    fullScreen = value;
  }
}

void main() {
  test('deux bascules rapprochées entrent puis sortent, sans se marcher dessus',
      () async {
    final window = _SlowWindow();
    final fullScreen = FullScreenSwitch(read: window.read, write: window.write);

    // Double-clic sur l'image et touche F dans la même seconde : avant la
    // file, les deux lisaient « fenêtre normale » et écrivaient « plein
    // écran », et la seconde demande était perdue.
    await Future.wait([fullScreen.toggle(), fullScreen.toggle()]);

    expect(window.writes, [true, false]);
    expect(window.fullScreen, isFalse);
  });

  test('demander l’état où la fenêtre est déjà n’écrit rien', () async {
    final window = _SlowWindow()..fullScreen = true;
    final fullScreen = FullScreenSwitch(read: window.read, write: window.write);

    await fullScreen.set(true);

    expect(window.writes, isEmpty);
  });

  test('une demande en échec ne bloque pas la suivante', () async {
    var fail = true;
    final window = _SlowWindow();
    final fullScreen = FullScreenSwitch(
      read: window.read,
      write: (value) async {
        if (fail) {
          fail = false;
          throw StateError('canal natif absent');
        }
        await window.write(value);
      },
    );

    await fullScreen.toggle();
    await fullScreen.toggle();

    expect(window.writes, [true]);
    expect(window.fullScreen, isTrue);
  });
}
