// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/per_test_coverage.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/test_events.dart';
import 'package:zuraffa_mutation_test/src/core/test_runner.dart';
import 'package:zuraffa_mutation_test/src/core/test_selection.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import '../full_test.dart' show file1, file1Path, file2, file2Path;
import 'mock_platform_factory.dart';
import 'mock_system_interactions.dart';
import 'mock_test_runner.dart';

void main() {
  group('TestEventMonitor killing test file', () {
    test('resolves the suite path of the failing test', () {
      final monitor = TestEventMonitor();
      monitor.feedChunk(
        '{"type":"suite","suite":{"id":0,"platform":"vm","path":"test/fast_test.dart"}}\n',
      );
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":1,"name":"kills the mutant","suiteID":0}}\n',
      );
      expect(
        monitor.feedChunk(
          '{"type":"testDone","testID":1,"result":"failure"}\n',
        ),
        true,
      );
      expect(monitor.killingTest, 'kills the mutant');
      expect(monitor.killingTestFile, 'test/fast_test.dart');
    });

    test('captures the failing test\'s own duration', () {
      final monitor = TestEventMonitor();
      monitor.feedChunk(
        '{"type":"suite","suite":{"id":0,"path":"test/a_test.dart"}}\n',
      );
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":1,"name":"slow","suiteID":0}}\n',
      );
      monitor.feedChunk(
        '{"type":"testDone","testID":1,"result":"failure","time":42}\n',
      );
      expect(monitor.killingTestDurationMs, 42);
    });

    test('a failure without a suite reports no file', () {
      final monitor = TestEventMonitor();
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":1,"name":"orphan","suiteID":9}}\n',
      );
      expect(
        monitor.feedChunk(
          '{"type":"testDone","testID":1,"result":"failure"}\n',
        ),
        true,
      );
      expect(monitor.killingTest, 'orphan');
      expect(monitor.killingTestFile, isNull);
    });
  });

  group('PerTestCoverageIndex ordering', () {
    test('ties break by path so the order is deterministic', () {
      final index = PerTestCoverageIndex();
      index.record('lib/a.dart', 5, 'test/b_test.dart', 100.0);
      index.record('lib/a.dart', 5, 'test/a_test.dart', 100.0);
      index.record('lib/a.dart', 5, 'test/c_test.dart', 100.0);
      expect(index.orderedTargets('lib/a.dart', 5), [
        'test/a_test.dart',
        'test/b_test.dart',
        'test/c_test.dart',
      ]);
    });

    test('an empty test path is never recorded', () {
      final index = PerTestCoverageIndex();
      index.record('lib/a.dart', 5, '', 100.0);
      index.recordKill('lib/a.dart', 5, '', 100.0);
      expect(index.hasTargetsFor('lib/a.dart', 5), isFalse);
    });

    test('recordKill adds an unknown killer', () {
      final index = PerTestCoverageIndex();
      index.recordKill('lib/a.dart', 5, 'test/new_test.dart', 40.0);
      final target = index.targetsFor('lib/a.dart', 5).single;
      expect(target.path, 'test/new_test.dart');
      expect(target.kills, 1);
      expect(target.durationMs, 40.0);
    });
  });

  group('TestSelectionEngine.commandForTests', () {
    test('keeps the given order and expands the {tests} placeholder', () {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      final config = Configuration(mock, false);
      final cmd = Command('dart test --concurrency=2 {tests}', 'dart', [
        'test',
        '--concurrency=2',
        '{tests}',
      ]);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final result = engine.commandForTests(cmd, [
        'test/z_slow_test.dart',
        'test/a_fast_test.dart',
      ]);
      expect(result.arguments, [
        'test',
        '--concurrency=2',
        'test/z_slow_test.dart',
        'test/a_fast_test.dart',
      ]);
    });

    test('leaves a non-test command untouched', () {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      final config = Configuration(mock, false);
      final cmd = Command('make -j8', 'make', ['-j8']);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final result = engine.commandForTests(cmd, ['test/a_test.dart']);
      expect(identical(result, cmd), isTrue);
      expect(result.arguments, ['-j8']);
    });

    test('replaces configured test roots and appends the targets', () {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      mock.rvDirectories.add('test/domain');
      mock.rvDirectoryContents['test/domain'] = ['test/domain/x_test.dart'];
      final config = Configuration(mock, false);
      final cmd = Command('dart test test/domain', 'dart', [
        'test',
        'test/domain',
      ]);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final result = engine.commandForTests(cmd, [
        'test/z_test.dart',
        'test/a_test.dart',
      ]);
      expect(result.arguments, [
        'test',
        'test/z_test.dart',
        'test/a_test.dart',
      ]);
    });
  });

  group('per-test coverage wiring', () {
    test(
      'W1: the runner receives the ordered targets of the mutated line',
      () async {
        final harness = _Harness();
        for (var line = 1; line <= 40; line++) {
          harness.index.record(file1Path, line, 'test/slow_test.dart', 500.0);
          harness.index.record(file1Path, line, 'test/fast_test.dart', 20.0);
          harness.index.record(file2Path, line, 'test/slow_test.dart', 500.0);
          harness.index.record(file2Path, line, 'test/fast_test.dart', 20.0);
        }
        final run = harness.build();
        await run.runMutationTest();
        expect(harness.runner.targetsCalls.length, greaterThan(1));
        for (final targets in harness.runner.targetsCalls.skip(1)) {
          expect(targets, ['test/fast_test.dart', 'test/slow_test.dart']);
        }
      },
    );

    test(
      'W2: a line without per-test data runs the file-level suite',
      () async {
        final harness = _Harness();
        harness.index.record(file1Path, 1, 'test/only_line_one_test.dart', 5.0);
        final run = harness.build();
        harness.runner.rvReport = TestReport(TestResult.Undetected);
        harness.runner.scripted = [];
        await run.runMutationTest();
        expect(harness.runner.targetsCalls.length, greaterThan(1));
        for (final targets in harness.runner.targetsCalls) {
          expect(targets, isNull);
        }
      },
    );

    test('W4: a recorded kill becomes the first target of the next mutant on '
        'that line', () async {
      final harness = _Harness();
      final run = harness.build();
      await run.runMutationTest();
      final perMutant = harness.runner.targetsCalls.skip(1).toList();
      expect(perMutant.first, isNull, reason: 'nothing is known upfront');
      expect(
        perMutant,
        anyElement(equals(['test/fast_test.dart'])),
        reason: 'later mutants on a killed line start with the killer',
      );
      expect(
        perMutant.where((t) => t == null).length,
        greaterThan(1),
        reason: 'lines without a recorded kill still run the file-level suite',
      );
    });

    test('W3: kills are recorded by test file and written back', () async {
      final harness = _Harness();
      for (var line = 1; line <= 40; line++) {
        harness.index.record(file1Path, line, 'test/slow_test.dart', 500.0);
      }
      final run = harness.build(writeTo: 'per-test-out.json');
      await run.runMutationTest();
      final written = harness
          .system
          .fileTexts[harness.system.filePaths.indexOf('per-test-out.json')];
      final json = jsonDecode(written) as Map<String, dynamic>;
      final restored = PerTestCoverageIndex.fromJson(json);
      final killers = <String>{};
      for (final line in restored.linesOf(file1Path)) {
        killers.addAll(
          restored
              .targetsFor(file1Path, line)
              .where((t) => t.kills > 0)
              .map((t) => t.path),
        );
      }
      expect(killers, {'test/fast_test.dart'});
    });

    test('W5: --write-per-test-coverage alone still records kills', () async {
      final harness = _Harness();
      final run = harness.build(writeTo: 'per-test-out.json', load: false);
      await run.runMutationTest();
      final written = harness
          .system
          .fileTexts[harness.system.filePaths.indexOf('per-test-out.json')];
      final json = jsonDecode(written) as Map<String, dynamic>;
      expect(json, isNotEmpty);
    });

    test('W6: an existing index is never replaced with an empty one', () async {
      final harness = _Harness();
      final run = harness.build(writeTo: 'per-test.json', load: false);
      harness.runner
        ..rvReport = TestReport(TestResult.Undetected)
        ..scripted = [];
      await run.runMutationTest();
      expect(harness.system.filePaths, isNot(contains('per-test.json')));
    });

    test('W7: an absolute suite path is stored relative to the project '
        'root', () async {
      final harness = _Harness();
      final run = harness.build(writeTo: 'per-test-out.json');
      harness.runner
        ..rvReport = TestReport(
          TestResult.Detected,
          killingTest: 'kills the mutant',
          killingTestFile: p.absolute('test/fast_test.dart'),
          killingTestDurationMs: 12,
        )
        ..scripted = [TestReport(TestResult.Undetected)];
      await run.runMutationTest();
      final written = harness
          .system
          .fileTexts[harness.system.filePaths.indexOf('per-test-out.json')];
      final restored = PerTestCoverageIndex.fromJson(
        jsonDecode(written) as Map<String, dynamic>,
      );
      final targets = restored
          .linesOf(file1Path)
          .expand((line) => restored.targetsFor(file1Path, line))
          .toList();
      expect(targets.map((t) => t.path).toSet(), {'test/fast_test.dart'});
      expect(targets.every((t) => !p.isAbsolute(t.path)), isTrue);
      expect(targets.every((t) => t.durationMs == 12.0), isTrue);
    });

    test('W8: a warm-cache replay records the killed line into writePerTestCoverage', () async {
      final scratch = Directory.systemTemp.createTempSync('zmt-replay-');
      addTearDown(() => scratch.deleteSync(recursive: true));
      const perTestIn = 'per-test-in.json';
      const perTestOut = 'per-test-out.json';

      // Pass 1: execute every mutant and store its verdict (with the kill
      // fields once the fix lands) in the cache.
      final first = _ReplayPass('${scratch.path}/cache', perTestIn, null)
        ..build();
      await first.execute();

      // Pass 2: warm cache — every mutant replays — while writing the
      // per-test coverage. The replayed kills must land in the output.
      final second = _ReplayPass('${scratch.path}/cache', perTestIn, perTestOut)
        ..build();
      await second.execute();
      expect(
        second.run.reporter.cacheHits,
        second.run.total,
        reason: 'the second pass must replay every mutant from the warm cache',
      );

      final written =
          second.system.fileTexts[second.system.filePaths.indexOf(perTestOut)];
      expect(written, isNotNull, reason: 'the per-test coverage was written');
      final restored = PerTestCoverageIndex.fromJson(
        jsonDecode(written) as Map<String, dynamic>,
      );
      final killers = <String>{};
      final durations = <double>{};
      for (final file in [file1Path, file2Path]) {
        for (final line in restored.linesOf(file)) {
          for (final target in restored.targetsFor(file, line)) {
            if (target.kills > 0) {
              killers.add(target.path);
              durations.add(target.durationMs);
            }
          }
        }
      }
      expect(killers, contains('test/fast_test.dart'));
      expect(durations, contains(42.0));
    });
  });

  group('per-test prioritized wiring', () {
    MockSystemInteractions mockWithA() {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      mock.rvFileContents.addAll({
        'pubspec.yaml': 'name: pkg\n',
        'lib/a.dart': 'int a = 0;',
        'test/a_test.dart': "import 'package:pkg/a.dart';",
        'test/b_test.dart': "import 'package:pkg/a.dart';",
        'test/c_test.dart': 'void main() {}',
      });
      mock.rvDirectories.addAll(['lib', 'test']);
      mock.rvDirectoryContents.addAll({
        'lib': ['lib/a.dart'],
        'test': ['test/a_test.dart', 'test/b_test.dart', 'test/c_test.dart'],
      });
      return mock;
    }

    test(
      'W-P1: the index orders the killer first and the sibling behind it',
      () {
        final mock = mockWithA();
        final config = Configuration(mock, false);
        config.selectTests = TestSelection.imports;
        final cmd = Command('dart test {tests}', 'dart', ['test', '{tests}']);
        config.commands.add(cmd);
        final index = PerTestCoverageIndex();
        index.recordKill('lib/a.dart', 5, 'test/a_test.dart', 10.0);
        index.record('lib/a.dart', 5, 'test/b_test.dart', 30.0);
        final engine = TestSelectionEngine(mock, config);
        final ordered = index.orderedTargets('lib/a.dart', 5);
        expect(ordered, ['test/a_test.dart', 'test/b_test.dart']);
        final result = engine.commandForPrioritizedTests(
          cmd,
          ordered,
          'lib/a.dart',
        )!;
        expect(result.arguments, [
          'test',
          'test/a_test.dart',
          'test/b_test.dart',
        ]);
      },
    );

    test(
      'W-R1: disjoint command roots never receive the other root\'s tests',
      () {
        final mock = MockSystemInteractions()..useRealFileSystem = false;
        mock.rvFileContents.addAll({
          'pubspec.yaml': 'name: pkg\n',
          'lib/a.dart': 'int a = 0;',
          'test/domain/x_test.dart': "import 'package:pkg/a.dart';",
          'test/data/y_test.dart': "import 'package:pkg/a.dart';",
        });
        mock.rvDirectories.addAll(['lib', 'test/domain', 'test/data']);
        mock.rvDirectoryContents.addAll({
          'lib': ['lib/a.dart'],
          'test/domain': ['test/domain/x_test.dart'],
          'test/data': ['test/data/y_test.dart'],
        });
        final config = Configuration(mock, false);
        config.selectTests = TestSelection.imports;
        final dartCmd = Command('dart test test/domain', 'dart', [
          'test',
          'test/domain',
        ]);
        final flutterCmd = Command('flutter test test/data', 'flutter', [
          'test',
          'test/data',
        ]);
        config.commands.addAll([dartCmd, flutterCmd]);
        final engine = TestSelectionEngine(mock, config);
        final dartResult = engine.commandForPrioritizedTests(dartCmd, [
          'test/data/y_test.dart',
        ], 'lib/a.dart')!;
        expect(dartResult.arguments, ['test', 'test/domain/x_test.dart']);
        final flutterResult = engine.commandForPrioritizedTests(flutterCmd, [
          'test/domain/x_test.dart',
        ], 'lib/a.dart')!;
        expect(flutterResult.arguments, ['test', 'test/data/y_test.dart']);
      },
    );

    test('W-D1: a deleted preferred path is filtered and never reaches the '
        'command', () {
      final mock = mockWithA();
      final config = Configuration(mock, false);
      config.selectTests = TestSelection.imports;
      final cmd = Command('dart test {tests}', 'dart', ['test', '{tests}']);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final result = engine.commandForPrioritizedTests(cmd, [
        'test/deleted_test.dart',
        'test/a_test.dart',
      ], 'lib/a.dart')!;
      expect(result.arguments, [
        'test',
        'test/a_test.dart',
        'test/b_test.dart',
      ]);
    });

    test(
      'W-A1: always-run tests remain included behind the preferred killers',
      () {
        final mock = mockWithA();
        mock.rvFileContents['test/integration/e2e_test.dart'] =
            'void main() {}';
        mock.rvDirectories.add('test/integration');
        mock.rvDirectoryContents['test/integration'] = [
          'test/integration/e2e_test.dart',
        ];
        final config = Configuration(mock, false);
        config.selectTests = TestSelection.imports;
        config.alwaysRunTests = [PathMatcher('test/integration/**', false)];
        final cmd = Command('dart test {tests}', 'dart', ['test', '{tests}']);
        config.commands.add(cmd);
        final engine = TestSelectionEngine(mock, config);
        final result = engine.commandForPrioritizedTests(cmd, [
          'test/a_test.dart',
        ], 'lib/a.dart')!;
        expect(result.arguments, contains('test/a_test.dart'));
        expect(result.arguments, contains('test/integration/e2e_test.dart'));
        expect(
          result.arguments.indexOf('test/a_test.dart'),
          lessThan(result.arguments.indexOf('test/integration/e2e_test.dart')),
        );
      },
    );

    test(
      'R1: TestRunner.run runs the killers first, then the rest of the '
      'eligible suite (regression: the old route ran only the targets)',
      () async {
        final mock = MockSystemInteractions()..useRealFileSystem = false;
        mock.rvFileContents['test/a_test.dart'] = '';
        mock.rvFileContents['test/b_test.dart'] = '';
        mock.rvDirectories.add('test');
        mock.rvDirectoryContents['test'] = [
          'test/a_test.dart',
          'test/b_test.dart',
        ];
        final config = Configuration(mock, false);
        config.selectTests = TestSelection.none;
        final cmd = Command('sh -c "echo {tests}; exit 1"', 'sh', [
          '-c',
          'echo {tests}; exit 1',
        ]);
        config.commands.add(cmd);
        final runner = TestRunner()..allowLocalFull = true;
        final report = await runner.run(
          config,
          mock,
          targetFile: 'lib/a.dart',
          testTargets: ['test/a_test.dart'],
          outputOnFailure: true,
        );
        expect(report.result, TestResult.Detected);
        final captured = mock.argLine.join('\n');
        final a = captured.indexOf('test/a_test.dart');
        final b = captured.indexOf('test/b_test.dart');
        expect(a, greaterThanOrEqualTo(0));
        expect(
          b,
          greaterThan(a),
          reason: 'the sibling must run after the killer',
        );
      },
    );
  });
}

