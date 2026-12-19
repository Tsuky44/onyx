import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/player/hooks/screen_time_watch.dart';
import 'package:onyx/utils/screen_time_refusal.dart';

/// Le temps d'écran d'un enfant pendant la lecture
/// (ADR 2026-12-18-fytroz-la-page-de-l-enfant).

DioException _status(int code) {
  final request = RequestOptions(path: '/');
  return DioException(
      requestOptions: request,
      response: Response(requestOptions: request, statusCode: code));
}

/// Une veille face à un serveur dont on choisit la réponse.
class _Bench {
  Object answer = const ScreenTime();
  bool leaving = false;
  int questions = 0;
  final warnings = <int>[];
  final stops = <ScreenTimeOver?>[];

  late final ScreenTimeWatch watch = ScreenTimeWatch(
    read: () async {
      questions++;
      return switch (answer) {
        final Exception failure => throw failure,
        final time => time as ScreenTime,
      };
    },
    isLeaving: () => leaving,
    onEndingSoon: warnings.add,
    onOver: (time) => stops.add(time.over),
  );

  void left(Duration remaining) => answer = ScreenTime(remaining: remaining);
}

void main() {
  late _Bench bench;

  setUp(() => bench = _Bench());
  tearDown(() => bench.watch.dispose());

  testWidgets('cinq minutes avant la fin, un seul avertissement',
      (tester) async {
    bench.left(const Duration(minutes: 6));
    bench.watch.start();
    await tester.pump();
    expect(bench.warnings, isEmpty);

    bench.left(const Duration(minutes: 4, seconds: 40));
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(const Duration(seconds: 30));
    expect(bench.warnings, [5]);

    // Un parent accorde du temps : la fin suivante se dira aussi.
    bench.left(const Duration(minutes: 30));
    await tester.pump(const Duration(seconds: 30));
    bench.left(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 30));
    expect(bench.warnings, [5, 3]);
    bench.watch.dispose();
  });

  testWidgets('la fin prévue est vérifiée à son heure, et n’arrête qu’une fois',
      (tester) async {
    bench.left(const Duration(seconds: 12));
    bench.watch.start();
    await tester.pump();
    expect(bench.questions, 1);

    bench.answer = const ScreenTime(
        over: ScreenTimeOver.bedtime, remaining: Duration.zero);
    await tester.pump(const Duration(seconds: 12));
    expect(bench.stops, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(bench.stops, [ScreenTimeOver.bedtime],
        reason: 'sans attendre les trente secondes');

    await tester.pump(const Duration(minutes: 5));
    expect(bench.questions, 2);
    expect(bench.stops, hasLength(1));
  });

  testWidgets('un temps déjà écoulé au lancement se dit tout de suite',
      (tester) async {
    bench.answer = const ScreenTime(
        over: ScreenTimeOver.day, remaining: Duration.zero);
    bench.watch.start();
    await tester.pump();
    expect(bench.stops, [ScreenTimeOver.day]);
  });

  testWidgets('sans réseau rien ne s’arrête, et la question revient',
      (tester) async {
    bench.answer = Exception('hors ligne');
    bench.watch.start();
    await tester.pump();
    await tester.pump(const Duration(seconds: 30));
    expect(bench.questions, 2);
    expect(bench.stops, isEmpty);
    bench.watch.dispose();
  });

  testWidgets('un serveur sans temps d’écran n’est plus questionné',
      (tester) async {
    bench.answer = _status(404);
    bench.watch.start();
    await tester.pump(const Duration(minutes: 5));
    expect(bench.questions, 1);
  });

  testWidgets('un lecteur qui s’en va n’est plus arrêté', (tester) async {
    bench.left(const Duration(minutes: 1));
    bench.watch.start();
    await tester.pump();
    bench
      ..answer = const ScreenTime(over: ScreenTimeOver.day)
      ..leaving = true;
    await tester.pump(const Duration(minutes: 1));
    expect(bench.stops, isEmpty);
  });

  testWidgets('le message dit pourquoi, et quand ça reprend', (tester) async {
    final tomorrow = DateTime.now().add(const Duration(days: 1));
    late BuildContext context;
    await tester.pumpWidget(MaterialApp(
      home: Builder(builder: (ctx) {
        context = ctx;
        return const SizedBox();
      }),
    ));
    final closed = showScreenTimeOver(
      context,
      ScreenTime(
        over: ScreenTimeOver.day,
        resumesAt: DateTime(tomorrow.year, tomorrow.month, tomorrow.day, 6),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('C’est fini pour aujourd’hui'), findsOneWidget);
    expect(find.textContaining('Reprend demain à'), findsOneWidget);

    await tester.tap(find.text('D’accord'));
    await tester.pumpAndSettle();
    await closed;
    expect(find.text('C’est fini pour aujourd’hui'), findsNothing);
  });

  test('un refus du serveur se dit au parent avec quoi faire', () {
    const lea = AccountRef(id: 3, username: 'Léa');
    expect(screenTimeRefusal(_status(423), child: lea),
        allOf(contains('Léa'), contains('Mes enfants')));
    expect(screenTimeRefusal(_status(423)),
        'Le temps d’écran de ce profil est écoulé.');
    expect(screenTimeRefusal(_status(403), child: lea), isNull);
    expect(screenTimeRefusal(Exception('hors ligne')), isNull);
  });
}
