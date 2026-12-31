// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:test/test.dart';

import 'core/mock_platform_factory.dart';
import 'core/mock_test_runner.dart';
import 'full_test.dart' show file1, file1Path, file2, file2Path;

void main() {
  group('MutantPlan', () {
    test(
      'descriptor fields carry path, rule index, offsets, variant, line',
      () {
        const d = MutantDescriptor('lib/a.dart', 2, 10, 20, 1, 4);
        expect(d.filePath, 'lib/a.dart');
        expect(d.ruleIndex, 2);
        expect(d.matchStart, 10);
        expect(d.matchEnd, 20);
        expect(d.replacementIndex, 1);
        expect(d.line, 4);
      },
    );

    test('plan() parity with naive iteration on the example config', () async {
      final mt = MutationTest(
        ['example/config.xml'],
        '/tmp/plan-test-out',
        false,
        true,
        ReportFormat.NONE,
      );
      final plan = await mt.plan();
      expect(plan.totalCount, plan.mutants.length);
      expect(plan.totalCount, greaterThan(0));

      // Naive: parse the same config with a fresh instance and iterate.
      final naive = MutationTest(
        ['example/config.xml'],
        '/tmp/plan-test-out',
        false,
        true,
        ReportFormat.NONE,
      );
      final naiveCount = await naive.count();
      expect(
        plan.totalCount,
        naiveCount,
        reason: 'plan() must discover the same mutations as count()',
      );
    });

    test('U10: runMutationTest reads every source file exactly once', () async {
      final mt = MutationTest(
        [],
        'out',
        false,
        true,
        ReportFormat.NONE,
        ruleFiles: [],
        builtinRules: true,
        quiet: true,
        platform: MockPlatformFactory(),
        allowLocalFull: true,
      );
      final factory = mt.platformFactory as MockPlatformFactory;
      final system = factory.system!;
      system.useRealFileSystem = false;
      system.rvFiles = [file1Path, file2Path];
      system.rvFileContents[file1Path] = file1;
      system.rvFileContents[file2Path] = file2;
      system.rvFileContents['pubspec.yaml'] = 'bla';
      (factory.createTestRunner() as MockTestRunner).rvReport = TestReport(
        TestResult.Undetected,
      );

      await mt.runMutationTest();

      for (final path in [file1Path, file2Path]) {
        expect(
          system.argPaths.where((p) => p == path).length,
          1,
          reason:
              '$path is read once while planning and never again by the run',
        );
      }
    });

    test('plan() stores file-relative matchStart/matchEnd offsets', () async {
      final mt = MutationTest(
        ['example/config.xml'],
        '/tmp/plan-test-out',
        false,
        true,
        ReportFormat.NONE,
      );
      final plan = await mt.plan();
      final multiLineMutants = plan.mutants.where((m) => m.line > 1).toList();
      expect(multiLineMutants, isNotEmpty);

      final sources = <String, String>{};
      for (final d in multiLineMutants) {
        final source = sources.putIfAbsent(
          d.filePath,
          () => File(d.filePath).readAsStringSync(),
        );
        expect(d.matchStart, greaterThanOrEqualTo(0));
        expect(d.matchEnd, lessThanOrEqualTo(source.length));
        final lineNumber =
            '\n'.allMatches(source.substring(0, d.matchStart)).length + 1;
        expect(
          lineNumber,
          d.line,
          reason:
              '${d.filePath}:${d.line} offset ${d.matchStart} resolves to line $lineNumber',
        );
      }
    });

    test('plan() is deterministic across repeated calls', () async {
      final mt = MutationTest(
        ['example/config.xml'],
        '/tmp/plan-test-out',
        false,
        true,
        ReportFormat.NONE,
      );
      final a = await mt.plan();
      final b = await mt.plan();
      expect(a.totalCount, b.totalCount);
      for (var i = 0; i < a.mutants.length; i++) {
        expect(
          a.mutants[i].filePath,
          b.mutants[i].filePath,
          reason: 'mutant $i path',
        );
        expect(a.mutants[i].line, b.mutants[i].line, reason: 'mutant $i line');
        expect(
          a.mutants[i].matchStart,
          b.mutants[i].matchStart,
          reason: 'mutant $i start',
        );
      }
    });
  });
}
