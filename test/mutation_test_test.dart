// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/mutation_test.dart';
import 'package:mutation_test/src/configuration/configuration.dart';
import 'package:mutation_test/src/core/core.dart';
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
  Future<TestReport> run(Configuration config, SystemInteractions system,
      {bool outputOnFailure = false,
      Map<String, String>? environment,
      bool Function(Command)? include,
      bool allowEarlyKill = true,
      String? targetFile}) async {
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
  Future<TestReport> run(Configuration config, SystemInteractions system,
      {bool outputOnFailure = false,
      Map<String, String>? environment,
      bool Function(Command)? include,
      bool allowEarlyKill = true,
      String? targetFile}) async {
    runCallCount++;
    if (runCallCount == 1) {
      return TestReport(TestResult.Undetected);
    }
    mutationTest?.abortMutationTest();
    return TestReport(TestResult.Undetected);
  }
}

MockPlatformFactory _platform(
    MockTestRunner runner, MockSystemInteractions mock) {
  final platform = MockPlatformFactory();
  platform.system = mock;
  platform.runner = runner;
  return platform;
}

MutationTest _mutationTest(MockPlatformFactory platform) {
  return MutationTest(
      ['config.xml'], 'build/reports', false, false, ReportFormat.NONE,
      platform: platform);
}

void main() {
  group('crash-safe file restoration', () {
    test(
        'U13: original file is restored when a mutation test run throws an exception',
        () async {
      final mock = MockSystemInteractions();
      mock.useRealFileSystem = false;
      mock.rvFileContents['a.dart'] = _source;
      mock.rvFileContents['config.xml'] = _config;
      final platform = _platform(_ThrowingRunner(), mock);
      final mutations = _mutationTest(platform);

      await expectLater(
          mutations.runMutationTest(), throwsA(isA<MutationError>()));
      expect(mock.writes, greaterThanOrEqualTo(2),
          reason: 'mutated text must have been written before the throw');
      expect(mock.argTexts.last, _source,
          reason: 'the original file content must be restored');
    });
  });

  group('abort handling', () {
    test(
        'U14: runMutationTest awaits the in-flight kill before returning on abort',
        () async {
      final mock = MockSystemInteractions();
      mock.useRealFileSystem = false;
      mock.rvFileContents['a.dart'] = _source;
      mock.rvFileContents['config.xml'] = _config;
      final runner = _AwaitTrackingRunner();
      final platform = _platform(runner, mock);
      final mutations = _mutationTest(platform);
      runner.mutationTest = mutations;

      await mutations.runMutationTest();
      expect(runner.killCallCount, greaterThanOrEqualTo(1),
          reason: 'abort must kill the in-flight test process');
      expect(runner.whenKilledAwaited, isTrue,
          reason: 'the sweep must wait for the kill to complete');
      expect(mock.argTexts.last, _source,
          reason: 'the original file content must be restored on abort');
    });
  });
}
