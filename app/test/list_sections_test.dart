import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/watch_list.dart';
import 'package:onyx/providers/auth_provider.dart';
import 'package:onyx/providers/watch_lists_provider.dart';
import 'package:onyx/screens/lists/hooks/drag_auto_scroll.dart';
import 'package:onyx/screens/lists/hooks/layout_shift.dart';
import 'package:onyx/screens/lists/list_detail_screen.dart';
import 'package:onyx/screens/lists/list_detail_view.dart';
import 'package:onyx/screens/lists/list_drop_target.dart';
import 'package:onyx/screens/lists/list_order_store.dart';
import 'package:onyx/screens/lists/widgets/list_detail_actions.dart';
import 'package:onyx/screens/lists/widgets/list_drag_tile.dart';
import 'package:onyx/screens/lists/widgets/list_item_card.dart';
import 'package:onyx/screens/lists/widgets/list_organize_bar.dart';
import 'package:onyx/screens/lists/widgets/list_section_header.dart';
import 'package:onyx/screens/player/widgets/onyx/onyx_capsule_button.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/widgets/global/onyx_dialog.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/notice_bench.dart';
import 'test_doubles.dart';

/// Une liste se range par catégories et dans un ordre choisi à la main, et son
/// tri se lit dans les deux sens (ADR
/// 2026-12-06-fytroz-les-listes-se-rangent-par-categories).

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

Map<String, Object?> _item(
  int id,
  String title, {
  int section = 0,
  int position = 0,
  bool watched = false,
  String date = '2000-01-01',
}) =>
    {
      'id': id,
      'media_type': 'movie',
      'tmdb_id': 100 + id,
      'title': title,
      'poster_url': '',
      'release_date': date,
      'added_at': '2026-10-${10 + id}T20:00:00Z',
      'media_id': 70 + id,
      'watched': watched,
      'section_id': section,
      'position': position,
      'media': {
        'id': 70 + id,
        'type': 'movie',
        'title': title,
        'file_path': '/m/$id.mkv',
        'versions': <Object>[],
      },
    };

WatchListItem _parsed(Map<String, Object?> json) =>
    WatchListItem.fromJson(json);

/// Un serveur qui tient la liste 2 et ses catégories comme le vrai : mêmes
/// routes, même règle de rangement. [requests] garde ce qu'on lui a écrit ;
/// [refuse] lui fait refuser les écritures.
class _Server {
  _Server({this.canEdit = true, this.sections = true});

  final bool canEdit;

  /// Le serveur annonce `watch_list_sections`.
  final bool sections;
  final List<String> requests = [];
  bool refuse = false;

  final List<Map<String, Object?>> _sections = [
    {'id': 10, 'name': 'Phase 1', 'position': 1},
    {'id': 11, 'name': 'Phase 2', 'position': 2},
  ];
  final List<Map<String, Object?>> _items = [
    _item(1, 'Iron Man', section: 10, position: 1, watched: true, date: '2008'),
    _item(2, 'Thor', section: 10, position: 2, date: '2011'),
    _item(3, 'Avengers', section: 10, position: 3, date: '2012'),
    _item(4, 'Iron Man 3', section: 11, position: 1, date: '2013'),
    _item(5, 'Deadpool', position: 5, date: '2016'),
  ];

  int _nextSection = 12;

  Map<String, Object?> get _list => {
        'id': 2,
        'kind': 'custom',
        'name': 'Marvel',
        'description': '',
        'is_shared': false,
        'is_mine': canEdit,
        'can_edit': canEdit,
        'owner': {'id': 1, 'username': 'alice'},
        'item_count': _items.length,
        'posters': <String>[],
        'updated_at': '2026-10-19T20:00:00Z',
        'watched_count': 1,
        'on_server_count': _items.length,
      };

  List<int> _ids(int section) => [
        for (final i in [..._items]..sort(
            (a, b) => (a['position'] as int).compareTo(b['position'] as int)))
          if (i['section_id'] == section) i['id'] as int
      ];

  /// `placeItems` du serveur.
  void _place(int section, List<int> moved) {
    final order = [
      for (final id in _ids(section))
        if (!moved.contains(id)) id,
      ...moved,
    ];
    for (final item in _items) {
      final at = order.indexOf(item['id'] as int);
      if (at >= 0) {
        item['section_id'] = section;
        item['position'] = at + 1;
      }
    }
  }

