// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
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

/// A [MockTestRunner] that also records the `allowEarlyKill` and `targetFile`
/// arguments of every `run` call, so a test can assert the schemata path
/// passes them (the mock itself only records the per-test targets).
class RecordingMockTestRunner extends MockTestRunner {
  final List<bool?> allowEarlyKillCalls = [];
  final List<String?> targetFileCalls = [];

  @override
  Future<TestReport> run(
    Configuration config,
    SystemInteractions system, {
    bool outputOnFailure = false,
    Map<String, String>? environment,
    bool Function(Command)? include,
    bool allowEarlyKill = true,
    String? targetFile,
    List<String>? testTargets,
  }) async {
    allowEarlyKillCalls.add(allowEarlyKill);
    targetFileCalls.add(targetFile);
    return super.run(
      config,
      system,
      outputOnFailure: outputOnFailure,
      environment: environment,
      include: include,
      allowEarlyKill: allowEarlyKill,
      targetFile: targetFile,
      testTargets: testTargets,
    );
  }
}

/// Installs a fresh recording runner on [mutations] before the run reads it
/// and returns it.
RecordingMockTestRunner installRecordingRunner(MutationTest mutations) {
  final runner = RecordingMockTestRunner();
  (mutations.platformFactory as MockPlatformFactory).runner = runner;
  return runner;
}

