@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:onyx/services/notifications/onyx_notifications.dart';

/// Ce que le module natif des notifications instantanées partage avec le Dart
/// (ADR 2026-12-24). Rien ne casse un build quand ça diverge : Android jette
/// en silence un message dont le canal ou l'icône n'existe pas.
void main() {
  const native = '../packages/onyx_push/android/src/main';
  final notifier = File('$native/kotlin/com/projectplayer/onyx_push/'
          'PushNotifier.kt')
      .readAsStringSync();

  test('les canaux sont ceux que l’app crée', () {
    expect(
        notifier,
        contains('CHANNEL_NEW_REQUESTS = '
            '"${OnyxNotifications.requestsChannelId}"'));
    expect(
        notifier,
        contains('CHANNEL_MY_REQUESTS = '
            '"${OnyxNotifications.myRequestsChannelId}"'));
  });

  test('l’icône est celle que le build release garde', () {
    final icon =
        RegExp(r'SMALL_ICON = "(\w+)"').firstMatch(notifier)!.group(1)!;
    expect(File('android/app/src/main/res/raw/keep.xml').readAsStringSync(),
        contains('@drawable/$icon'));
  });

  test('le natif lit chaque champ du message que le serveur écrit', () {
    final service = File('$native/kotlin/com/projectplayer/onyx_push/'
            'OnyxPushService.kt')
        .readAsStringSync();
    final message =
        jsonDecode(File('../contract/push_message.json').readAsStringSync())
            as Map<String, dynamic>;
    for (final field in message.keys.where((key) => key != 'v')) {
      expect(service, contains('"$field"'));
    }
  });

  test('Android sait à qui remettre les messages', () {
    expect(File('$native/AndroidManifest.xml').readAsStringSync(),
        contains('org.unifiedpush.android.connector.PUSH_EVENT'));
  });
}
