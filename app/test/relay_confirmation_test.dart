import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/screens/settings/widgets/relay_confirmation.dart';

void main() {
  Future<List<String>> pump(WidgetTester tester, String serverUrl) async {
    final confirmed = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: RelayConfirmation(
          deviceName: 'TV du salon',
          serverUrl: serverUrl,
          onConfirm: confirmed.add,
          onCancel: () => confirmed.add('annulé'),
        ),
      ),
    ));
    return confirmed;
  }

  testWidgets('l’appareil est nommé et l’arnaque annoncée avant tout envoi',
      (tester) async {
    final confirmed = await pump(tester, 'https://onyx.example');
    expect(find.text('Connecter TV du salon ?'), findsOneWidget);
    expect(
        find.textContaining('jamais s’il vous a été envoyé'), findsOneWidget);
    // Une adresse publique marche partout : rien à demander.
    expect(find.byType(TextField), findsNothing);
    expect(confirmed, isEmpty);

    await tester.tap(find.text('Connecter'));
    expect(confirmed, ['https://onyx.example']);
  });

  testWidgets('une adresse de la maison peut être remplacée', (tester) async {
    final confirmed = await pump(tester, 'http://192.168.1.50:8080');
    // Laissée telle quelle, elle convient à un téléviseur de la maison.
    await tester.tap(find.text('Connecter'));
    await tester.enterText(find.byType(TextField), 'https://onyx.example/');
    await tester.tap(find.text('Connecter'));
    expect(confirmed, ['http://192.168.1.50:8080', 'https://onyx.example']);
  });

  testWidgets('annuler n’envoie rien', (tester) async {
    final confirmed = await pump(tester, 'https://onyx.example');
    await tester.tap(find.text('Annuler'));
    expect(confirmed, ['annulé']);
  });
}