  ResponseBody _handle(RequestOptions options) {
    final path = options.uri.path;
    final body = options.data;
    if (options.method != 'GET') {
      requests.add('${options.method} $path'
          '${body == null ? '' : ' ${jsonEncode(body)}'}');
      if (refuse) return _json({'error': 'Le serveur a dit non'}, 409);
    }
    if (path == '/api/lists/2/sections' && options.method == 'POST') {
      final section = {
        'id': _nextSection++,
        'name': (body as Map)['name'],
        'position': _sections.length + 1,
      };
      _sections.add(section);
      return _json(section, 201);
    }
    if (path == '/api/lists/2/sections' && options.method == 'PUT') {
      final order = [...(body as Map)['section_ids'] as List];
      _sections.sort((a, b) => order.indexOf(a['id']) - order.indexOf(b['id']));
      for (final (i, section) in _sections.indexed) {
        section['position'] = i + 1;
      }
      return _json({'status': 'ok'});
    }
    if (path.startsWith('/api/lists/2/sections/')) {
      final id = int.parse(path.split('/').last);
      if (options.method == 'DELETE') {
        _place(0, _ids(id));
        _sections.removeWhere((s) => s['id'] == id);
      } else {
        _sections.firstWhere((s) => s['id'] == id)['name'] =
            (body as Map)['name'];
      }
      return _json({'status': 'ok'});
    }
    if (path == '/api/lists/2/items' && options.method == 'PUT') {
      _place((body as Map)['section_id'] as int,
          [...(body['item_ids'] as List).cast<int>()]);
      return _json({'status': 'ok'});
    }
    return switch (path) {
      '/api/ping' => _json({
          'status': 'ok',
          'capabilities': [
            'watch_lists',
            'watch_list_members',
            if (sections) 'watch_list_sections',
          ],
        }),
      '/api/lists' => _json({
          'mine': [if (canEdit) _list],
          'shared': [if (!canEdit) _list],
        }),
      '/api/lists/2' => _json({
          ..._list,
          'items': _items,
          'sections': sections ? _sections : <Object>[],
          'members': <Object>[],
        }),
      _ => _json({'error': 'unexpected'}, 404),
    };
  }

  late final ApiClient api = ApiClient(
      httpClient: Dio()..httpClientAdapter = Adapter(_handle));
}

