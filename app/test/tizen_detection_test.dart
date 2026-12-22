import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/utils/tizen_user_agent.dart';

/// Un téléviseur Samsung (Tizen) n'est reconnu qu'à son agent utilisateur, sa
/// télécommande exige `registerKey` + réécriture de `10009` avant Flutter, et
/// le paquet `.wgt` autonome tourne en `file://` où `Uri.base.origin` lève.
void main() {
  group('agent utilisateur Tizen', () {
    test('les téléviseurs Samsung Tizen sont reconnus', () {
      expect(
        isTizenUserAgent(
          'Mozilla/5.0 (SMART-TV; LINUX; Tizen 6.0) AppleWebKit/537.36 '
          '(KHTML, like Gecko) 76.0.3809.146/6.0 TV Safari/537.36',
        ),
        isTrue,
      );
      expect(
        isTizenUserAgent(
          'Mozilla/5.0 (SMART-TV; LINUX; Tizen 8.0) AppleWebKit/537.36 '
          '(KHTML, like Gecko) 108.0.5359.1/8.0 TV Safari/537.36',
        ),
        isTrue,
      );
    });

    test('les autres navigateurs et téléviseurs ne sont pas pris pour Tizen',
        () {
      expect(
        isTizenUserAgent(
          'Mozilla/5.0 (Web0S; Linux/SmartTV) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/94.0.4606.128 Safari/537.36',
        ),
        isFalse,
      );
      expect(
        isTizenUserAgent(
          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
          '(KHTML, like Gecko) Chrome/141.0.0.0 Safari/537.36',
        ),
        isFalse,
      );
    });
  });

  group('adresse serveur par défaut sur le web', () {
    test('garde l’origine quand la page est servie en http ou https', () {
      expect(
        webDefaultBaseUrl(Uri.parse('http://192.168.1.20:8080/library')),
        'http://192.168.1.20:8080',
      );
      expect(
        webDefaultBaseUrl(Uri.parse('https://onyx.exemple.fr/')),
        'https://onyx.exemple.fr',
      );
    });

    test('renvoie vide depuis un paquet local file:// ou widget:// sans lever',
        () {
      expect(
        webDefaultBaseUrl(Uri.parse('file:///opt/usr/apps/comtsukyon/index.html')),
        '',
      );
      expect(
        webDefaultBaseUrl(Uri.parse('widget://comtsukyon.Onyx/index.html')),
        '',
      );
    });
  });

  group('garde-fous du paquet Tizen', () {
    test('tizen_remote.js se charge synchroniquement avant Flutter', () {
      final html = File('web/index.html').readAsStringSync();
      final remote = html.indexOf('<script src="tizen_remote.js"></script>');
      final flutter = html.indexOf('src="flutter_bootstrap.js"');
      expect(
        remote,
        isNonNegative,
        reason: 'tizen_remote.js doit être chargé sans async ni defer',
      );
      expect(remote, lessThan(flutter));
    });

    test('tizen_remote.js déclare les touches médias et mappe Retour (10009)',
        () {
      final js = File('web/tizen_remote.js').readAsStringSync();
      expect(js, contains('tvinputdevice'));
      expect(js, contains('registerKey'));
      expect(js, contains('10009'));
      expect(js, contains('MediaPlayPause'));
      expect(js, contains('event.repeat'));
    });

    test('tizen_keyboard.js voit les touches avant tizen_remote.js et Flutter',
        () {
      final html = File('web/index.html').readAsStringSync();
      final keyboard =
          html.indexOf('<script src="tizen_keyboard.js"></script>');
      expect(keyboard, isNonNegative);
      expect(keyboard, lessThan(html.indexOf('src="tizen_remote.js"')));
      final js = File('web/tizen_keyboard.js').readAsStringSync();
      expect(js, contains('onyxTizenKeyboard'));
      expect(js, contains('65376'));
      expect(js, contains('65385'));
    });

    test('config.xml déclare le profil TV Samsung et les privilèges requis',
        () {
      final xml = File('tizen/config.xml').readAsStringSync();
      expect(xml, contains('<?xml version="1.0"'));
      expect(xml, contains('name="tv-samsung"'));
      expect(xml, contains('http://tizen.org/privilege/internet'));
      expect(xml, contains('http://tizen.org/privilege/tv.inputdevice'));
      expect(xml, contains('http://developer.samsung.com/privilege/avplay'));
      expect(xml, contains('http://developer.samsung.com/privilege/productinfo'));
      expect(xml, contains('<content src="index.html"/>'));
      expect(File('tizen/icon.png').existsSync(), isTrue);
    });
  });
}
