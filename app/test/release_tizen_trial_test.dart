@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// L'essai Samsung (`tizen_test`) passe par `release.yml`, le seul workflow
/// lançable à la main. Sans ces conditions, vouloir essayer un `.wgt` sur une TV
/// sortirait une vraie version : tag, GitHub Release et image Docker.
void main() {
  final workflow = File('../.github/workflows/release.yml')
      .readAsStringSync()
      .replaceAll('\r\n', '\n');

  String job(String name) {
    final start = workflow.indexOf('\n  $name:\n');
    expect(start, isNonNegative, reason: 'job $name introuvable');
    final body = workflow.substring(start + 1);
    final end = RegExp(r'\n  [a-z][a-z-]*:\n').firstMatch(body);
    return end == null ? body : body.substring(0, end.start);
  }

  test('un essai Samsung ne publie rien', () {
    expect(
      job('publish'),
      contains('!cancelled()\n      && inputs.tizen_test != true\n'),
    );
  });

  test('un essai Samsung ne construit que le .wgt', () {
    expect(job('prepare'), contains("""BUILDS=('"tizen"')"""));
  });

  test('une signature ratée ne bloque pas une publication normale', () {
    expect(
      job('build-tizen'),
      contains(r'continue-on-error: ${{ inputs.tizen_test != true }}'),
    );
  });
}
