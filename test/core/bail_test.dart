// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/mutation_test.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
import 'mock_test_runner.dart';

const bailSourcePath = 'source.dart';
const bailSource = '''
int conditions(int a, int b) {
  if (a > b && a != 0) {
    return a + b;
  }
  return a - b;
}
''';
const bailConfigPath = 'input.xml';
const bailConfig =
    '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>$bailSourcePath</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">dart test</command>
  </commands>
</mutations>''';

MutationTest _createMutationTest({
  int? maxSurvivors,
  TestReport? report,
  bool schemata = false,
}) {
  final mutations = MutationTest(
    [bailConfigPath],
    'out',
    false,
    false,
    ReportFormat.NONE,
    ruleFiles: [],
    builtinRules: true,
    quiet: true,
    platform: MockPlatformFactory(),
    allowLocalFull: true,
    schemata: schemata,
    maxSurvivors: maxSurvivors,
  );
  final factory = mutations.platformFactory as MockPlatformFactory;
  final system = factory.system!;
  system.useRealFileSystem = false;
  system.rvFileContents[bailConfigPath] = bailConfig;
  system.rvFileContents[bailSourcePath] = bailSource;
  system.rvFileContents['pubspec.yaml'] = 'bla';
  final runner = factory.createTestRunner() as MockTestRunner;
  runner.rvReport = report ?? TestReport(TestResult.Undetected);
  return mutations;
}

void main() {
  test('without a limit every mutant is evaluated', () async {
    final mutations = _createMutationTest();
    final factory = mutations.platformFactory as MockPlatformFactory;
    final runner = factory.runner!;
    final success = await mutations.runMutationTest();
    expect(success, false);
    // the baseline check plus one run per mutant
    expect(runner.runCallCount, mutations.total + 1);
    // one write per mutation plus one restore of the original file
    expect(factory.system!.writes, mutations.total + 1);
    expect(factory.system!.argTexts.last, bailSource);
  });

  test(
    'max-survivors 1 stops after the first survivor and restores the file',
    () async {
      final mutations = _createMutationTest(maxSurvivors: 1);
      final factory = mutations.platformFactory as MockPlatformFactory;
      final runner = factory.runner!;
      final system = factory.system!;
      final success = await mutations.runMutationTest();
      expect(success, false);
      expect(mutations.bailTriggered, true);
      // the baseline check plus the first surviving mutant
      expect(runner.runCallCount, 2);
      expect(system.writes, 2);
      expect(system.argTexts.last, bailSource);
      final results = mutations.reporter.testedFiles[bailSourcePath]!;
      expect(results.undetectedMutations.length, 1);
      expect(mutations.reporter.totalMutations, 1);
    },
  );

  test('max-survivors 1 stops in schemata mode too', () async {
    final mutations = _createMutationTest(maxSurvivors: 1, schemata: true);
    final factory = mutations.platformFactory as MockPlatformFactory;
    final runner = factory.runner!;
    final system = factory.system!;
    final success = await mutations.runMutationTest();
    expect(success, false);
    expect(mutations.bailTriggered, true);
    // the baseline check plus the batch compile, the batch baseline and the
    // first surviving mutant - the rest of the batch is not started
    expect(runner.runCallCount, 4);
    expect(system.argTexts.last, bailSource);
    expect(
      mutations
          .reporter
          .testedFiles[bailSourcePath]!
          .undetectedMutations
          .length,
      1,
    );
  });

  test('max-survivors 2 stops after the second survivor', () async {
    final mutations = _createMutationTest(maxSurvivors: 2);
    final factory = mutations.platformFactory as MockPlatformFactory;
    final runner = factory.runner!;
    final success = await mutations.runMutationTest();
    expect(success, false);
    expect(mutations.bailTriggered, true);
    // the baseline check plus two surviving mutants
    expect(runner.runCallCount, 3);
  });
}