/// La liste telle qu'on la lit : « Phase 1[Iron Man,Thor] -[Deadpool] ».
String _layout(WatchListDetail detail) => [
      for (final g in groupListItems(
        detail.sections,
        arrangeListItems(detail.items, order: WatchListOrder.manual),
        all: detail.items,
        keepEmpty: true,
      ))
        '${g.section?.name ?? '-'}[${g.items.map((i) => i.title).join(',')}]',
    ].join(' ');

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUp(NoticeBench.reset);

  group('ranger sous les catégories', () {
    const sections = [
      WatchListSection(id: 10, name: 'Phase 1', position: 1),
      WatchListSection(id: 11, name: 'Phase 2', position: 2),
      WatchListSection(id: 12, name: 'Phase 3', position: 3),
    ];
    final items = [
      _parsed(_item(1, 'Iron Man', section: 10, position: 2, watched: true)),
      _parsed(_item(2, 'Thor', section: 10, position: 1)),
      _parsed(_item(3, 'Iron Man 3', section: 11, position: 1)),
      _parsed(_item(4, 'Deadpool', position: 9)),
    ];

    List<String> read(List<WatchListGroup> groups) => [
          for (final g in groups)
            '${g.section?.name ?? '-'}[${g.items.map((i) => i.title).join(',')}]'
        ];

    test('les catégories dans leur ordre, puis ce qui n’en a pas', () {
      final shown = arrangeListItems(items, order: WatchListOrder.manual);
      expect(read(groupListItems(sections, shown, all: items)),
          ['Phase 1[Thor,Iron Man]', 'Phase 2[Iron Man 3]', '-[Deadpool]']);
    });

    test('une catégorie vide ne se montre qu’à qui range la liste', () {
      final shown = arrangeListItems(items, order: WatchListOrder.manual);
      expect(
          read(groupListItems(sections, shown, all: items, keepEmpty: true)),
          contains('Phase 3[]'));
    });

    test('le tri range à l’intérieur de chaque catégorie', () {
      final shown = arrangeListItems(items,
          order: const WatchListOrder(WatchListSort.title, ascending: true));
      expect(read(groupListItems(sections, shown, all: items)).first,
          'Phase 1[Iron Man,Thor]');
    });

    test('l’en-tête compte toute la catégorie, quel que soit l’onglet', () {
      final shown = arrangeListItems(items, filter: WatchListFilter.toWatch);
      final first = groupListItems(sections, shown, all: items).first;
      expect(first.items.map((i) => i.title), ['Thor']);
      expect(first.total, 2);
      expect(first.watched, 1);
    });

    test('une liste sans catégorie reste une seule grille', () {
      final groups = groupListItems(const [], items, all: items);
      expect(groups, hasLength(1));
      expect(groups.single.section, isNull);
      expect(groups.single.items, hasLength(4));
    });

    test('un titre d’une catégorie disparue se lit hors catégorie', () {
      final groups = groupListItems([sections.first], items, all: items);
      expect(read(groups).last, '-[Iron Man 3,Deadpool]');
    });
  });

  group('lâcher un titre glissé', () {
    final items = [
      _parsed(_item(1, 'A', section: 10, position: 1)),
      _parsed(_item(2, 'B', section: 10, position: 2)),
      _parsed(_item(3, 'C', section: 10, position: 3)),
      _parsed(_item(4, 'D', section: 11, position: 1)),
    ];

    test('il se pose devant le titre visé', () {
      expect(dropOrder(items, movedId: 1, sectionId: 10, beforeId: 3),
          [2, 1, 3]);
      expect(dropOrder(items, movedId: 3, sectionId: 10, beforeId: 1),
          [3, 1, 2]);
      expect(dropOrder(items, movedId: 4, sectionId: 10, beforeId: 2),
          [1, 4, 2, 3]);
    });

    test('sans titre visé, il va à la fin de la catégorie', () {
      expect(dropOrder(items, movedId: 1, sectionId: 11), [4, 1]);
      expect(dropOrder(items, movedId: 1, sectionId: 10), [2, 3, 1]);
    });

    test('la page défile quand le pointeur approche d’un bord', () {
      expect(DragAutoScroll.speedAt(500, 1000), 0);
      expect(DragAutoScroll.speedAt(0, 1000), -1);
      expect(DragAutoScroll.speedAt(1000, 1000), 1);
      expect(DragAutoScroll.speedAt(48, 1000), closeTo(-0.5, 0.01));
    });
  });

  group('où tombe un titre glissé', () {
    // Deux catégories l'une sous l'autre, puis « Sans catégorie ». La
    // première a deux rangées de deux affiches et une troisième entamée.
    const tile = Size(100, 150);
    Rect at(int column, double top) =>
        Offset(20.0 + column * 110, top) & tile;
    final zones = [
      DropZone(sectionId: 10, top: 0, itemIds: const [
        1,
        2,
        3,
        4,
        5
      ], tiles: {
        1: at(0, 50),
        2: at(1, 50),
        3: at(0, 210),
        4: at(1, 210),
        5: at(0, 370),
      }),
      DropZone(
          sectionId: 11,
          top: 540,
          itemIds: const [6],
          tiles: {6: at(0, 590)}),
      const DropZone(sectionId: 0, top: 760, itemIds: []),
    ];
    ListDropTarget? drop(Offset at, {int moved = 6, Rect? newSection}) =>
        resolveDrop(
            at: at, movedId: moved, zones: zones, newSection: newSection);

    test('n’importe où dans la catégorie, il y tombe à la fin', () {
      // Sur l'en-tête, à côté de la dernière affiche, sous la grille.
      for (final point in const [
        Offset(300, 20),
        Offset(500, 400),
        Offset(60, 530),
      ]) {
        expect(drop(point),
            const ListDropTarget(sectionId: 10, beforeId: null, afterId: 5),
            reason: '$point');
      }
    });

    test('posé entre deux affiches, il s’y glisse', () {
      // À gauche du milieu d'une affiche : devant elle.
      expect(drop(const Offset(135, 100)),
          const ListDropTarget(sectionId: 10, beforeId: 2));
      expect(drop(const Offset(30, 250)),
          const ListDropTarget(sectionId: 10, beforeId: 3));
      // Passé le milieu de la dernière de la rangée : derrière elle.
      expect(drop(const Offset(200, 100)),
          const ListDropTarget(sectionId: 10, beforeId: 3, afterId: 2));
    });

    test('lâché là où il est déjà, il ne bouge pas', () {
      const stays = ListDropTarget(sectionId: 10, moves: false);
      // Sur lui-même, devant son voisin de droite, derrière celui de gauche.
      expect(drop(const Offset(60, 250), moved: 3), stays);
      expect(drop(const Offset(135, 250), moved: 3), stays);
      expect(drop(const Offset(200, 100), moved: 3), stays);
      // Le dernier de sa catégorie, lâché dans le vide de celle-ci.
      expect(drop(const Offset(500, 30), moved: 5), stays);
    });

    test('sous les catégories, il sort de la sienne', () {
      expect(drop(const Offset(400, 800)),
          const ListDropTarget(sectionId: 0));
      expect(drop(const Offset(400, 5000)),
          const ListDropTarget(sectionId: 0));
      // Au-dessus de tout, c'est la première.
      expect(drop(const Offset(400, -40))?.sectionId, 10);
    });

    test('la bande « Nouvelle catégorie » passe avant les catégories', () {
      const strip = Rect.fromLTWH(20, 700, 600, 48);
      expect(drop(const Offset(300, 720), newSection: strip),
          const ListDropTarget.newSection());
      // Dans l'écart sous la bande, c'est déjà « Sans catégorie ».
      expect(drop(const Offset(300, 757), newSection: strip),
          const ListDropTarget(sectionId: 0));
    });

    test('les catégories pas encore à l’écran ne prennent pas le titre', () {
      // Elles s'empilent au bas de l'écran, à la même hauteur.
      final piled = [
        const DropZone(sectionId: 10, top: 0, itemIds: []),
        const DropZone(sectionId: 11, top: 900, itemIds: []),
        const DropZone(sectionId: 0, top: 900, itemIds: []),
      ];
      expect(
          resolveDrop(at: const Offset(10, 900), movedId: 1, zones: piled)
              ?.sectionId,
          11);
      expect(
          resolveDrop(at: const Offset(10, 899), movedId: 1, zones: piled)
              ?.sectionId,
          10);
    });
  });

  group('le nom proposé à une nouvelle catégorie', () {
    List<WatchListSection> named(List<String> names) => [
          for (final (i, name) in names.indexed)
            WatchListSection(id: i + 1, name: name, position: i + 1)
        ];

    test('il continue la suite de la dernière', () {
      expect(nextSectionName(named(['Phase 1', 'Phase 2'])), 'Phase 3');
      expect(nextSectionName(named(['Saison 9'])), 'Saison 10');
      // Jamais un nom que la liste porte déjà.
      expect(nextSectionName(named(['Phase 2', 'Phase 1'])), 'Phase 3');
    });

    test('sans suite à continuer, il compte les catégories', () {
      expect(nextSectionName(const []), 'Catégorie 1');
      expect(nextSectionName(named(['Marvel'])), 'Catégorie 2');
      expect(nextSectionName(named(['Marvel', 'catégorie 3', 'DC'])),
          'Catégorie 4');
    });
  });

  group('le provider', () {
    Future<WatchListsProvider> open(_Server server) async {
      final provider = WatchListsProvider(server.api);
      addTearDown(provider.dispose);
      await provider.load();
      await provider.loadDetail(2);
      return provider;
    }

    test('un serveur qui range ses listes l’annonce', () async {
      expect((await open(_Server())).supportsSections, isTrue);
      expect((await open(_Server(sections: false))).supportsSections, isFalse);
    });

    test('ranger un titre se voit tout de suite et part au serveur', () async {
      final server = _Server();
      final provider = await open(server);

      final write = provider.arrangeItems(2, 11, [2]);
      // Avant la réponse : l'écran montre déjà le titre à sa place.
      expect(_layout(provider.detail(2)!),
          'Phase 1[Iron Man,Avengers] Phase 2[Iron Man 3,Thor] -[Deadpool]');
      await write;

      expect(server.requests,
          ['PUT /api/lists/2/items {"section_id":11,"item_ids":[2]}']);
      await provider.loadDetail(2);
      expect(_layout(provider.detail(2)!),
          'Phase 1[Iron Man,Avengers] Phase 2[Iron Man 3,Thor] -[Deadpool]');
    });

    test('un refus du serveur remet la liste comme il la tient', () async {
      final server = _Server()..refuse = true;
      final provider = await open(server);

      await expectLater(provider.arrangeItems(2, 11, [2]), throwsA(anything));
      await provider.loadDetail(2);

      expect(_layout(provider.detail(2)!),
          'Phase 1[Iron Man,Thor,Avengers] Phase 2[Iron Man 3] -[Deadpool]');
    });

    test('les catégories se créent, se renomment et changent d’ordre',
        () async {
      final server = _Server();
      final provider = await open(server);

      final created = await provider.createSection(2, 'Phase 3');
      expect(created.name, 'Phase 3');
      expect(provider.detail(2)!.sections.map((s) => s.name),
          ['Phase 1', 'Phase 2', 'Phase 3']);

      final order = provider.orderSections(2, [created.id, 10, 11]);
      expect(provider.detail(2)!.sections.map((s) => s.name),
          ['Phase 3', 'Phase 1', 'Phase 2']);
      await order;
      await provider.renameSection(2, 10, 'Saga');
      await provider.loadDetail(2);

      expect(provider.detail(2)!.sections.map((s) => s.name),
          ['Phase 3', 'Saga', 'Phase 2']);
      expect(server.requests, [
        'POST /api/lists/2/sections {"name":"Phase 3"}',
        'PUT /api/lists/2/sections {"section_ids":[12,10,11]}',
        'PUT /api/lists/2/sections/10 {"name":"Saga"}',
      ]);
    });

    test('supprimer une catégorie garde ses titres, hors catégorie', () async {
      final server = _Server();
      final provider = await open(server);

      final write = provider.deleteSection(2, 10);
      expect(_layout(provider.detail(2)!),
          'Phase 2[Iron Man 3] -[Deadpool,Iron Man,Thor,Avengers]');
      await write;
      await provider.loadDetail(2);

      expect(server.requests, ['DELETE /api/lists/2/sections/10']);
      expect(_layout(provider.detail(2)!),
          'Phase 2[Iron Man 3] -[Deadpool,Iron Man,Thor,Avengers]');
    });
  });

  group('les menus', () {
    WatchList list({bool canEdit = true}) => WatchList(
          id: 2,
          kind: WatchListKind.custom,
          name: 'Marvel',
          description: '',
          isShared: false,
          isMine: canEdit,
          canEdit: canEdit,
          isMember: false,
          memberCount: 0,
          owner: const WatchListOwner(id: 1, username: 'alice'),
          itemCount: 4,
          posters: const [],
        );

    test('« Organiser la liste » ouvre le groupe des titres', () {
      final rows = listMenuItems(list(),
          canInvite: true, hasItems: true, watchedCount: 0, canOrganize: true);
      final organize = rows.firstWhere((r) => r.value == ListAction.organize);
      expect(organize.section, 'Les titres');
      expect(rows.firstWhere((r) => r.value == ListAction.select).section,
          isNull);
    });

    test('rien à organiser sans le droit, ni sur un serveur plus ancien', () {
      for (final rows in [
        listMenuItems(list(canEdit: false),
            canInvite: true,
            hasItems: true,
            watchedCount: 0,
            canOrganize: true),
        listMenuItems(list(),
            canInvite: true, hasItems: true, watchedCount: 0),
      ]) {
        expect(rows.map((r) => r.value), isNot(contains(ListAction.organize)));
      }
    });

    test('« Ranger dans… » demande de pouvoir modifier la liste', () {
      final item = _parsed(_item(1, 'Thor'));
      List<ItemAction> actions({required bool canEdit, bool canFile = true}) =>
          [
            for (final r in itemMenuItems(item,
                canEdit: canEdit, hasOtherLists: false, canFile: canFile))
              r.value
          ];
      expect(actions(canEdit: true), contains(ItemAction.file));
      expect(actions(canEdit: false), isNot(contains(ItemAction.file)));
      expect(actions(canEdit: true, canFile: false),
          isNot(contains(ItemAction.file)));
    });
  });

  group('le tri que la liste retient', () {
    test('par serveur et par liste', () async {
      const byTitle = WatchListOrder(WatchListSort.title, ascending: false);
      await ListOrderStore.write('http://a', 2, byTitle);

      expect(await ListOrderStore.read('http://a', 2), byTitle);
      expect(await ListOrderStore.read('http://a', 3), isNull);
      expect(await ListOrderStore.read('http://b', 2), isNull);
    });

    test('revenir à l’ordre par défaut n’y laisse rien', () async {
      await ListOrderStore.write('http://a', 2, WatchListOrder.manual);
      await ListOrderStore.write('http://a', 2, WatchListOrder.initial);

      expect(await ListOrderStore.read('http://a', 2), isNull);
    });
  });

  group('l’écran', () {
    Future<void> pump(WidgetTester tester, _Server server) async {
      tester.view.physicalSize = const Size(1400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final lists = WatchListsProvider(server.api);
      addTearDown(lists.dispose);
      await tester.runAsync(() async {
        await lists.load();
        await lists.loadDetail(2);
      });
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider<ApiClient>.value(value: server.api),
          ChangeNotifierProvider<WatchListsProvider>.value(value: lists),
          // L'écran lit le droit de demander pour son menu.
          ChangeNotifierProvider<AuthProvider>(
              create: (_) => AuthProvider(server.api)),
        ],
        child: const MaterialApp(home: ListDetailScreen(listId: 2)),
      ));
      await settle(tester);
    }

    testWidgets('chaque catégorie a son en-tête, ses titres et son compte',
        (tester) async {
      await pump(tester, _Server());

      expect(headers(tester), ['Phase 1', 'Phase 2', 'Sans catégorie']);
      expect(find.text('3 titres · 1 vu'), findsOneWidget);
      // Sans tri choisi : les derniers ajouts d'abord, dans chaque catégorie.
      expect(cards(tester),
          ['Avengers', 'Thor', 'Iron Man', 'Iron Man 3', 'Deadpool']);
    });

    testWidgets('un appui sur l’en-tête replie la catégorie', (tester) async {
      await pump(tester, _Server());

      await tester.tap(find.text('Phase 1'));
      await tester.pump();
      expect(cards(tester), ['Iron Man 3', 'Deadpool']);
      expect(find.bySemanticsLabel('Déplier Phase 1'), findsOneWidget);

      await tester.tap(find.text('Phase 1'));
      await tester.pump();
      expect(cards(tester), hasLength(5));
    });

    testWidgets('le tri change de sens, et la liste le retient',
        (tester) async {
      final server = _Server();
      await pump(tester, server);

      await pick(tester, 'Trier : Date d’ajout · Plus récents d’abord', 'Titre');
      expect(cards(tester).take(3), ['Avengers', 'Iron Man', 'Thor']);
      await pick(tester, 'Trier : Titre · A → Z', 'Z → A');
      expect(cards(tester).take(3), ['Thor', 'Iron Man', 'Avengers']);

      // La liste rouverte reprend son tri.
      await tester.pumpWidget(const SizedBox());
      await pump(tester, server);
      expect(cards(tester).take(3), ['Thor', 'Iron Man', 'Avengers']);
      expect(find.byTooltip('Trier : Titre · Z → A'), findsOneWidget);
    });

    testWidgets('l’ordre de la liste n’a pas de sens à inverser',
        (tester) async {
      await pump(tester, _Server());

      await pick(tester, 'Trier : Date d’ajout · Plus récents d’abord',
          'Ordre de la liste');
      expect(cards(tester).take(3), ['Iron Man', 'Thor', 'Avengers']);

      await tester.tap(find.byTooltip('Trier : Ordre de la liste'));
      await tester.pumpAndSettle();
      expect(find.text('Plus anciens d’abord'), findsNothing);
    });

    testWidgets('un serveur sans catégories ne propose ni ordre ni rangement',
        (tester) async {
      await pump(tester, _Server(sections: false));

      expect(find.byType(ListSectionHeader), findsNothing);
      await tester.tap(find.byTooltip('Plus d’actions'));
      await tester.pumpAndSettle();
      expect(find.text('Organiser la liste'), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester
          .tap(find.byTooltip('Trier : Date d’ajout · Plus récents d’abord'));
      await tester.pumpAndSettle();
      expect(find.text('Ordre de la liste'), findsNothing);
    });

    testWidgets('qui lit seulement la liste voit ses catégories sans les ranger',
        (tester) async {
      await pump(tester, _Server(canEdit: false));

      expect(headers(tester), ['Phase 1', 'Phase 2', 'Sans catégorie']);
      expect(find.byTooltip('Plus d’actions'), findsNothing);
    });

    Future<void> organize(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Plus d’actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Organiser la liste'));
      await tester.pumpAndSettle();
    }

    testWidgets('« Organiser » montre toute la liste dans son ordre',
        (tester) async {
      await pump(tester, _Server());
      await organize(tester);

      expect(find.byType(ListOrganizeBar), findsOneWidget);
      expect(find.text('Tous · 5'), findsNothing,
          reason: 'on range tous les titres : pas d’onglet pour en cacher');
      expect(cards(tester),
          ['Iron Man', 'Thor', 'Avengers', 'Iron Man 3', 'Deadpool']);

      await tester.tap(find.text('Terminer'));
      await tester.pumpAndSettle();
      expect(find.byType(ListOrganizeBar), findsNothing);
      // L'ordre de la liste reste le tri : on voit ce qu'on vient de ranger.
      expect(find.byTooltip('Trier : Ordre de la liste'), findsOneWidget);
    });

    testWidgets('les flèches d’un en-tête déplacent la catégorie',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      await tester.tap(find.byTooltip('Descendre Phase 1'));
      await settle(tester);

      expect(server.requests,
          ['PUT /api/lists/2/sections {"section_ids":[11,10]}']);
      expect(headers(tester), ['Phase 2', 'Phase 1', 'Sans catégorie']);
      // La première ne monte pas, la dernière ne descend pas.
      IconButton button(String tooltip) => tester.widget<IconButton>(
          find.ancestor(
              of: find.byTooltip(tooltip), matching: find.byType(IconButton)));
      expect(button('Monter Phase 2').onPressed, isNull);
      expect(button('Descendre Phase 1').onPressed, isNull);
      expect(button('Monter Phase 1').onPressed, isNotNull);
    });

    testWidgets('qui range voit chaque catégorie, et toujours « Sans catégorie »',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);
      // Deadpool rangé, plus rien hors catégorie : le bac reste, pour en
      // ressortir un titre.
      await drag(tester, card('Deadpool'), tester.getCenter(find.text('Phase 2')));

      expect(headers(tester), ['Phase 1', 'Phase 2', 'Sans catégorie']);
      expect(
          find.text('Glissez ici un titre pour le sortir de sa catégorie'),
          findsOneWidget);
    });

    testWidgets('une catégorie se crée sans fenêtre et se nomme sur place',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      await tester.tap(find.widgetWithText(OnyxCapsuleButton, 'Nouvelle catégorie'));
      await settle(tester);

      // Elle existe déjà, sous le nom que la liste appelle, ouvert à la
      // saisie dans son en-tête.
      expect(find.byType(OnyxDialog), findsNothing);
      expect(server.requests, ['POST /api/lists/2/sections {"name":"Phase 3"}']);
      expect(headers(tester),
          ['Phase 1', 'Phase 2', 'Phase 3', 'Sans catégorie']);
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'Phase 3');
      expect(field.controller!.selection,
          const TextSelection(baseOffset: 0, extentOffset: 7),
          reason: 'taper remplace le nom proposé');

      await tester.enterText(find.byType(TextField), 'Saga');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settle(tester);

      expect(find.byType(TextField), findsNothing);
      expect(headers(tester), contains('Saga'));
      expect(server.requests.last,
          'PUT /api/lists/2/sections/12 {"name":"Saga"}');
    });

    testWidgets('un appui sur le nom d’une catégorie le renomme sur place',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      await tester.tap(find.text('Phase 2'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Saga');
      // Toucher ailleurs garde ce qu'on a écrit.
      await tester.tapAt(const Offset(700, 20));
      await settle(tester);

      expect(server.requests, ['PUT /api/lists/2/sections/11 {"name":"Saga"}']);
      expect(headers(tester), ['Phase 1', 'Saga', 'Sans catégorie']);

      // Échap renonce : le nom reste.
      await tester.tap(find.byTooltip('Renommer Phase 1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Autre');
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(server.requests, hasLength(1));
      expect(headers(tester), ['Phase 1', 'Saga', 'Sans catégorie']);
    });

    testWidgets('supprimer une catégorie garde ses titres', (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      // Une catégorie qui a des titres demande avant de partir, et dit qu'ils
      // restent.
      await tester.tap(find.byTooltip('Supprimer Phase 1'));
      await tester.pumpAndSettle();
      expect(
          find.text('Ses 3 titres restent dans la liste, sans catégorie.'),
          findsOneWidget);
      await tester.tap(find.text('Supprimer'));
      await settle(tester);

      expect(headers(tester), ['Phase 2', 'Sans catégorie']);
      expect(cards(tester), hasLength(5));
      expect(server.requests, ['DELETE /api/lists/2/sections/10']);
    });

    testWidgets('lâché n’importe où dans une catégorie, un titre y va à la fin',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      // Loin à droite de la seule affiche de Phase 2 : ni sur une affiche, ni
      // sur l'en-tête.
      final inPhase2 = Offset(1200, tester.getCenter(card('Iron Man 3')).dy);
      await drag(tester, card('Iron Man'), inPhase2);

      expect(server.requests,
          ['PUT /api/lists/2/items {"section_id":11,"item_ids":[4,1]}']);
      expect(cards(tester),
          ['Thor', 'Avengers', 'Iron Man 3', 'Iron Man', 'Deadpool']);
    });

    testWidgets('posé devant une affiche, un titre prend cette place',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      // Sur la moitié gauche de Thor : devant lui.
      final thor = tester.getRect(card('Thor'));
      final gesture = await hold(tester, card('Deadpool'));
      await gesture.moveTo(thor.centerLeft + const Offset(10, 0));
      await tester.pump();
      expect(find.byKey(const ValueKey('drop-mark')), findsOneWidget,
          reason: 'le filet dit où le titre se posera');
      await gesture.up();
      await settle(tester);

      expect(server.requests,
          ['PUT /api/lists/2/items {"section_id":10,"item_ids":[1,5,2,3]}']);
      expect(cards(tester).take(4), ['Iron Man', 'Deadpool', 'Thor', 'Avengers']);
    });

    testWidgets('lâché sous les catégories, un titre sort de la sienne',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      await drag(tester, card('Thor'), const Offset(700, 1380));

      expect(server.requests,
          ['PUT /api/lists/2/items {"section_id":0,"item_ids":[5,2]}']);
      expect(cards(tester).skip(3), ['Deadpool', 'Thor']);
    });

    testWidgets('lâché sur « Nouvelle catégorie », un titre en ouvre une',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      // La bande, sous la dernière catégorie ; le bouton du haut porte le
      // même nom.
      final strip = tester.getCenter(find.text('Nouvelle catégorie').last);
      final gesture = await hold(tester, card('Deadpool'));
      await gesture.moveTo(strip);
      await tester.pump();
      expect(
          find.text('Lâchez ici pour créer une catégorie avec ce titre'),
          findsOneWidget);
      await gesture.up();
      await settle(tester);

      expect(server.requests, [
        'POST /api/lists/2/sections {"name":"Phase 3"}',
        'PUT /api/lists/2/items {"section_id":12,"item_ids":[5]}',
      ]);
      expect(headers(tester),
          ['Phase 1', 'Phase 2', 'Phase 3', 'Sans catégorie']);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          'Phase 3');
    });

    testWidgets('lâché là où il était, un titre ne bouge pas', (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      await drag(tester, card('Thor'),
          tester.getCenter(card('Thor')) + const Offset(20, 10));

      expect(server.requests, isEmpty);
      expect(cards(tester).take(3), ['Iron Man', 'Thor', 'Avengers']);
    });

    testWidgets('au doigt, un court appui saisit l’affiche', (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      final gesture = await tester.startGesture(
          tester.getCenter(card('Deadpool')),
          kind: PointerDeviceKind.touch);
      await tester.pump(ListDragTile.touchDelay + const Duration(milliseconds: 20));
      await gesture.moveBy(const Offset(0, -20));
      await tester.pump();
      await gesture.moveTo(tester.getCenter(find.text('Phase 2')));
      await tester.pump();
      await gesture.up();
      await settle(tester);

      expect(server.requests,
          ['PUT /api/lists/2/items {"section_id":11,"item_ids":[4,5]}']);
    });

    testWidgets('une affiche lâchée rejoint sa place en glissant',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      final gesture = await hold(tester, card('Iron Man'));
      await gesture.moveTo(
          Offset(1200, tester.getCenter(card('Iron Man 3')).dy));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      // Thor a pris la place d'Iron Man, mais se peint encore d'où il vient.
      expect(remaining(tester, 'Thor').dx, greaterThan(50));
      // Iron Man part du pointeur, pas de son ancienne place.
      expect(remaining(tester, 'Iron Man').dx, greaterThan(300));

      await settle(tester);
      expect(remaining(tester, 'Thor'), Offset.zero);
      expect(remaining(tester, 'Iron Man'), Offset.zero);
    });

    testWidgets('lâchée là où elle était, une affiche y revient en glissant',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);

      // Seule hors catégorie : plus loin dans sa rangée, c'est encore sa
      // place.
      final gesture = await hold(tester, card('Deadpool'));
      await gesture.moveTo(Offset(900, tester.getCenter(card('Deadpool')).dy));
      await tester.pump();
      await gesture.up();
      await tester.pump();

      expect(remaining(tester, 'Deadpool').dx, greaterThan(300));
      await settle(tester);
      expect(remaining(tester, 'Deadpool'), Offset.zero);
      expect(server.requests, isEmpty);
    });

    testWidgets('« Ranger dans… » range un titre depuis son menu',
        (tester) async {
      final server = _Server();
      await pump(tester, server);

      await tester.tap(card('Deadpool'), buttons: kSecondaryButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ranger dans…'));
      await tester.pumpAndSettle();
      expect(find.text('Sans catégorie'), findsWidgets);
      await tester.tap(find.text('Phase 2').last);
      await settle(tester);

      expect(server.requests,
          ['PUT /api/lists/2/items {"section_id":11,"item_ids":[5]}']);
      expect(NoticeBench.message, '1 titre rangé dans « Phase 2 »');
    });

    testWidgets('la sélection range plusieurs titres dans l’ordre de la liste',
        (tester) async {
      final server = _Server();
      await pump(tester, server);

      await tester.tap(find.byTooltip('Plus d’actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sélectionner des titres'));
      await tester.pumpAndSettle();
      // Cochés à rebours : ils se rangent quand même dans l'ordre de la liste.
      await tester.tap(card('Avengers'));
      await tester.tap(card('Iron Man'));
      await tester.pump();
      await tester.tap(find.text('Ranger dans…'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Phase 2').last);
      await settle(tester);

      expect(server.requests,
          ['PUT /api/lists/2/items {"section_id":11,"item_ids":[1,3]}']);
      expect(find.text('Tout sélectionner'), findsNothing,
          reason: 'la sélection se ferme une fois les titres rangés');
    });

    testWidgets('un refus du serveur se dit et ne laisse rien de faux',
        (tester) async {
      final server = _Server();
      await pump(tester, server);
      await organize(tester);
      server.refuse = true;

      await tester.tap(find.byTooltip('Descendre Phase 1'));
      await settle(tester);

      expect(find.text('Le serveur a dit non'), findsOneWidget);
      expect(headers(tester), ['Phase 1', 'Phase 2', 'Sans catégorie']);
    });
  });
}