class _Harness {
  final index = PerTestCoverageIndex();
  late final MockSystemInteractions system;
  late final MockTestRunner runner;

  MutationTest build({String? writeTo, bool load = true}) {
    final factory = MockPlatformFactory();
    system =
        factory.createSystemInteractions(quiet: true) as MockSystemInteractions;
    system.useRealFileSystem = false;
    system.rvFiles = [file1Path, file2Path];
    system.rvFileContents[file1Path] = file1;
    system.rvFileContents[file2Path] = file2;
    system.rvFileContents['pubspec.yaml'] = 'bla';
    system.rvFileContents['per-test.json'] = jsonEncode(index.toJson());
    final run = MutationTest(
      [],
      'out',
      false,
      false,
      ReportFormat.NONE,
      ruleFiles: [],
      builtinRules: true,
      quiet: true,
      platform: factory,
      allowLocalFull: true,
      perTestCoverage: load ? 'per-test.json' : null,
      writePerTestCoverage: writeTo,
    );
    runner = factory.createTestRunner() as MockTestRunner;
    runner
      ..scripted = [TestReport(TestResult.Undetected)]
      ..rvReport = TestReport(
        TestResult.Detected,
        killingTest: 'kills the mutant',
        killingTestFile: 'test/fast_test.dart',
      );
    return run;
  }
}

