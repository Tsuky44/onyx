import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/server_activity.dart';
import 'package:onyx/screens/settings/widgets/admin/server_meter_row.dart';
import 'package:onyx/theme/app_colors.dart';

Map<String, dynamic> _info(Map<String, dynamic> extra) => {
      'started_at': '2026-12-07T10:00:00Z',
      'library': const <String, dynamic>{},
      ...extra,
    };

Future<LinearProgressIndicator> _bar(WidgetTester tester, Widget row) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: row)));
  await tester.pumpAndSettle();
  return tester.widget(find.byType(LinearProgressIndicator));
}

void main() {
  test('les disques et le processeur se lisent de la réponse du serveur', () {
    final info = ServerInfo.fromJson(_info({
      'cpu_usage': 0.42,
      'disks': [
        {
          'libraries': ['Films', 'Séries'],
          'data': true,
          'total_bytes': 4000,
          'free_bytes': 1000,
        },
      ],
    }));
    expect(info.cpuUsage, 0.42);
    expect(info.disks.single.libraries, ['Films', 'Séries']);
    expect(info.disks.single.holdsData, isTrue);
    expect(info.disks.single.usedFraction, 0.75);
  });

  // Un serveur plus ancien n'envoie ni l'un ni l'autre : la carte garde ses
  // lignes de toujours, sans barre vide qui se lirait comme « 0 % ».
  test('un serveur plus ancien ne donne ni processeur ni disque', () {
    final info = ServerInfo.fromJson(_info({}));
    expect(info.cpuUsage, isNull);
    expect(info.disks, isEmpty);
  });

  testWidgets('un disque se nomme par ce qu’Onyx y range', (tester) async {
    const disk = ServerDisk(
      libraries: ['Films'],
      holdsData: false,
      totalBytes: 4000000000000,
      freeBytes: 1200000000000,
    );
    await _bar(tester, ServerMeterRow.disk(disk));
    expect(find.text('Disque · Films'), findsOneWidget);
    expect(find.textContaining('libres sur'), findsOneWidget);
  });

  testWidgets('la barre vire à l’orange puis au rouge quand ça sature',
      (tester) async {
    expect((await _bar(tester, ServerMeterRow.cpu(0.3))).color,
        AppColors.progress);
    expect(
        (await _bar(tester, ServerMeterRow.cpu(0.8))).color, AppColors.warning);
    expect(
        (await _bar(tester, ServerMeterRow.cpu(0.95))).color, AppColors.error);
    expect(find.text('95 %'), findsOneWidget);
  });
}