/// Laisse passer les écritures et la relecture de la liste, puis les
/// animations.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

List<String> headers(WidgetTester tester) => [
      for (final h in tester
          .widgetList<ListSectionHeader>(find.byType(ListSectionHeader)))
        h.title
    ];

List<String> cards(WidgetTester tester) => [
      for (final c
          in tester.widgetList<ListItemCard>(find.byType(ListItemCard)))
        c.item.title
    ];

/// Ce qui reste à parcourir à l'affiche [title] pour rejoindre sa place.
Offset remaining(WidgetTester tester, String title) =>
    ShiftedBox.remainingOf(tester.renderObject(
        find.ancestor(of: card(title), matching: find.byType(ShiftedBox))));

/// Saisit une affiche à la souris et la décolle : le glissé est lancé.
Future<TestGesture> hold(WidgetTester tester, Finder what) async {
  final gesture = await tester.startGesture(tester.getCenter(what),
      kind: PointerDeviceKind.mouse);
  await tester.pump();
  await gesture.moveBy(const Offset(30, 0));
  await tester.pump();
  return gesture;
}

/// Glisse une affiche à la souris jusqu'à [to] et l'y lâche.
Future<void> drag(WidgetTester tester, Finder what, Offset to) async {
  final gesture = await hold(tester, what);
  await gesture.moveTo(to);
  await tester.pump();
  await gesture.up();
  await settle(tester);
}

Finder card(String title) => find.byWidgetPredicate(
    (w) => w is ListItemCard && w.item.title == title);

/// Ouvre le menu du bouton à l'infobulle [tooltip] et y choisit [label].
Future<void> pick(WidgetTester tester, String tooltip, String label) async {
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}