/// One pass of the warm-cache replay scenario: executes or replays every
/// mutant, seeding an empty per-test index and optionally writing the updated
/// one. The runner reports an undetected baseline and a detected verdict with
/// a killing file (42 ms) for every mutant.
class _ReplayPass {
  _ReplayPass(this.cacheDir, this.perTestIn, this.writeTo);

  final String cacheDir;
  final String perTestIn;
  final String? writeTo;
  late final MockPlatformFactory factory;
  late final MockSystemInteractions system;
  late final MutationTest run;

  void build() {
    factory = MockPlatformFactory();
    system =
        factory.createSystemInteractions(quiet: true) as MockSystemInteractions;
    system.useRealFileSystem = false;
    system.rvFiles = [file1Path, file2Path];
    system.rvFileContents[file1Path] = file1;
    system.rvFileContents[file2Path] = file2;
    system.rvFileContents['pubspec.yaml'] = 'bla';
    system.rvFileContents[perTestIn] = jsonEncode(
      PerTestCoverageIndex().toJson(),
    );
    run = MutationTest(
      [],
      'out',
      false,
      false,
      ReportFormat.NONE,
      ruleFiles: [],
      builtinRules: true,
      quiet: true,
      platform: factory,
      allowLocalFull: true,
      cacheDirectory: cacheDir,
      perTestCoverage: perTestIn,
      writePerTestCoverage: writeTo,
    );
    (run.platformFactory as MockPlatformFactory).runner = MockTestRunner()
      ..scripted = [TestReport(TestResult.Undetected)]
      ..rvReport = TestReport(
        TestResult.Detected,
        killingTest: 'kills the mutant',
        killingTestFile: 'test/fast_test.dart',
        killingTestDurationMs: 42,
      );
  }

  Future<void> execute() => run.runMutationTest();
}
