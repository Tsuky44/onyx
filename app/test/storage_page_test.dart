import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/models/storage_admin.dart';
import 'package:onyx/screens/settings/pages/storage_page.dart';
import 'package:onyx/screens/settings/storage/storage_bulk_sheet.dart';
import 'package:onyx/screens/settings/storage/storage_delete_dialog.dart';
import 'package:onyx/screens/settings/storage/storage_detail_view.dart';
import 'package:onyx/screens/settings/storage/storage_details_screen.dart';
import 'package:onyx/screens/settings/storage/storage_filter_bar.dart';
import 'package:onyx/screens/settings/storage/storage_filter_panel.dart';
import 'package:onyx/screens/settings/storage/storage_target.dart';
import 'package:onyx/screens/settings/storage/storage_toolbar.dart';
import 'package:onyx/screens/settings/widgets/settings_ui.dart';
import 'package:onyx/services/api_client.dart';
import 'package:onyx/services/media_details_cache.dart';
import 'package:provider/provider.dart';

import 'support/storage_bench.dart';

// La page du gestionnaire de stockage : ce que l'on voit et ce qui part.

const _desktop = Size(1280, 900);
const _phone = Size(320, 700);

/// Une fenêtre trop étroite pour le volet : le détail s'y ouvre en écran.
const _tablet = Size(800, 900);

