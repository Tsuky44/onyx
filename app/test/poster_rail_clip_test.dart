@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:onyx/tv/tv_mode.dart';
import 'package:onyx/widgets/global/poster_rail_clip.dart';

Widget _rail({required bool tv}) => Directionality(
      textDirection: TextDirection.ltr,
      child: TvScope(
        isTv: tv,
        child: const Center(
          child: SizedBox(
            width: 300,
            height: 100,
            child: PosterRailClip(child: SizedBox.expand()),
          ),
        ),
      ),
    );

void main() {
  testWidgets(
      'une rangée d\'affiches coupe sur les côtés mais laisse le soulèvement '
      'et son ombre déborder en hauteur', (tester) async {
    await tester.pumpWidget(_rail(tv: false));

    final clip = tester.renderObject<RenderClipRect>(find.byType(ClipRect));
    final rect = clip.clipper!.getClip(const Size(300, 100));

    expect(rect.left, 0);
    expect(rect.right, 300);
    expect(rect.top, -PosterRailClip.reach);
    expect(rect.bottom, 100 + PosterRailClip.reach);
  });

  testWidgets('sur téléviseur, une rangée d\'affiches ne découpe rien',
      (tester) async {
    await tester.pumpWidget(_rail(tv: true));

    expect(find.byType(ClipRect), findsNothing);
  });

  test(
      'chaque rangée qui réserve la place du soulèvement passe par '
      'PosterRailClip', () {
    // Une rangée qui garde le découpage de sa liste coupe le pied de
    // l'affiche pointée et son cartouche (le résumé paraissait tronqué).
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final source = entity.readAsStringSync();
      if (!source.contains('PosterCard.railRoom(')) continue;
      if (!source.contains('PosterRailClip(') ||
          source.contains('Clip.hardEdge')) {
        offenders.add(entity.path);
      }
    }
    expect(offenders, isEmpty,
        reason: 'Ces rangées découpent l\'affiche soulevée à leur cadre : '
            'enveloppez la liste dans PosterRailClip, avec '
            'clipBehavior: Clip.none.');
  });
}
