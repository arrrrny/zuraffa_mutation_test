// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/mutation_test.dart';
import 'package:mutation_test/src/core/commands.dart';
import 'package:mutation_test/src/core/shard.dart';
import 'package:test/test.dart';

import '../full_test.dart' show file1, file1Path, file2, file2Path;
import 'mock_platform_factory.dart';
import 'mock_test_runner.dart';

/// Builds a dry-run mutation test over the shared two-file fixture with an
/// optional shard / deterministic flag.
MutationTest build({Shard? shard, bool deterministic = false}) {
  final mutations = MutationTest([], 'out', false, true, ReportFormat.NONE,
      ruleFiles: [],
      builtinRules: true,
      quiet: true,
      platform: MockPlatformFactory(),
      shard: shard,
      deterministic: deterministic);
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

void main() {
  group('sharded dry runs', () {
    test('U16/A2: shard 1/2 runs half the plan of the unsharded run',
        () async {
      final full = build();
      await full.runMutationTest();
      final first = build(shard: const Shard(1, 2));
      await first.runMutationTest();
      final second = build(shard: const Shard(2, 2));
      await second.runMutationTest();

      final total = full.total;
      expect(total, greaterThan(0));
      expect(first.total + second.total, total,
          reason: 'shard slices must partition the plan');
      expect((first.total - second.total).abs(), lessThanOrEqualTo(1),
          reason: 'shard sizes differ by at most one');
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
        sum += run.total;
      }
      expect(sum, full.total,
          reason: 'all shards together cover every mutant exactly once');
    });
  });
}
