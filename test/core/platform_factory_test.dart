// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/platform_factory.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/core/test_runner.dart';

void main() {
  group('PlatformFactory', () {
    test(
      'createSystemInteractions defaults to a non-verbose, non-quiet instance',
      () {
        final system = PlatformFactory().createSystemInteractions();
        expect(system, isA<SystemInteractions>());
        expect(system.verbose, false);
        expect(system.quiet, false);
      },
    );

    test('createSystemInteractions forwards verbose and quiet', () {
      final system = PlatformFactory().createSystemInteractions(
        verbose: true,
        quiet: true,
      );
      expect(system.verbose, true);
      expect(system.quiet, true);
    });

    test('every createSystemInteractions call returns a fresh instance', () {
      final factory = PlatformFactory();
      expect(
        factory.createSystemInteractions(),
        isNot(same(factory.createSystemInteractions())),
      );
    });

    test('createTestRunner returns a real TestRunner', () {
      expect(PlatformFactory().createTestRunner(), isA<TestRunner>());
    });

    test('every createTestRunner call returns a fresh instance', () {
      final factory = PlatformFactory();
      expect(
        factory.createTestRunner(),
        isNot(same(factory.createTestRunner())),
      );
    });
  });
}
