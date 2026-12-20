// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/per_test_coverage.dart';
import 'package:test/test.dart';

void main() {
  group('PerTestCoverageIndex', () {
    test('empty index: no targets for any line (fail closed)', () {
      final index = PerTestCoverageIndex();
      expect(index.targetsFor('lib/a.dart', 5), isEmpty);
    });

    test('records and returns targets per (file, line)', () {
      final index = PerTestCoverageIndex();
      index.record('lib/a.dart', 5, 'test/a_test.dart', 120.0);
      index.record('lib/a.dart', 5, 'test/b_test.dart', 30.0);
      index.record('lib/a.dart', 7, 'test/c_test.dart', 10.0);
      expect(
        index.targetsFor('lib/a.dart', 5).map((t) => t.path),
        unorderedEquals(['test/a_test.dart', 'test/b_test.dart']),
      );
      expect(index.targetsFor('lib/a.dart', 7).map((t) => t.path), [
        'test/c_test.dart',
      ]);
      expect(index.targetsFor('lib/a.dart', 6), isEmpty);
      expect(index.targetsFor('lib/missing.dart', 5), isEmpty);
    });

    test('adaptive ordering: killers first, then fastest', () {
      final index = PerTestCoverageIndex();
      index.recordKill('lib/a.dart', 5, 'test/slow_killer_test.dart', 500.0);
      index.recordKill('lib/a.dart', 5, 'test/fast_test.dart', 20.0);
      index.record('lib/a.dart', 5, 'test/nonkiller_test.dart', 10.0);
      expect(index.orderedTargets('lib/a.dart', 5), [
        'test/fast_test.dart',
        'test/slow_killer_test.dart',
        'test/nonkiller_test.dart',
      ]);
    });

    test('a kill without a known duration keeps the target duration', () {
      final index = PerTestCoverageIndex();
      index.record('lib/a.dart', 5, 'test/a_test.dart', 100.0);
      index.recordKill('lib/a.dart', 5, 'test/a_test.dart');
      final target = index.targetsFor('lib/a.dart', 5).single;
      expect(target.kills, 1);
      expect(target.durationMs, 100.0);
    });

    test('load/save round trip preserves the index', () {
      final index = PerTestCoverageIndex();
      index.record('lib/a.dart', 5, 'test/a_test.dart', 120.0);
      index.recordKill('lib/a.dart', 7, 'test/b_test.dart', 30.0);
      final json = index.toJson();
      final restored = PerTestCoverageIndex.fromJson(json);
      expect(restored.targetsFor('lib/a.dart', 5).map((t) => t.path), [
        'test/a_test.dart',
      ]);
      expect(restored.toJson(), json);
    });

    test('absent per-test data fails closed: fall back to file-level', () {
      final index = PerTestCoverageIndex();
      index.record('lib/a.dart', 5, 'test/a_test.dart', 100.0);
      // line 6 has no recorded targets → no per-test data → fail closed
      expect(index.hasTargetsFor('lib/a.dart', 6), isFalse);
      expect(index.targetsFor('lib/a.dart', 6), isEmpty);
    });
  });
}
