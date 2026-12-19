// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:mutation_test/src/core/commands.dart';
import 'package:mutation_test/src/configuration/configuration.dart';
import 'package:mutation_test/src/core/test_runner.dart';
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

final _posixOnly = Platform.isWindows ? 'POSIX-only process test' : null;

bool _isAlive(int pid) {
  final result = Process.runSync('ps', ['-p', '$pid']);
  return result.exitCode == 0;
}

int? _readPidFile(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    return null;
  }
  return int.tryParse(file.readAsStringSync().trim());
}

/// Polls until [condition] is true or [timeout] elapses.
Future<bool> _waitFor(bool Function() condition,
    {Duration timeout = const Duration(seconds: 10)}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < timeout) {
    if (condition()) {
      return true;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return condition();
}

void main() async {
  final mock = MockSystemInteractions();
  test('Run simple process', () async {
    Configuration config = Configuration(mock, false);
    config.commands.add(Command('dart --version', 'dart', ['--version']));
    var runner = TestRunner();
    final report = await runner.run(config, mock, outputOnFailure: true);
    expect(report.result, TestResult.Undetected);
    expect(mock.argLine.length, 0);
  });

  test('Run simple process 2', () async {
    Configuration config = Configuration(mock, false);
    var cmd = Command('dart --version', 'dart', ['--version']);
    cmd.expectedReturnValue = 1;
    config.commands.add(cmd);
    var runner = TestRunner();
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
    var runner = TestRunner();
    expect(runner.kill(), false);
  });

  group('bounded output capture', () {
    test(
        'U9: large output is capped to a bounded tail that keeps the newest lines',
        () async {
      mock.clear();
      final config = Configuration(mock, false);
      final cmd = Command('print many lines', 'sh', [
        '-c',
        r'i=1; while [ $i -le 30000 ]; do echo "line $i"; i=$((i+1)); done'
      ]);
      cmd.expectedReturnValue = 1;
      cmd.timeout = const Duration(seconds: 120);
      config.commands.add(cmd);
      final runner = TestRunner();
      final report = await runner.run(config, mock, outputOnFailure: true);
      expect(report.result, TestResult.Detected);
      final stdoutLine =
          mock.argLine.firstWhere((l) => l.startsWith('stdout: "'));
      expect(stdoutLine, contains('line 30000'));
      expect(stdoutLine.length, lessThan(70000),
          reason: 'captured output must stay bounded');
    }, skip: _posixOnly);

    test('U11: output printed on failure shows the captured text', () async {
      mock.clear();
      final config = Configuration(mock, false);
      final cmd =
          Command('print', 'sh', ['-c', 'echo hello-stderr >&2; echo out']);
      cmd.expectedReturnValue = 1;
      config.commands.add(cmd);
      final runner = TestRunner();
      final report = await runner.run(config, mock, outputOnFailure: true);
      expect(report.result, TestResult.Detected);
      expect(mock.argLine.any((l) => l.contains('out')), isTrue);
      expect(mock.argLine.any((l) => l.contains('hello-stderr')), isTrue);
    }, skip: _posixOnly);
  });

  group('process tree termination on timeout', () {
    test(
        'U10: timeout kills the descendant tree, not only the direct child',
        () async {
      final dir = Directory.systemTemp.createTempSync('zmt-tree-');
      addTearDown(() {
        final leftover = _readPidFile('${dir.path}/gc.pid');
        if (leftover != null && _isAlive(leftover)) {
          Process.killPid(leftover, ProcessSignal.sigkill);
        }
        dir.deleteSync(recursive: true);
      });
      final config = Configuration(MockSystemInteractions(), false);
      final cmd = Command('spawn grandchild', 'sh',
          ['-c', r'sleep 300 & echo $! > gc.pid; wait']);
      cmd.directory = dir.path;
      cmd.timeout = const Duration(seconds: 2);
      config.commands.add(cmd);
      final runner = TestRunner();
      final report = await runner.run(config, MockSystemInteractions(),
          outputOnFailure: false);
      expect(report.result, TestResult.Timeout);
      final grandchild = _readPidFile('${dir.path}/gc.pid');
      expect(grandchild, isNotNull,
          reason: 'the test setup must record the grandchild pid');
      final gone = await _waitFor(() => !_isAlive(grandchild!),
          timeout: const Duration(seconds: 5));
      expect(gone, isTrue,
          reason: 'grandchild process must be terminated on timeout');
    }, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 60)));
  });
}
