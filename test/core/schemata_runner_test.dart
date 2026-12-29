// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
import 'mock_system_interactions.dart';
import 'mock_test_runner.dart';

const sourcePath = 'source.dart';
const configPath = 'input.xml';

const source = '''
int add(int a, int b) => a + b;

bool same(int a, int b) => a == b;
''';

const config =
    '''
<mutations version="1.1">
  <files>
    <file>$sourcePath</file>
  </files>
  <rules>
    <regex id="plus" pattern="\\+"><mutation text="-"/></regex>
    <regex id="eq" pattern="=="><mutation text="!="/></regex>
  </rules>
  <commands>
    <command group="compile">compile-tool</command>
    <command group="test">test-tool</command>
  </commands>
</mutations>''';

final TestReport undetected = TestReport(TestResult.Undetected);
final TestReport detected = TestReport(TestResult.Detected);

MutationTest createMutationTest() {
  final mutations = MutationTest(
    [configPath],
    'out',
    false,
    false,
    ReportFormat.NONE,
    ruleFiles: [],
    builtinRules: false,
    quiet: true,
    platform: MockPlatformFactory(),
    allowLocalFull: true,
    schemata: true,
  );
  final factory = mutations.platformFactory as MockPlatformFactory;
  final system = factory.system!;
  system.useRealFileSystem = false;
  system.rvFileContents[sourcePath] = source;
  system.rvFileContents[configPath] = config;
  return mutations;
}

MockTestRunner runnerOf(MutationTest mutations) =>
    (mutations.platformFactory as MockPlatformFactory).createTestRunner()
        as MockTestRunner;

MockSystemInteractions systemOf(MutationTest mutations) =>
    (mutations.platformFactory as MockPlatformFactory).system!;

String? activeIdOf(Map<String, String>? environment) =>
    environment?[activeMutantEnvironmentVariable];

void main() {
  group('schemata', () {
    test('compiles once and switches the active mutant id', () async {
      final mutations = createMutationTest();
      final runner = runnerOf(mutations);
      final system = systemOf(mutations);
      runner.rvReport = undetected;

      await mutations.runMutationTest();

      // checkTests + compile + baseline + one run per mutant
      expect(runner.runCallCount, 5);
      expect(runner.environments.map(activeIdOf).toList(), [
        null,
        '',
        '',
        'm0',
        'm1',
      ]);
      expect(system.fileTexts.first, contains("_mtOn('m0')"));
      expect(system.fileTexts.first, contains("_mtOn('m1')"));
      expect(system.fileTexts.last, source);
      expect(mutations.reporter.testedFiles[sourcePath]!.undetectedCount, 2);
    });

    test('isolates a failing baseline and falls back to classic', () async {
      final mutations = createMutationTest();
      final runner = runnerOf(mutations);
      final system = systemOf(mutations);
      runner.scripted = [
        undetected, // checkTests
        undetected, // batch compile
        detected, // batch baseline fails
        undetected, // isolate [m0] compile
        detected, // isolate [m0] baseline fails -> classic
        undetected, // isolate [m1] compile
        undetected, // isolate [m1] baseline
        undetected, // m1 mutant run
        undetected, // classic run of m0
      ];

      await mutations.runMutationTest();

      expect(runner.runCallCount, 9);
      final results = mutations.reporter.testedFiles[sourcePath]!;
      expect(results.undetectedCount, 2);
      expect(system.fileTexts.last, source);
      // one mutant ran through the classic path (plain mutated text, no guard)
      expect(
        system.fileTexts.any(
          (text) => text.contains('a - b') && !text.contains('_mtOn'),
        ),
        true,
      );
    });

    test('restores the source when the test runner throws', () async {
      final mutations = createMutationTest();
      final runner = runnerOf(mutations);
      final system = systemOf(mutations);
      runner.scripted = [
        undetected, // checkTests
        undetected, // batch compile
        Exception('test runner died'),
      ];

      await expectLater(mutations.runMutationTest(), throwsA(isA<Exception>()));

      expect(system.fileTexts.first, contains('_mtOn'));
      expect(system.fileTexts.last, source);
    });
  });

  group('schemata configuration guard', () {
    test('rejects schemata with concurrency > 1', () {
      expect(
        () => MutationTest(
          [configPath],
          'out',
          false,
          false,
          ReportFormat.NONE,
          ruleFiles: [],
          builtinRules: false,
          quiet: true,
          platform: MockPlatformFactory(),
          allowLocalFull: true,
          concurrency: 2,
          schemata: true,
        ),
        throwsA(isA<MutationError>()),
      );
    });

    test('rejects schemata with sandbox', () {
      expect(
        () => MutationTest(
          [configPath],
          'out',
          false,
          false,
          ReportFormat.NONE,
          ruleFiles: [],
          builtinRules: false,
          quiet: true,
          platform: MockPlatformFactory(),
          allowLocalFull: true,
          sandbox: true,
          schemata: true,
        ),
        throwsA(isA<MutationError>()),
      );
    });

    test(
      'negative control: accepts schemata with concurrency 1 and no sandbox',
      () async {
        final mutations = MutationTest(
          [configPath],
          'out',
          false,
          false,
          ReportFormat.NONE,
          ruleFiles: [],
          builtinRules: false,
          quiet: true,
          platform: MockPlatformFactory(),
          allowLocalFull: true,
          concurrency: 1,
          sandbox: false,
          schemata: true,
        );
        final system =
            (mutations.platformFactory as MockPlatformFactory).system!;
        system.useRealFileSystem = false;
        system.rvFileContents[sourcePath] = source;
        system.rvFileContents[configPath] = config;
        final runner =
            (mutations.platformFactory as MockPlatformFactory)
                    .createTestRunner()
                as MockTestRunner;
        runner.rvReport = undetected;

        await mutations.runMutationTest();

        expect(runner.runCallCount, 5);
        expect(mutations.reporter.testedFiles[sourcePath]!.undetectedCount, 2);
      },
    );
  });
}