/// Builds a [MutationTest] with a pre-seeded mock system (so a coverage lcov
/// is readable by the constructor) and optional cache/resume/maxSurvivors.
MutationTest createMutationTestFor({
  required String src,
  required String cfg,
  String? coveragePath,
  String? coverageLcov,
  String? cacheDirectory,
  String? resumeFile,
  int? maxSurvivors,
}) {
  final platform = MockPlatformFactory();
  final system = MockSystemInteractions();
  platform.system = system;
  system.useRealFileSystem = false;
  system.rvFileContents[sourcePath] = src;
  system.rvFileContents[configPath] = cfg;
  if (coveragePath != null) {
    system.rvFileContents[coveragePath] = coverageLcov!;
  }
  return MutationTest(
    [configPath],
    'out',
    false,
    false,
    ReportFormat.NONE,
    ruleFiles: [],
    builtinRules: false,
    quiet: true,
    platform: platform,
    allowLocalFull: true,
    schemata: true,
    cacheDirectory: cacheDirectory,
    resumeFile: resumeFile,
    maxSurvivors: maxSurvivors,
    coverage: coveragePath,
  );
}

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
  group('schemata contract gaps', () {
    test('compile/baseline pass allowEarlyKill:false and mutant runs pass targetFile', () async {
      final mutations = createMutationTest();
      final runner = installRecordingRunner(mutations);
      runner.rvReport = undetected;

      await mutations.runMutationTest();

      // checkTests(false), compile(false), baseline(false), m0(true), m1(true)
      expect(
        runner.allowEarlyKillCalls,
        [false, false, false, true, true],
        reason: 'compile and baseline must disable early killing; guard runs keep the default',
      );
      // the two per-mutant runs pass the source file so select-tests=imports can target it
      expect(runner.targetFileCalls.sublist(3), [
        sourcePath,
        sourcePath,
      ], reason: 'per-mutant runs must pass targetFile: sourcePath');
    });

    test('cold schemata run records verdicts into the session cache', () async {
      final dir = Directory.systemTemp.createTempSync('schemata-cold-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final mutations = createMutationTestFor(
        src: source,
        cfg: config,
        cacheDirectory: dir.path,
      );
      final runner = runnerOf(mutations);
      runner.rvReport = undetected;

      await mutations.runMutationTest();

      final entries = Directory(dir.path)
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .length;
      expect(entries, 2, reason: 'both guarded mutants recorded a verdict');
    });

    test('warm schemata run replays cached mutants without compiling a schema batch', () async {
      final dir = Directory.systemTemp.createTempSync('schemata-warm-');
      addTearDown(() => dir.deleteSync(recursive: true));
      // cold: populate the cache
      final cold = createMutationTestFor(
        src: source,
        cfg: config,
        cacheDirectory: dir.path,
      );
      final coldRunner = runnerOf(cold);
      coldRunner.rvReport = undetected;
      await cold.runMutationTest();

      // warm: fresh instance, same cache -> every guarded mutant replays
      final warm = createMutationTestFor(
        src: source,
        cfg: config,
        cacheDirectory: dir.path,
      );
      final warmRunner = installRecordingRunner(warm);
      warmRunner.rvReport = undetected;
      await warm.runMutationTest();

      expect(
        warmRunner.runCallCount,
        1,
        reason: 'only checkTests runs; cached mutants replay without a schema batch compile',
      );
      expect(warmRunner.allowEarlyKillCalls, [
        false,
      ], reason: 'no compile/baseline ran in the warm pass');
    });

    test('multi-line mutation with a covered later line runs instead of NotCovered', () async {
      const multiSource = 'int add(int a, int b) => a +\n    b;\n';
      const multiConfig = '''
<mutations version="1.1">
  <files><file>source.dart</file></files>
  <rules>
    <regex id="expr" pattern="a \\+\\n[ \\t]*b"><mutation text="0"/></regex>
  </rules>
  <commands>
    <command group="compile">compile-tool</command>
    <command group="test">test-tool</command>
  </commands>
</mutations>''';
      const lcov = 'SF:source.dart\nDA:1,0\nDA:2,1\nend_of_record\n';
      final mutations = createMutationTestFor(
        src: multiSource,
        cfg: multiConfig,
        coveragePath: 'coverage.info',
        coverageLcov: lcov,
      );
      final runner = runnerOf(mutations);
      runner.rvReport = undetected;

      await mutations.runMutationTest();

      final results = mutations.reporter.testedFiles[sourcePath]!;
      // the two-line mutant (starts on the uncovered line 1, covers line 2)
      // must have been executed, not marked NotCovered
      final executedOnLine1 =
          results.detectedMutations.any((l) => l.line == 1 && l.lineEnd == 2) ||
          results.undetectedMutations.any((l) => l.line == 1 && l.lineEnd == 2);
      expect(
        executedOnLine1,
        isTrue,
        reason: 'the multi-line mutant must be executed, not marked NotCovered',
      );
      expect(
        results.notCoveredByTests.any((l) => l.line == 1 && l.lineEnd == 2),
        isFalse,
        reason: 'the multi-line mutant must not be marked NotCovered',
      );
    });

    test('bail in the first bisected half skips compile+baseline of the second half', () async {
      const bailSource = '''
int add(int a, int b) => a + b;
bool same(int a, int b) => a == b;
bool less(int a, int b) => a < b;
bool zero(int x) => x == 0;
''';
      const bailConfig = '''
<mutations version="1.1">
  <files><file>source.dart</file></files>
  <rules>
    <regex id="plus" pattern="\\+"><mutation text="-"/></regex>
    <regex id="eq" pattern="=="><mutation text="!="/></regex>
    <regex id="lt" pattern="<"><mutation text=">"/></regex>
  </rules>
  <commands>
    <command group="compile">compile-tool</command>
    <command group="test">test-tool</command>
  </commands>
</mutations>''';
      final mutations = createMutationTestFor(
        src: bailSource,
        cfg: bailConfig,
        maxSurvivors: 1,
      );
      final runner = installRecordingRunner(mutations);
      // checkTests, batch compile, batch baseline(fails -> isolate), half0 compile, half0 baseline, m0 run(survivor -> bail)
      runner.scripted = [
        undetected, // checkTests
        undetected, // 4-mutant batch compile
        detected, // 4-mutant batch baseline -> fails -> isolate
        undetected, // half[0] compile
        undetected, // half[0] baseline
        undetected, // half[0] m0 run -> survivor -> bail
      ];
      runner.rvReport = undetected;

      await mutations.runMutationTest();

      // exactly six calls; the second half (m2/m3) and its compile/baseline never ran
      expect(
        runner.runCallCount,
        6,
        reason:
            'the second bisected half must not run after the first half bails',
      );
      final envs = runner.environments.map(activeIdOf).toList();
      expect(
        envs,
        isNot(contains('m2')),
        reason: 'm2 (second half) must not run',
      );
      expect(
        envs,
        isNot(contains('m3')),
        reason: 'm3 (second half) must not run',
      );
    });
  });
}
