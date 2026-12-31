// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:test/test.dart';

import 'core/mock_platform_factory.dart';
import 'core/mock_system_interactions.dart';
import 'core/mock_test_runner.dart';

const _source = 'int a = 1 + 2;\n';
const _config = '''
<mutations version="1.0">
  <files>
    <file>a.dart</file>
  </files>
  <commands>
    <command>echo test</command>
  </commands>
</mutations>
''';

class _ThrowingRunner extends MockTestRunner {
  int calls = 0;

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
    calls++;
    if (calls == 1) {
      return TestReport(TestResult.Undetected);
    }
    throw Exception('simulated process spawn failure');
  }
}

class _AwaitTrackingRunner extends MockTestRunner {
  bool whenKilledAwaited = false;
  MutationTest? mutationTest;

  @override
  Future<void> whenKilled() async {
    whenKilledAwaited = true;
  }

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
    runCallCount++;
    if (runCallCount == 1) {
      return TestReport(TestResult.Undetected);
    }
    mutationTest?.abortMutationTest();
    return TestReport(TestResult.Undetected);
  }
}

/// Fails the write that restores the original source, as a full disk would.
class _RestoreFailingSystem extends MockSystemInteractions {
  @override
  void writeFile(String path, String text) {
    if (text == _source) {
      throw FileSystemException('disk full', path);
    }
    super.writeFile(path, text);
  }
}

/// Completes [whenKilled] asynchronously and records whether the source was
/// restored before it finished.
class _AsyncKillRunner extends MockTestRunner {
  bool killCompleted = false;
  bool restoredBeforeKill = false;
  MutationTest? mutationTest;

  @override
  Future<void> whenKilled() async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    killCompleted = true;
  }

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
    runCallCount++;
    if (runCallCount == 1) {
      return TestReport(TestResult.Undetected);
    }
    mutationTest?.abortMutationTest();
    return TestReport(TestResult.Undetected);
  }
}

/// Records whether the source restore happened before the kill finished.
class _RestoreOrderSystem extends MockSystemInteractions {
  _RestoreOrderSystem(this.runner);

  final _AsyncKillRunner runner;

  @override
  void writeFile(String path, String text) {
    if (text == _source && !runner.killCompleted) {
      runner.restoredBeforeKill = true;
    }
    super.writeFile(path, text);
  }
}

MockPlatformFactory _platform(
  MockTestRunner runner,
  MockSystemInteractions mock,
) {
  final platform = MockPlatformFactory();
  platform.system = mock;
  platform.runner = runner;
  return platform;
}

MutationTest _mutationTest(MockPlatformFactory platform) {
  return MutationTest(
    ['config.xml'],
    'build/reports',
    false,
    false,
    ReportFormat.NONE,
    platform: platform,
    allowLocalFull: true,
  );
}

