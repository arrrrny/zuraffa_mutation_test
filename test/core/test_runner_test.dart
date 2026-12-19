// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:mutation_test/src/configuration/configuration.dart';
import 'package:mutation_test/src/core/core.dart';
import 'package:mutation_test/src/mutation_test.dart';
import 'package:mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
import 'mock_system_interactions.dart';

Command _fixtureCommand(List<String> args) {
  return Command('dart fixture ${args.join(' ')}', 'dart',
      ['test/fixtures/early_kill_fixture.dart', ...args]);
}

Future<bool> _processIsAlive(int pid) async {
  if (Platform.isLinux) {
    return Directory('/proc/$pid').existsSync();
  }
  final result = await Process.run('ps', ['-p', '$pid']);
  return result.exitCode == 0;
}

void main() async {
  test('Run simple process', () async {
    final mock = MockSystemInteractions();
    final Configuration config = Configuration(mock, false);
    config.commands.add(Command('dart --version', 'dart', ['--version']));
    final runner = TestRunner();
    final report = await runner.run(config, mock, outputOnFailure: true);
    expect(report.result, TestResult.Undetected);
    expect(mock.argLine.length, 0);
  });

  test('Run simple process 2', () async {
    final mock = MockSystemInteractions();
    final Configuration config = Configuration(mock, false);
    final cmd = Command('dart --version', 'dart', ['--version']);
    cmd.expectedReturnValue = 1;
    config.commands.add(cmd);
    final runner = TestRunner();
    final report = await runner.run(config, mock, outputOnFailure: true);
    expect(report.result, TestResult.Detected);
    expect(mock.argLine.length, 5);
    expect(mock.argLine[0], 'FAILED: Command: "dart --version"');
    expect(mock.argLine[1].startsWith('Timeout: false (elapsed time:'), true);
    expect(mock.argLine[2], 'Exit code: 0 (expected 1)');
    expect(mock.argLine[3].startsWith('stdout: "'), true);
    expect(mock.argLine[4], 'stderr: ""');
  });

  test('kill', () {
    final runner = TestRunner();
    expect(runner.kill(), false);
  });

  group('early termination', () {
    test('kills the process on the first failure event', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(_fixtureCommand(['fail'])
        ..reporter = 'json'
        ..timeout = const Duration(seconds: 20));
      final stopwatch = Stopwatch()..start();
      final report = await TestRunner().run(config, mock);
      stopwatch.stop();
      expect(report.result, TestResult.Detected);
      expect(report.killingTest, 'failing test');
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 15)));
    });

    test('a killed process is never classified as a timeout', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(_fixtureCommand(['fail'])
        ..reporter = 'json'
        ..timeout = const Duration(seconds: 2));
      final report = await TestRunner().run(config, mock);
      expect(report.result, TestResult.Detected);
      expect(report.killingTest, 'failing test');
    });

    test('kills the child process tree', () async {
      if (Platform.isWindows) {
        return;
      }
      final dir = Directory.systemTemp.createTempSync('early-kill-tree-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final pidFile = '${dir.path}/child.pid';
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(_fixtureCommand(['fail-tree', pidFile])
        ..reporter = 'json'
        ..timeout = const Duration(seconds: 20));
      final report = await TestRunner().run(config, mock);
      expect(report.result, TestResult.Detected);
      final childPid = int.parse(File(pidFile).readAsStringSync());
      var alive = await _processIsAlive(childPid);
      for (var i = 0; i < 20 && alive; ++i) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        alive = await _processIsAlive(childPid);
      }
      expect(alive, false);
    });

    test('a retried test is not killed on an attempt failure', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(_fixtureCommand(['retry-pass'])
        ..reporter = 'json'
        ..retry = 1
        ..timeout = const Duration(seconds: 20));
      final report = await TestRunner().run(config, mock);
      expect(report.result, TestResult.Undetected);
      expect(report.killingTest, isNull);
    });

    test('an attempt failure without retries is killed', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(_fixtureCommand(['retry-pass'])
        ..reporter = 'json'
        ..timeout = const Duration(seconds: 20));
      final report = await TestRunner().run(config, mock);
      expect(report.result, TestResult.Detected);
      expect(report.killingTest, 'flaky test');
    });

    test('a passing json suite is undetected', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(_fixtureCommand(['pass'])
        ..reporter = 'json'
        ..timeout = const Duration(seconds: 20));
      final report = await TestRunner().run(config, mock);
      expect(report.result, TestResult.Undetected);
      expect(report.killingTest, isNull);
    });

    test('the baseline ignores early termination and keeps the full output',
        () async {
      final mutations = MutationTest([], 'out', false, false, ReportFormat.NONE,
          platform: MockPlatformFactory());
      final system = (mutations.platformFactory as MockPlatformFactory).system!;
      final config = Configuration(system, false);
      config.commands.add(_fixtureCommand(['slow-fail'])
        ..reporter = 'json'
        ..failFast = true
        ..timeout = const Duration(seconds: 30));
      await expectLater(mutations.checkTests(config, TestRunner()),
          throwsA(isA<MutationError>()));
      expect(system.argLine.any((line) => line.contains('FINAL DIAGNOSTIC')),
          true);
    });
  });
}
