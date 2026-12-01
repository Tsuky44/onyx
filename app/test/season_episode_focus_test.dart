import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/models.dart';
import 'package:onyx/screens/library/season_episode_focus.dart';

HomeMediaItem _episode(int number) => HomeMediaItem(
      media: Media(
        id: 100 + number,
        type: MediaType.episode,
        title: 'Épisode $number',
        duration: 2400,
        seasonNumber: 1,
        episodeNumber: number,
        createdAt: DateTime(2026),
      ),
      currentPositionSeconds: 0,
      duration: 2400,
      isFinished: false,
    );

/// Une saison de [count] épisodes, en liste paresseuse comme la page de
/// saison, qui vise l'épisode [target].
class _Season extends StatefulWidget {
  const _Season({required this.count, required this.target});

  final int count;
  final int? target;

  @override
  State<_Season> createState() => _SeasonState();
}

class _SeasonState extends State<_Season> {
  final _scroll = ScrollController();
  late final _focus = SeasonEpisodeFocus(widget.target);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final episodes = [for (var i = 1; i <= widget.count; i++) _episode(i)];
    _focus.reveal(context, _scroll);
    return CustomScrollView(
      controller: _scroll,
      slivers: [
        const SliverToBoxAdapter(child: SizedBox(height: 400)),
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              final episode = episodes[index];
              final tile = SizedBox(
                height: 120,
                child: Text(episode.media.title),
              );
              if (!_focus.matches(episode)) return tile;
              return KeyedSubtree(
                key: _focus.targetKey,
                child: SeasonEpisodeHighlight(child: tile),
              );
            },
            childCount: episodes.length,
          ),
        ),
      ],
    );
  }
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(800, 600);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
  await tester.pumpAndSettle();
}

bool _onScreen(WidgetTester tester, String text) {
  final finder = find.text(text);
  if (finder.evaluate().isEmpty) return false;
  final rect = tester.getRect(finder);
  return rect.top >= 0 && rect.bottom <= 600;
}

void main() {
  testWidgets(
      'la saison ouverte depuis le calendrier défile jusqu’à un épisode pas '
      'encore bâti et le met en évidence', (tester) async {
    await _pump(tester, const _Season(count: 40, target: 31));

    expect(_onScreen(tester, 'Épisode 31'), isTrue);
    expect(find.byType(SeasonEpisodeHighlight), findsOneWidget);
  });

  testWidgets('un épisode absent de la saison laisse la page en haut',
      (tester) async {
    await _pump(tester, const _Season(count: 12, target: 20));

    expect(_onScreen(tester, 'Épisode 1'), isTrue);
    expect(find.byType(SeasonEpisodeHighlight), findsNothing);
  });

  testWidgets('sans épisode visé, la page s’ouvre en haut', (tester) async {
    await _pump(tester, const _Season(count: 40, target: null));

    expect(_onScreen(tester, 'Épisode 1'), isTrue);
    expect(find.byType(SeasonEpisodeHighlight), findsNothing);
  });
}