void main() {
  group('crash-safe file restoration', () {
    test('U13: original file is restored when a mutation test run throws an exception', () async {
      final mock = MockSystemInteractions();
      mock.useRealFileSystem = false;
      mock.rvFileContents['a.dart'] = _source;
      mock.rvFileContents['config.xml'] = _config;
      final platform = _platform(_ThrowingRunner(), mock);
      final mutations = _mutationTest(platform);

      await expectLater(
        mutations.runMutationTest(),
        throwsA(isA<MutationError>()),
      );
      expect(
        mock.writes,
        greaterThanOrEqualTo(2),
        reason: 'mutated text must have been written before the throw',
      );
      expect(
        mock.argTexts.last,
        _source,
        reason: 'the original file content must be restored',
      );
    });

    test(
      'U24: a restore failure does not mask the original exception',
      () async {
        final mock = _RestoreFailingSystem();
        mock.useRealFileSystem = false;
        mock.rvFileContents['a.dart'] = _source;
        mock.rvFileContents['config.xml'] = _config;
        final platform = _platform(_ThrowingRunner(), mock);
        final mutations = _mutationTest(platform);

        await expectLater(
          mutations.runMutationTest(),
          throwsA(
            isA<MutationError>().having(
              (e) => e.toString(),
              'message',
              contains('simulated process spawn failure'),
            ),
          ),
        );
      },
    );
  });

  group('abort handling', () {
    test('U14: runMutationTest awaits the in-flight kill before returning on abort', () async {
      final mock = MockSystemInteractions();
      mock.useRealFileSystem = false;
      mock.rvFileContents['a.dart'] = _source;
      mock.rvFileContents['config.xml'] = _config;
      final runner = _AwaitTrackingRunner();
      final platform = _platform(runner, mock);
      final mutations = _mutationTest(platform);
      runner.mutationTest = mutations;

      await mutations.runMutationTest();
      expect(
        runner.killCallCount,
        greaterThanOrEqualTo(1),
        reason: 'abort must kill the in-flight test process',
      );
      expect(
        runner.whenKilledAwaited,
        isTrue,
        reason: 'the sweep must wait for the kill to complete',
      );
      expect(
        mock.argTexts.last,
        _source,
        reason: 'the original file content must be restored on abort',
      );
    });

    test(
      'U25: abort restores the source only after the in-flight kill ends',
      () async {
        final runner = _AsyncKillRunner();
        final mock = _RestoreOrderSystem(runner);
        mock.useRealFileSystem = false;
        mock.rvFileContents['a.dart'] = _source;
        mock.rvFileContents['config.xml'] = _config;
        final platform = _platform(runner, mock);
        final mutations = _mutationTest(platform);
        runner.mutationTest = mutations;

        await mutations.runMutationTest();
        expect(
          runner.restoredBeforeKill,
          isFalse,
          reason: 'a still-running test must not observe the restored file',
        );
      },
    );
  });

  group('F1 constructor projectRoot wiring', () {
    test(
      'constructor resolves LCOV paths against projectRoot, not CWD (E3)',
      () {
        const lcov = 'SF:lib/sample.dart\nDA:1,0\nend_of_record\n';
        final projectDir = Directory.systemTemp.createTempSync('mt_ctor_root_');
        addTearDown(() => projectDir.deleteSync(recursive: true));
        final lcovFile = File('${projectDir.path}/coverage.info')
          ..writeAsStringSync(lcov);
        final saved = Directory.current;
        addTearDown(() => Directory.current = saved);
        Directory.current = Directory.systemTemp.resolveSymbolicLinksSync();

        final mutations = MutationTest(
          ['lib/sample.dart'],
          'out.json',
          false,
          false,
          ReportFormat.NONE,
          coverage: lcovFile.path,
          projectRoot: projectDir.path,
        );
        expect(
          mutations.coverageData.isCoveredByTests(
            '${projectDir.path}/lib/sample.dart',
            1,
          ),
          isFalse,
          reason:
              'uncovered line 1 must not fail open when the constructor omits '
              'projectRoot from ProjectLineCoverage.fromLCOV',
        );
      },
    );
  });

  group('MT-19 run collaborators are final constructor state', () {
    test('reporter, bar, system, platformFactory and coverageData are set '
        'when construction returns', () {
      final mutations = MutationTest(
        ['lib/sample.dart'],
        'out.json',
        false,
        false,
        ReportFormat.NONE,
      );
      expect(mutations.reporter, isA<ReportData>());
      expect(mutations.bar, isA<AppProgressBar>());
      expect(mutations.system, isA<SystemInteractions>());
      expect(mutations.platformFactory, isA<PlatformFactory>());
      expect(mutations.coverageData, isA<ProjectLineCoverage>());
    });

    test('the five fields are declared final in the class source', () {
      final source = File('lib/src/mutation_test/mutation_test_class.dart')
          .readAsStringSync();
      for (final field in [
        'ReportData reporter',
        'AppProgressBar bar',
        'SystemInteractions system',
        'PlatformFactory platformFactory',
        'ProjectLineCoverage coverageData',
      ]) {
        expect(
          source,
          contains('final $field;'),
          reason:
              '$field must be final: it is assigned once in the '
              'constructor and a late field here can only ever mask a '
              'LateInitializationError',
        );
      }
      expect(
        source,
        isNot(contains('late ReportData reporter')),
        reason: 'no late run collaborators remain',
      );
    });
  });
}
