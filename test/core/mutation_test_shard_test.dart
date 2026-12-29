// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/shard.dart';
import 'package:test/test.dart';

import '../full_test.dart' show file1, file1Path, file2, file2Path;
import 'mock_platform_factory.dart';
import 'mock_test_runner.dart';

/// Builds a dry-run mutation test over the shared two-file fixture with an
/// optional shard / deterministic flag.
MutationTest build({
  Shard? shard,
  bool deterministic = false,
  ReportFormat format = ReportFormat.NONE,
}) {
  final mutations = MutationTest(
    [],
    'out',
    false,
    true,
    format,
    ruleFiles: [],
    builtinRules: true,
    quiet: true,
    platform: MockPlatformFactory(),
    shard: shard,
    deterministic: deterministic,
  );
  final factory = mutations.platformFactory as MockPlatformFactory;
  final system = factory.system!;
  system.useRealFileSystem = false;
  system.rvFiles = [file1Path, file2Path];
  system.rvFileContents[file1Path] = file1;
  system.rvFileContents[file2Path] = file2;
  system.rvFileContents['pubspec.yaml'] = 'bla';
  final runner = factory.createTestRunner() as MockTestRunner;
  runner.rvReport = TestReport(TestResult.Undetected);
  return mutations;
}

/// Number of mutants actually recorded by the run - the executed slice,
/// independent of the progress bar's arithmetic.
int executed(MutationTest run) => run.reporter.testedFiles.values.fold(
  0,
  (sum, file) => sum + file.mutationCount,
);

void main() {
  group('sharded dry runs', () {
    test('U16/A2: shard 1/2 runs half the plan of the unsharded run', () async {
      final full = build();
      await full.runMutationTest();
      final first = build(shard: const Shard(1, 2));
      await first.runMutationTest();
      final second = build(shard: const Shard(2, 2));
      await second.runMutationTest();

      final total = executed(full);
      expect(total, greaterThan(0));
      expect(
        executed(first) + executed(second),
        total,
        reason: 'shard slices must partition the executed mutants',
      );
      expect(
        (executed(first) - executed(second)).abs(),
        lessThanOrEqualTo(1),
        reason: 'shard sizes differ by at most one',
      );
    });

    test('U17: deterministic flag does not change the plan size', () async {
      final plain = build();
      await plain.runMutationTest();
      final det = build(deterministic: true);
      await det.runMutationTest();
      expect(det.total, plain.total);
    });

    test('U18: union of shards 1/4..4/4 equals the full plan', () async {
      final full = build();
      await full.runMutationTest();
      var sum = 0;
      for (var i = 1; i <= 4; i++) {
        final run = build(shard: Shard(i, 4));
        await run.runMutationTest();
        sum += executed(run);
      }
      expect(
        sum,
        executed(full),
        reason: 'all shards together cover every mutant exactly once',
      );
    });

    test(
      'U19: JSON shard metadata reports the plan total as totalInScope',
      () async {
        final full = build();
        await full.runMutationTest();
        final first = build(
          shard: const Shard(1, 2),
          format: ReportFormat.JSON,
        );
        await first.runMutationTest();

        final system = (first.platformFactory as MockPlatformFactory).system!;
        final text = system.argTexts.firstWhere(
          (t) => t.trimLeft().startsWith('{') && t.contains('"schemaVersion"'),
        );
        final shard =
            (jsonDecode(text) as Map<String, dynamic>)['shard']
                as Map<String, dynamic>;
        expect(shard['index'], 1);
        expect(shard['total'], 2);
        expect(shard['mutantsInShard'], executed(first));
        expect(
          shard['totalInScope'],
          executed(full),
          reason: 'totalInScope is the whole plan, not this shard',
        );
        expect(
          shard['totalInScope'],
          greaterThan(shard['mutantsInShard'] as int),
        );
      },
    );

    test('U20: repeated runMutationTest on one sharded instance re-executes the same slice', () async {
      final run = build(shard: const Shard(1, 2));
      await run.runMutationTest();
      final first = executed(run);
      expect(first, greaterThan(0), reason: 'fixture must contain mutants');

      // Isolate the second run's measurement from the first: the reporter
      // accumulator is shared across runs on one instance, so clear it and
      // re-run the SAME instance with the SAME shard.
      run.reporter.testedFiles.clear();
      await run.runMutationTest();
      final second = executed(run);
      expect(
        second,
        first,
        reason:
            'the second run on the same sharded instance must re-execute '
            'the same slice, not an empty one (stale _globalMutantIndex)',
      );
    });
  });
}
