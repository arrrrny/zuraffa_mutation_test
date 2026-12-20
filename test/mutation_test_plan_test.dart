// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/mutant_plan.dart';
import 'package:mutation_test/src/mutation_test.dart';
import 'package:mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

void main() {
  group('MutantPlan', () {
    test('descriptor fields carry path, rule index, offsets, variant, line',
        () {
      const d = MutantDescriptor('lib/a.dart', 2, 10, 20, 1, 4);
      expect(d.filePath, 'lib/a.dart');
      expect(d.ruleIndex, 2);
      expect(d.matchStart, 10);
      expect(d.matchEnd, 20);
      expect(d.replacementIndex, 1);
      expect(d.line, 4);
    });

    test('plan() parity with naive iteration on the example config', () async {
      final mt = MutationTest(['example/config.xml'], '/tmp/plan-test-out',
          false, true, ReportFormat.NONE);
      final plan = await mt.plan();
      expect(plan.totalCount, plan.mutants.length);
      expect(plan.totalCount, greaterThan(0));

      // Naive: parse the same config with a fresh instance and iterate.
      final naive = MutationTest(['example/config.xml'], '/tmp/plan-test-out',
          false, true, ReportFormat.NONE);
      final naiveCount = await naive.count();
      expect(plan.totalCount, naiveCount,
          reason: 'plan() must discover the same mutations as count()');
    });

    test('plan() is deterministic across repeated calls', () async {
      final mt = MutationTest(['example/config.xml'], '/tmp/plan-test-out',
          false, true, ReportFormat.NONE);
      final a = await mt.plan();
      final b = await mt.plan();
      expect(a.totalCount, b.totalCount);
      for (var i = 0; i < a.mutants.length; i++) {
        expect(a.mutants[i].filePath, b.mutants[i].filePath,
            reason: 'mutant $i path');
        expect(a.mutants[i].line, b.mutants[i].line, reason: 'mutant $i line');
        expect(a.mutants[i].matchStart, b.mutants[i].matchStart,
            reason: 'mutant $i start');
      }
    });
  });
}