void main() {
  setUp(MediaDetailsCache.clear);

  Future<StorageFakeApi> pump(
    WidgetTester tester, {
    Size size = _desktop,
    StorageList? list,
    double textScale = 1,
    void Function(StorageFakeApi api)? prepare,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final api = StorageFakeApi(list ?? storageList());
    prepare?.call(api);
    await tester.pumpWidget(Provider<ApiClient>.value(
      value: api,
      child: MaterialApp(
        home: Scaffold(
          body: SettingsLayout(
            isWide: size.width >= 840,
            openSection: (_) {},
            child: const StoragePage(),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    return api;
  }

  /// Le chargement d'une suppression tourne sans fin : on laisse passer du
  /// temps sans attendre que tout se pose.
  Future<void> passTime(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Finder header(String label) => find.descendant(
      of: find.byType(StorageListHeader), matching: find.text(label));

  Finder inDialog(String text) => find.descendant(
      of: find.byType(StorageDeleteDialog), matching: find.text(text));

  Finder inSheet(String text) => find.descendant(
      of: find.byType(StorageBulkSheet), matching: find.text(text));

  bool? headerCheck(WidgetTester tester) => tester
      .widget<StorageCheckbox>(find.descendant(
          of: find.byType(StorageListHeader),
          matching: find.byType(StorageCheckbox)))
      .value;

  bool? trackingCheck(WidgetTester tester) => tester
      .widget<StorageCheckMark>(find.descendant(
          of: find.byType(StorageTrackingChoice),
          matching: find.byType(StorageCheckMark)))
      .value;

  group('la liste', () {
    testWidgets('dit le poids total, celui de chaque type, et les résultats',
        (tester) async {
      await pump(tester);

      expect(find.text('98,0 Go'), findsOneWidget);
      expect(find.text('18,0 Go'), findsOneWidget);
      expect(find.text('80,0 Go'), findsOneWidget);
      expect(find.text('3 résultats · 18,0 Go'), findsOneWidget);
      expect(find.text('3 sur 3 médias'), findsOneWidget);
      expect(shownTitles(tester), ['Alien', 'Brazil', 'Chinatown'],
          reason: 'les films d’abord, le plus lourd en tête');
    });

    testWidgets('ne montre qu’un type à la fois', (tester) async {
      await pump(tester);
      await tester.tap(find.text('Séries'));
      await tester.pumpAndSettle();

      expect(shownTitles(tester), ['Dark']);
      expect(find.text('1 résultat · 80,0 Go'), findsOneWidget);
    });

    testWidgets('se cherche par titre, une pause après la frappe',
        (tester) async {
      await pump(tester);
      await tester.enterText(find.byType(TextField), 'ali');
      await tester.pump(const Duration(milliseconds: 100));
      expect(shownTitles(tester), hasLength(3));
      await tester.pump(const Duration(milliseconds: 300));
      expect(shownTitles(tester), ['Alien']);

      await tester.tap(find.byTooltip('Effacer la recherche'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(shownTitles(tester), hasLength(3));
    });

    testWidgets('se trie en trois temps par une colonne', (tester) async {
      await pump(tester);

      await tester.tap(header('Regardé'));
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Brazil', 'Alien', 'Chinatown'],
          reason: 'décroissant ; jamais regardé en dernier');

      await tester.tap(header('Regardé'));
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Chinatown', 'Alien', 'Brazil']);

      await tester.tap(header('Regardé'));
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Alien', 'Brazil', 'Chinatown'],
          reason: 'retour à la taille décroissante');
    });

    testWidgets('charge la suite par paquets de cent', (tester) async {
      await pump(
        tester,
        list: storageList(items: [
          for (var i = 0; i < 120; i++)
            StorageItem(id: i, isShow: false, title: 'Film $i', size: 1000 - i),
        ]),
      );
      final more = find.text('Charger plus');
      await tester.scrollUntilVisible(more, 600,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('100 sur 120 médias'), findsOneWidget);

      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(find.text('Charger plus'), findsNothing);
    });

    testWidgets('une bibliothèque de 5000 titres ne construit que ce qui se voit',
        (tester) async {
      await pump(
        tester,
        list: storageList(items: [
          for (var i = 0; i < 5000; i++)
            StorageItem(id: i, isShow: false, title: 'Film $i', size: 9000 - i),
        ]),
      );
      expect(shownTitles(tester).length, lessThan(60));
    });

    testWidgets('une lecture qui échoue propose de réessayer', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = _desktop;
      addTearDown(tester.view.reset);
      final api = _BrokenApi();
      await tester.pumpWidget(Provider<ApiClient>.value(
        value: api,
        child: const MaterialApp(home: Scaffold(body: StoragePage())),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Impossible de charger le stockage.'), findsOneWidget);

      api.broken = false;
      await tester.tap(find.text('Réessayer'));
      await tester.pumpAndSettle();
      expect(shownTitles(tester), hasLength(3));
    });

    testWidgets('sans les demandes, le dit et n’en fait pas un filtre',
        (tester) async {
      await pump(tester, list: storageList(requests: false));
      expect(
        find.text('Le service de demandes n’a pas répondu : les demandes ne '
            's’affichent pas.'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(StorageFilterChip, 'Demandé'));
      await tester.pumpAndSettle();
      expect(find.byType(StorageDateFilterPanel), findsNothing);
    });
  });

  group('les filtres', () {
    Future<void> openFilter(WidgetTester tester, String name) async {
      await tester.tap(find.widgetWithText(StorageFilterChip, name));
      await tester.pumpAndSettle();
    }

    Finder option(String label) => find.descendant(
        of: find.byType(StorageDateFilterPanel), matching: find.text(label));

    // Le panneau défile quand la place lui manque.
    Future<void> press(WidgetTester tester, Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    testWidgets('« jamais » se pose d’un choix et se retire d’un bouton',
        (tester) async {
      await pump(tester);
      await openFilter(tester, 'Regardé');
      expect(option('Jamais lu par aucun utilisateur'), findsOneWidget);
      await press(tester, option('Jamais'));

      expect(find.byType(StorageDateFilterPanel), findsNothing,
          reason: 'rien de plus à régler : le panneau se referme');
      expect(shownTitles(tester), ['Chinatown']);
      expect(find.text('Regardé : jamais'), findsOneWidget);
      expect(find.text('1 résultat · 2,0 Go'), findsOneWidget);

      await tester.tap(find.text('Réinitialiser (1)'));
      await tester.pumpAndSettle();
      expect(shownTitles(tester), hasLength(3));
      expect(find.text('Réinitialiser (1)'), findsNothing);
    });

    testWidgets('un nombre de mois se tape, se borne et s’ajuste',
        (tester) async {
      await pump(tester);
      await openFilter(tester, 'Regardé');
      await press(tester, option('Il y a plus de'));
      expect(find.byType(StorageMonthsField), findsOneWidget,
          reason: 'le mode lit un nombre de mois : le panneau reste ouvert');
      expect(shownTitles(tester), ['Alien']);

      final field = find.descendant(
          of: find.byType(StorageMonthsField), matching: find.byType(TextField));
      await tester.enterText(field, '40');
      await tester.pumpAndSettle();
      expect(shownTitles(tester), isEmpty);
      expect(find.text('Regardé : > 40 mois'), findsOneWidget);

      await tester.enterText(field, '999');
      await tester.pumpAndSettle();
      expect(find.text('Regardé : > 240 mois'), findsOneWidget);

      await tester.enterText(field, '2');
      await tester.pumpAndSettle();
      await press(tester, find.byTooltip('Un mois de moins'));
      expect(find.text('Regardé : > 1 mois'), findsOneWidget);

      await press(tester, find.text('Terminé'));
      expect(shownTitles(tester), ['Alien']);
    });

    testWidgets('se cumulent', (tester) async {
      await pump(tester);
      await openFilter(tester, 'Regardé');
      await press(tester, option('Jamais ou il y a plus de'));
      await press(tester, find.text('Terminé'));
      expect(shownTitles(tester), ['Alien', 'Chinatown']);

      await openFilter(tester, 'Taille');
      await press(tester, find.text('5 Go et plus'));
      expect(shownTitles(tester), ['Alien']);
      expect(find.text('Réinitialiser (2)'), findsOneWidget);
    });

    testWidgets('« Ajouté » n’offre pas « jamais »', (tester) async {
      await pump(tester);
      await openFilter(tester, 'Ajouté');
      expect(option('Peu importe'), findsOneWidget);
      expect(option('Il y a plus de'), findsOneWidget);
      expect(option('Dans les derniers'), findsOneWidget);
      expect(option('Jamais'), findsNothing);
    });
  });

  group('la sélection', () {
    testWidgets('dit combien et ce qu’elle libérerait', (tester) async {
      await pump(tester);
      expect(headerCheck(tester), isFalse);

      await tester.tap(checkboxOf('Alien'));
      await tester.pumpAndSettle();
      expect(find.text('1 titre sélectionné · 12,0 Go'), findsOneWidget);
      expect(headerCheck(tester), isNull, reason: 'en partie');

      await tester.tap(find.descendant(
          of: find.byType(StorageListHeader),
          matching: find.byType(StorageCheckbox)));
      await tester.pumpAndSettle();
      expect(find.text('3 titres sélectionnés · 18,0 Go'), findsOneWidget);
      expect(headerCheck(tester), isTrue);

      await tester.tap(find.text('Tout désélectionner'));
      await tester.pumpAndSettle();
      expect(find.textContaining('sélectionné'), findsNothing);
    });

    testWidgets('se vide quand on change d’onglet, de tri ou de filtre',
        (tester) async {
      await pump(tester);

      Future<void> selectThen(Future<void> Function() change) async {
        await tester.tap(checkboxOf('Alien'));
        await tester.pumpAndSettle();
        expect(find.text('1 titre sélectionné · 12,0 Go'), findsOneWidget);
        await change();
        await tester.pumpAndSettle();
        expect(find.textContaining('titre sélectionné'), findsNothing);
      }

      await selectThen(() => tester.tap(header('Taille')));
      await selectThen(() async {
        await tester.tap(find.text('Séries'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Films'));
      });
      await selectThen(() async {
        await tester.tap(find.widgetWithText(StorageFilterChip, 'Taille'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('1 Go et plus'));
      });
    });

    testWidgets('se coche d’un appui long au doigt', (tester) async {
      await pump(tester, size: _phone);
      await revealRow(tester, 'Alien');
      await tester.longPress(find.text('Alien'));
      await tester.pumpAndSettle();
      expect(find.text('1 titre sélectionné · 12,0 Go'), findsOneWidget);
      expect(find.byType(StorageDetailsScreen), findsNothing);
    });
  });

  group('supprimer un titre', () {
    Future<void> ask(WidgetTester tester, String title) async {
      await tester.tap(deleteOf(title));
      await tester.pumpAndSettle();
    }

    testWidgets('demande confirmation, et ne supprime rien si l’on annule',
        (tester) async {
      final api = await pump(tester);
      await ask(tester, 'Alien');
      expect(inDialog('Supprimer Alien ?'), findsOneWidget);
      expect(
        inDialog('Cette action est irréversible et supprimera les fichiers.'),
        findsOneWidget,
      );
      await tester.tap(inDialog('Annuler'));
      await tester.pumpAndSettle();
      expect(api.deletes, isEmpty);
      expect(shownTitles(tester), contains('Alien'));
    });

    testWidgets('fait disparaître la ligne et suivre les totaux',
        (tester) async {
      final api = await pump(tester);
      await ask(tester, 'Alien');
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();

      expect(api.deletes, [(1, true)]);
      expect(shownTitles(tester), ['Brazil', 'Chinatown']);
      expect(find.text('86,0 Go'), findsOneWidget);
      expect(find.text('2 résultats · 6,0 Go'), findsOneWidget);
      expect(find.textContaining('libérés'), findsOneWidget);
      expect(api.reads, 1, reason: 'sans relire le serveur');
    });

    testWidgets('propose d’arrêter le suivi, coché à chaque ouverture',
        (tester) async {
      final api = await pump(tester);
      await ask(tester, 'Alien');
      expect(trackingCheck(tester), isTrue);
      await tester.tap(find.text('Arrêter le suivi (recommandé)'));
      await tester.pumpAndSettle();
      expect(trackingCheck(tester), isFalse);
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();
      expect(api.deletes, [(1, false)]);

      await ask(tester, 'Brazil');
      expect(trackingCheck(tester), isTrue, reason: 'recochée');
    });

    testWidgets('chez un serveur plus ancien, ne propose pas le suivi',
        (tester) async {
      final api = await pump(tester, list: storageList(tracking: false));
      await ask(tester, 'Alien');
      expect(find.byType(StorageTrackingChoice), findsNothing);
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();
      expect(api.deletes, [(1, true)]);
    });

    testWidgets('ne se ferme pas tant que le serveur n’a pas répondu',
        (tester) async {
      final api = await pump(tester, prepare: (api) => api.holds = {});
      await ask(tester, 'Alien');
      await tester.tap(inDialog('Supprimer'));
      await passTime(tester);
      expect(inDialog('Suppression des fichiers et arrêt du suivi…'),
          findsOneWidget);

      await tester.tapAt(const Offset(8, 8));
      await passTime(tester);
      expect(find.byType(StorageDeleteDialog), findsOneWidget);
      expect(
        inDialog('La suppression est en cours : attendez qu’elle se termine.'),
        findsOneWidget,
      );

      api.holds![1]!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(StorageDeleteDialog), findsNothing);
      expect(shownTitles(tester), isNot(contains('Alien')));
    });

    testWidgets('dit pourquoi le serveur a refusé, et laisse réessayer',
        (tester) async {
      final api = await pump(
        tester,
        prepare: (api) => api.failures[1] =
            StorageFakeApi.refusal(409, 'Léa regarde ce contenu en ce moment'),
      );
      await ask(tester, 'Alien');
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();
      expect(inDialog('Léa regarde ce contenu en ce moment'), findsOneWidget);
      expect(shownTitles(tester), contains('Alien'));

      api.failures.clear();
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();
      expect(api.deletes, hasLength(2));
      expect(shownTitles(tester), isNot(contains('Alien')));
    });

    testWidgets('ne s’ouvre pas sur un titre que quelqu’un regarde',
        (tester) async {
      final api = await pump(tester,
          list: storageList(items: storageLibrary(playing: ['Léa'])));
      await tester.tap(deleteOf('Alien'));
      await tester.pump();
      expect(find.byType(StorageDeleteDialog), findsNothing);
      expect(
        find.descendant(
            of: find.byType(SnackBar),
            matching: find.text('Léa regarde ce contenu en ce moment')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(api.deletes, isEmpty);
    });

    testWidgets('ne part pas si l’app a changé de serveur', (tester) async {
      final api = await pump(tester);
      await ask(tester, 'Alien');
      api.account = 'b';
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();
      expect(api.deletes, isEmpty,
          reason: 'le même numéro est un autre titre chez l’autre');
      expect(inDialog('Le serveur actif a changé : rien n’a été supprimé.'),
          findsOneWidget);

      // La page d'en dessous est déjà celle de l'autre serveur : la fenêtre,
      // elle, ne doit jamais se remettre à supprimer.
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();
      expect(api.deletes, isEmpty);
    });

    testWidgets('un autre serveur repart d’une page neuve', (tester) async {
      final api = await pump(tester);
      await tester.tap(checkboxOf('Alien'));
      await tester.pumpAndSettle();
      expect(find.textContaining('sélectionné'), findsOneWidget);

      api
        ..account = 'b'
        ..list = storageList(items: const [
          StorageItem(id: 1, isShow: false, title: 'Stalker', size: 1),
        ]);
      await tester.tap(find.byTooltip('Actualiser'));
      await tester.pumpAndSettle();
      expect(shownTitles(tester), ['Stalker']);
      expect(find.textContaining('sélectionné'), findsNothing,
          reason: 'le numéro 1 coché était Alien');
    });

    testWidgets('ne part pas pendant une bascule de compte', (tester) async {
      final api = await pump(tester);
      // Le compte est déjà le nouveau, l'adresse encore l'ancienne : la liste
      // relue à cet instant est celle de l'ancien serveur.
      api.account = 'b';
      await tester.tap(find.byTooltip('Actualiser'));
      await tester.pumpAndSettle();
      await ask(tester, 'Alien');

      api.server = 'http://ailleurs.local';
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();
      expect(api.deletes, isEmpty);
    });

    testWidgets('refermée de force, la réponse compte quand même',
        (tester) async {
      final api = await pump(tester, prepare: (api) => api.holds = {});
      await ask(tester, 'Alien');
      await tester.tap(inDialog('Supprimer'));
      await passTime(tester);
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .popUntil((route) => route.isFirst);
      await passTime(tester);
      expect(find.byType(StorageDeleteDialog), findsNothing);
      expect(shownTitles(tester), contains('Alien'));

      api.holds![1]!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(shownTitles(tester), isNot(contains('Alien')));
      expect(
        find.descendant(
            of: find.byType(SnackBar), matching: find.textContaining('libérés')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
    });

    testWidgets('ne ferme qu’elle-même quand une autre fenêtre est venue devant',
        (tester) async {
      final api = await pump(tester, prepare: (api) => api.holds = {});
      await ask(tester, 'Alien');
      await tester.tap(inDialog('Supprimer'));
      await passTime(tester);
      final navigator =
          tester.state<NavigatorState>(find.byType(Navigator).first);
      unawaited(navigator.push<bool>(MaterialPageRoute<bool>(
        builder: (_) => const Scaffold(body: Text('Une mise à jour')),
      )));
      await passTime(tester);

      api.holds![1]!.complete();
      await passTime(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Une mise à jour'), findsOneWidget);

      navigator.pop(false);
      await tester.pumpAndSettle();
      expect(find.byType(StorageDeleteDialog), findsNothing);
      expect(shownTitles(tester), isNot(contains('Alien')));
    });

    testWidgets('deux appuis d’affilée ne suppriment qu’une fois',
        (tester) async {
      final api = await pump(tester, prepare: (api) => api.holds = {});
      await ask(tester, 'Alien');
      final button = tester.getCenter(inDialog('Supprimer'));
      await tester.tapAt(button);
      await tester.tapAt(button);
      await passTime(tester);
      expect(api.deletes, [(1, true)]);
      api.holds![1]!.complete();
      await tester.pumpAndSettle();
    });
  });

  group('supprimer une sélection', () {
    Future<void> selectAll(WidgetTester tester) async {
      await tester.tap(find.descendant(
          of: find.byType(StorageListHeader),
          matching: find.byType(StorageCheckbox)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Supprimer la sélection'));
      await tester.pumpAndSettle();
    }

    testWidgets('annonce ce qui partira, et rien ne part si l’on annule',
        (tester) async {
      final api = await pump(tester);
      await selectAll(tester);
      expect(inSheet('Supprimer 3 médias'), findsOneWidget);
      expect(
        inSheet('Vous êtes sur le point de supprimer 3 films, soit 18,0 Go.'),
        findsOneWidget,
      );
      expect(trackingCheck(tester), isTrue);
      await tester.tap(inSheet('Annuler'));
      await tester.pumpAndSettle();
      expect(api.deletes, isEmpty);
      expect(find.text('3 titres sélectionnés · 18,0 Go'), findsOneWidget,
          reason: 'annuler garde la sélection');
    });

    testWidgets('un échec n’arrête pas la suite et dit sa raison',
        (tester) async {
      final api = await pump(
        tester,
        prepare: (api) => api.failures[2] =
            StorageFakeApi.refusal(424, 'Sonarr ne répond pas.'),
      );
      await selectAll(tester);
      await tester.tap(inSheet('Supprimer (3)'));
      await tester.pumpAndSettle();

      expect(api.deletes, [(1, true), (2, true), (3, true)]);
      expect(inSheet('Suppression terminée'), findsOneWidget);
      expect(inSheet('2 médias supprimés · 1 en échec'), findsOneWidget);
      expect(inSheet('Sonarr ne répond pas.'), findsOneWidget);
      expect(inSheet('14,0 Go'), findsOneWidget, reason: 'espace récupéré');

      await tester.tap(inSheet('OK'));
      await tester.pumpAndSettle();
      expect(find.byType(StorageBulkSheet), findsNothing);
      expect(find.textContaining('sélectionné'), findsNothing);
      expect(api.reads, 2, reason: 'la liste est relue à la fin');
    });

    testWidgets('« Interrompre » termine le titre en cours puis s’arrête',
        (tester) async {
      final api = await pump(tester, prepare: (api) => api.holds = {});
      await selectAll(tester);
      await tester.tap(inSheet('Supprimer (3)'));
      await passTime(tester);
      expect(inSheet('0 / 3'), findsOneWidget);
      expect(inSheet('Suppression de Alien'), findsOneWidget);

      await tester.tap(inSheet('Interrompre'));
      await passTime(tester);
      expect(inSheet('Arrêt après le média en cours…'), findsOneWidget);

      api.holds![1]!.complete();
      await tester.pumpAndSettle();
      expect(api.deletes, [(1, true)]);
      expect(inSheet('Suppression interrompue'), findsOneWidget);
      expect(inSheet('1 média supprimé · 2 non traités'), findsOneWidget);
      expect(inSheet('12,0 Go'), findsWidgets);
    });

    testWidgets('l’avancement se suit titre par titre', (tester) async {
      final api = await pump(tester, prepare: (api) => api.holds = {});
      await selectAll(tester);
      await tester.tap(inSheet('Supprimer (3)'));
      await passTime(tester);
      api.holds![1]!.complete();
      await passTime(tester);

      expect(inSheet('1 / 3'), findsOneWidget);
      expect(inSheet('12,0 Go libérés'), findsOneWidget);
      expect(inSheet('Suppression de Brazil'), findsOneWidget);
      expect(shownTitles(tester), isNot(contains('Alien')),
          reason: 'la ligne part dès que le titre est supprimé');

      api.holds![2]!.complete();
      await passTime(tester);
      api.holds![3]!.complete();
      await tester.pumpAndSettle();
      expect(inSheet('3 médias supprimés'), findsOneWidget);
    });

    testWidgets('ne se ferme pas d’un clic à côté pendant qu’elle tourne',
        (tester) async {
      final api = await pump(tester, prepare: (api) => api.holds = {});
      await selectAll(tester);
      await tester.tap(inSheet('Supprimer (3)'));
      await passTime(tester);
      await tester.tapAt(const Offset(8, 8));
      await passTime(tester);

      expect(find.byType(StorageBulkSheet), findsOneWidget);
      expect(inSheet('La suppression continue : interrompez-la pour fermer.'),
          findsOneWidget);

      await tester.tap(inSheet('Interrompre'));
      api.holds![1]!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('refermée de force, elle s’arrête et le dit', (tester) async {
      final api = await pump(tester, prepare: (api) => api.holds = {});
      await selectAll(tester);
      await tester.tap(inSheet('Supprimer (3)'));
      await passTime(tester);

      // Une déconnexion vide la pile sans demander : c'est ce que fait l'app.
      tester
          .state<NavigatorState>(find.byType(Navigator).first)
          .popUntil((route) => route.isFirst);
      await passTime(tester);
      expect(find.byType(StorageBulkSheet), findsNothing);

      api.holds![1]!.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(api.deletes, [(1, true)], reason: 'les suivants ne partent pas');
      expect(find.text('Suppression interrompue : 1 sur 3 supprimés.'),
          findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('un titre en lecture y compte en échec', (tester) async {
      final api = await pump(tester,
          list: storageList(items: storageLibrary(playing: ['Léa'])));
      await selectAll(tester);
      expect(inSheet('1 média en cours de lecture ne peut pas être supprimé.'),
          findsOneWidget);
      await tester.tap(inSheet('Supprimer (3)'));
      await tester.pumpAndSettle();

      expect(api.deletes, [(2, true), (3, true)]);
      expect(inSheet('2 médias supprimés · 1 en échec'), findsOneWidget);
      expect(inSheet('Léa regarde ce contenu en ce moment'), findsOneWidget);
    });
  });

  group('le détail', () {
    void dark(StorageFakeApi api) {
      api.details[4] = StorageDetails(
        id: 4,
        isShow: true,
        title: 'Dark',
        overview: 'Un enfant disparaît.',
        releaseDate: '2017-12-01',
        path: '/media/Dark',
        seasons: const [
          StorageSeason(
              id: 41, number: 1, title: '', size: 50 * storageGo, episodeCount: 10),
          StorageSeason(
              id: 42, number: 2, title: '', size: 30 * storageGo, episodeCount: 8),
        ],
        viewers: [
          StorageViewer(
            userId: 2,
            username: 'lea',
            finished: false,
            lastPlayedAt: DateTime.now().subtract(const Duration(hours: 2)),
            watchedEpisodes: 9,
            totalEpisodes: 18,
            seasons: const [
              StorageViewerSeason(number: 1, total: 10, watched: 9),
              StorageViewerSeason(number: 2, total: 8, watched: 0),
            ],
          ),
        ],
      );
    }

    Future<StorageFakeApi> openDark(WidgetTester tester, Size size) async {
      final api = await pump(tester, size: size, prepare: dark);
      await tester.tap(find.text('Séries'));
      await tester.pumpAndSettle();
      await revealRow(tester, 'Dark');
      await tester.tap(find.descendant(
          of: rowOf('Dark'), matching: find.text('Dark')));
      await tester.pumpAndSettle();
      return api;
    }

    testWidgets('s’ouvre à côté de la liste sur un grand écran',
        (tester) async {
      await openDark(tester, _desktop);
      expect(find.byType(StorageDetailView), findsOneWidget);
      expect(find.byType(StorageDetailsScreen), findsNothing);
      expect(rowOf('Dark'), findsOneWidget, reason: 'la liste reste là');
      expect(find.text('Un enfant disparaît.'), findsOneWidget);
      expect(find.text('2 saisons · 18 épisodes'), findsWidgets);

      await tester.tap(find.byTooltip('Fermer'));
      await tester.pumpAndSettle();
      expect(find.byType(StorageDetailView), findsNothing);
    });

    testWidgets('montre l’activité de chaque compte, saison par saison',
        (tester) async {
      await openDark(tester, const Size(1280, 1600));
      expect(find.text('lea'), findsOneWidget);
      expect(find.text('9/18 épisodes vus'), findsOneWidget);
      expect(find.text('Dernière lecture il y a 2 h'), findsOneWidget);
      expect(find.text('50 %'), findsOneWidget);
      expect(find.text('S1'), findsOneWidget);
      expect(find.text('90 %'), findsOneWidget);
      expect(find.text('S2'), findsOneWidget);
      expect(find.text('0 %'), findsOneWidget);
    });

    testWidgets('une saison supprimée recharge le détail et la liste',
        (tester) async {
      final api = await openDark(tester, _tablet);
      expect(find.byType(StorageDetailsScreen), findsOneWidget,
          reason: 'pas la place du volet : un écran poussé');
      final reads = api.reads;
      final detailReads = api.detailReads;

      await tester.tap(find.byTooltip('Supprimer Saison 2'));
      await tester.pumpAndSettle();
      expect(inDialog('Supprimer la saison 2 de Dark ?'), findsOneWidget);
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();

      expect(api.deletes, [(42, true)]);
      expect(api.detailReads, detailReads + 1);
      expect(api.reads, reads + 1);
      expect(find.byType(StorageDetailsScreen), findsOneWidget,
          reason: 'la série est toujours là');
    });

    testWidgets('supprimer le titre referme l’écran et retire la ligne',
        (tester) async {
      final api = await openDark(tester, _phone);
      await tester.tap(find.text('Supprimer toute la série'));
      await tester.pumpAndSettle();
      await tester.tap(inDialog('Supprimer'));
      await tester.pumpAndSettle();

      expect(api.deletes, [(4, true)]);
      expect(find.byType(StorageDetailsScreen), findsNothing);
      expect(rowOf('Dark'), findsNothing);
    });
  });

  group('la mise en page', () {
    for (final (name, size, scale) in [
      ('un téléphone de 320 px', _phone, 1.0),
      ('un téléphone de 320 px, texte x1,6', _phone, 1.6),
      ('un téléphone couché', const Size(640, 340), 1.0),
      ('une tablette', _tablet, 1.0),
      ('un bureau, texte x1,6', _desktop, 1.6),
      ('un écran 21:9', const Size(3440, 1440), 1.0),
    ]) {
      testWidgets('tient sur $name', (tester) async {
        await pump(tester, size: size, textScale: scale);
        expect(tester.takeException(), isNull);

        await revealRow(tester, 'Alien');
        await tester.tap(checkboxOf('Alien'), warnIfMissed: false);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'avec la sélection');
      });
    }

    for (final (name, scale) in [('', 1.0), (', texte x1,6', 1.6)]) {
      testWidgets('les fenêtres tiennent sur 320 px$name', (tester) async {
        await pump(tester, size: _phone, textScale: scale);
        await revealRow(tester, 'Alien');
        await tester.longPress(find.text('Alien'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Supprimer la sélection'));
        await tester.pumpAndSettle();
        expect(find.byType(StorageBulkSheet), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(inSheet('Supprimer (1)'));
        await tester.pumpAndSettle();
        expect(inSheet('1 média supprimé'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    for (final (name, size) in [
      ('un téléphone', const Size(390, 844)),
      ('un bureau', _desktop),
    ]) {
      testWidgets('chaque commande a un nom sur $name', (tester) async {
        final handle = tester.ensureSemantics();
        await pump(tester, size: size);
        await revealRow(tester, 'Alien');
        await tester.tap(checkboxOf('Alien'));
        await tester.pumpAndSettle();
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        expect(find.bySemanticsLabel('Sélectionner Alien'), findsWidgets);
        expect(find.bySemanticsLabel('Trier par taille'), findsWidgets);
        handle.dispose();
      });
    }
  });
}

/// Un serveur qui ne répond pas, puis répond.
class _BrokenApi extends StorageFakeApi {
  _BrokenApi() : super(storageList());

  bool broken = true;

  @override
  Future<StorageList> getAdminStorage() async {
    if (broken) throw StateError('hors ligne');
    return super.getAdminStorage();
  }
}
