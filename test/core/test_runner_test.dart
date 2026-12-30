// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/mutation_test.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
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
Future<bool> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < timeout) {
    if (condition()) {
      return true;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return condition();
}

Command _fixtureCommand(List<String> args) {
  return Command('dart fixture ${args.join(' ')}', 'dart', [
    'test/fixtures/early_kill_fixture.dart',
    ...args,
  ]);
}

Future<bool> _processIsAlive(int pid) async {
  if (Platform.isLinux) {
    return Directory('/proc/$pid').existsSync();
  }
  final result = await Process.run('ps', ['-p', '$pid']);
  return result.exitCode == 0;
}

/// Runs a POSIX process-integration test: skipped on Windows (no `sh`/`ps`/
/// `kill`/`pgrep`/`pkill`), with the repo's standard reason; run elsewhere.
void posixTest(
  String description,
  FutureOr<dynamic> Function() body, {
  Timeout? timeout,
}) => test(description, body, timeout: timeout, skip: _posixOnly);

void main() async {
  test('Run simple process', () async {
    final mock = MockSystemInteractions();
    final Configuration config = Configuration(mock, false);
    config.commands.add(Command('dart --version', 'dart', ['--version']));
    final runner = TestRunner()..allowLocalFull = true;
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
    final runner = TestRunner()..allowLocalFull = true;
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
    final runner = TestRunner()..allowLocalFull = true;
    expect(runner.kill(), false);
  });

  group('bounded output capture', () {
    final mock = MockSystemInteractions();

    test('U9: large output is capped to a bounded tail that keeps the newest lines', () async {
      mock.clear();
      final config = Configuration(mock, false);
      final cmd = Command('print many lines', 'sh', [
        '-c',
        r'i=1; while [ $i -le 30000 ]; do echo "line $i"; i=$((i+1)); done',
      ]);
      cmd.expectedReturnValue = 1;
      cmd.timeout = const Duration(seconds: 120);
      config.commands.add(cmd);
      final runner = TestRunner()..allowLocalFull = true;
      final report = await runner.run(config, mock, outputOnFailure: true);
      expect(report.result, TestResult.Detected);
      final stdoutLine = mock.argLine.firstWhere(
        (l) => l.startsWith('stdout: "'),
      );
      expect(stdoutLine, contains('line 30000'));
      expect(
        stdoutLine.length,
        lessThan(70000),
        reason: 'captured output must stay bounded',
      );
    }, skip: _posixOnly);

    test('U11: output printed on failure shows the captured text', () async {
      mock.clear();
      final config = Configuration(mock, false);
      final cmd = Command('print', 'sh', [
        '-c',
        'echo hello-stderr >&2; echo out',
      ]);
      cmd.expectedReturnValue = 1;
      config.commands.add(cmd);
      final runner = TestRunner()..allowLocalFull = true;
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
        final cmd = Command('spawn grandchild', 'sh', [
          '-c',
          r'sleep 300 & echo $! > gc.pid; wait',
        ]);
        cmd.directory = dir.path;
        cmd.timeout = const Duration(seconds: 2);
        config.commands.add(cmd);
        final runner = TestRunner()..allowLocalFull = true;
        final report = await runner.run(
          config,
          MockSystemInteractions(),
          outputOnFailure: false,
        );
        expect(report.result, TestResult.Timeout);
        final grandchild = _readPidFile('${dir.path}/gc.pid');
        expect(
          grandchild,
          isNotNull,
          reason: 'the test setup must record the grandchild pid',
        );
        final gone = await _waitFor(
          () => !_isAlive(grandchild!),
          timeout: const Duration(seconds: 5),
        );
        expect(
          gone,
          isTrue,
          reason: 'grandchild process must be terminated on timeout',
        );
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 60)),
    );
  });

  group('early termination', () {
    test('kills the process on the first failure event', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(
        _fixtureCommand(['fail'])
          ..reporter = 'json'
          ..timeout = const Duration(seconds: 20),
      );
      final stopwatch = Stopwatch()..start();
      final report = await (TestRunner()..allowLocalFull = true).run(
        config,
        mock,
      );
      stopwatch.stop();
      expect(report.result, TestResult.Detected);
      expect(report.killingTest, 'failing test');
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 15)));
    });

    test('a killed process is never classified as a timeout', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(
        _fixtureCommand(['fail'])
          ..reporter = 'json'
          ..timeout = const Duration(seconds: 2),
      );
      final report = await (TestRunner()..allowLocalFull = true).run(
        config,
        mock,
      );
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
      config.commands.add(
        _fixtureCommand(['fail-tree', pidFile])
          ..reporter = 'json'
          ..timeout = const Duration(seconds: 20),
      );
      final report = await (TestRunner()..allowLocalFull = true).run(
        config,
        mock,
      );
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
      config.commands.add(
        _fixtureCommand(['retry-pass'])
          ..reporter = 'json'
          ..retry = 1
          ..timeout = const Duration(seconds: 20),
      );
      final report = await (TestRunner()..allowLocalFull = true).run(
        config,
        mock,
      );
      expect(report.result, TestResult.Undetected);
      expect(report.killingTest, isNull);
    });

    test('an attempt failure without retries is killed', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(
        _fixtureCommand(['retry-pass'])
          ..reporter = 'json'
          ..timeout = const Duration(seconds: 20),
      );
      final report = await (TestRunner()..allowLocalFull = true).run(
        config,
        mock,
      );
      expect(report.result, TestResult.Detected);
      expect(report.killingTest, 'flaky test');
    });

    test('a passing json suite is undetected', () async {
      final mock = MockSystemInteractions();
      final config = Configuration(mock, false);
      config.commands.add(
        _fixtureCommand(['pass'])
          ..reporter = 'json'
          ..timeout = const Duration(seconds: 20),
      );
      final report = await (TestRunner()..allowLocalFull = true).run(
        config,
        mock,
      );
      expect(report.result, TestResult.Undetected);
      expect(report.killingTest, isNull);
    });

    test(
      'the baseline ignores early termination and keeps the full output',
      () async {
        final mutations = MutationTest(
          [],
          'out',
          false,
          false,
          ReportFormat.NONE,
          platform: MockPlatformFactory(),
        );
        final system =
            (mutations.platformFactory as MockPlatformFactory).system!;
        final config = Configuration(system, false);
        config.commands.add(
          _fixtureCommand(['slow-fail'])
            ..reporter = 'json'
            ..failFast = true
            ..timeout = const Duration(seconds: 30),
        );
        await expectLater(
          mutations.checkTests(config, TestRunner()..allowLocalFull = true),
          throwsA(isA<MutationError>()),
        );
        expect(
          system.argLine.any((line) => line.contains('FINAL DIAGNOSTIC')),
          true,
        );
      },
    );
  });

  group('runaway containment', () {
    test(
      'U35: max-memory-mb kills a runaway process tree',
      () async {
        final dir = Directory.systemTemp.createTempSync('zmt-memory-');
        addTearDown(() {
          final leftover = _readPidFile('${dir.path}/hog.pid');
          if (leftover != null && _isAlive(leftover)) {
            Process.killPid(leftover, ProcessSignal.sigkill);
          }
          dir.deleteSync(recursive: true);
        });
        final mock = MockSystemInteractions();
        final config = Configuration(mock, false);
        // Compile the fixture to a kernel snapshot before the capped run: the
        // compiler's own RSS is far above the 128 MB cap, so running the
        // source directly lets the watchdog kill the VM during startup,
        // before the fixture can record its pid.
        final dill = '${dir.path}/memory_hog.dill';
        final compile = await Process.run(Platform.resolvedExecutable, [
          'compile',
          'kernel',
          'test/fixtures/memory_hog_fixture.dart',
          '-o',
          dill,
        ]);
        expect(
          compile.exitCode,
          0,
          reason: 'the memory hog fixture must compile: ${compile.stderr}',
        );
        final cmd = Command('memory hog', Platform.resolvedExecutable, [
          dill,
          '${dir.path}/hog.pid',
        ]);
        cmd.maxMemoryMb = 128;
        cmd.timeout = const Duration(seconds: 20);
        config.commands.add(cmd);
        final report = await (TestRunner()..allowLocalFull = true).run(
          config,
          mock,
        );
        expect(report.result, TestResult.Timeout);
        expect(
          mock.argLine.any((line) => line.contains('Memory limit')),
          isTrue,
          reason: 'the memory cap, not the command timeout, must kill the run',
        );
        final pid = _readPidFile('${dir.path}/hog.pid');
        expect(pid, isNotNull, reason: 'the fixture must record its pid');
        final gone = await _waitFor(() => !_isAlive(pid!));
        expect(gone, isTrue, reason: 'the capped tree must be killed');
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 90)),
    );

    test(
      'U36: test-stall-timeout kills a test that never finishes',
      () async {
        final dir = Directory.systemTemp.createTempSync('zmt-stall-');
        addTearDown(() {
          final leftover = _readPidFile('${dir.path}/stall.pid');
          if (leftover != null && _isAlive(leftover)) {
            Process.killPid(leftover, ProcessSignal.sigkill);
          }
          dir.deleteSync(recursive: true);
        });
        final config = Configuration(MockSystemInteractions(), false);
        final cmd = Command('stalling test', 'dart', [
          'test/fixtures/stall_fixture.dart',
          '${dir.path}/stall.pid',
        ]);
        cmd.testStallTimeout = const Duration(seconds: 1);
        cmd.timeout = const Duration(seconds: 30);
        config.commands.add(cmd);
        final watch = Stopwatch()..start();
        final report = await (TestRunner()..allowLocalFull = true).run(
          config,
          MockSystemInteractions(),
        );
        watch.stop();
        expect(report.result, TestResult.Timeout);
        expect(
          watch.elapsed,
          lessThan(const Duration(seconds: 20)),
          reason:
              'the stall watchdog must fire long before the command timeout',
        );
        final pid = _readPidFile('${dir.path}/stall.pid');
        expect(pid, isNotNull, reason: 'the fixture must record its pid');
        final gone = await _waitFor(() => !_isAlive(pid!));
        expect(gone, isTrue, reason: 'the stalled tree must be killed');
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 90)),
    );
  });

  group('stream draining', () {
    test(
      'U37: an early stdout error is reported and never left unhandled',
      () async {
        final controller = StreamController<List<int>>();
        final chunks = <String>[];
        final errors = <Object>[];
        final drained = drainProcessStream(
          controller.stream,
          chunks.add,
          onError: (error, _) => errors.add(error),
        );
        controller.add(utf8.encode('partial output'));
        // The stream errors while the process exit future is still pending:
        // nobody is awaiting [drained] yet.
        controller.addError(const FormatException('pipe reset'));
        await controller.close();
        await expectLater(drained, completes);
        expect(chunks.join(), 'partial output');
        expect(errors, hasLength(1));
      },
    );

    test(
      'U38: an early stderr error is reported and never left unhandled',
      () async {
        final controller = StreamController<List<int>>();
        final chunks = <String>[];
        final errors = <Object>[];
        final drained = drainProcessStream(
          controller.stream,
          chunks.add,
          onError: (error, _) => errors.add(error),
        );
        controller.addError(const FormatException('broken pipe'));
        await controller.close();
        await expectLater(drained, completes);
        expect(chunks, isEmpty);
        expect(errors, hasLength(1));
      },
    );
  });

  group('kill during an in-flight _start', () {
    posixTest('kill() during Process.start terminates the spawned process immediately', () async {
      final dir = Directory.systemTemp.createTempSync('zmt-kill-start-');
      final script = '${dir.path}/spawn.sh';
      addTearDown(() {
        Process.runSync('pkill', ['-f', script]);
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      File(script).writeAsStringSync('#!/bin/sh\nsleep 300\n');
      final config = Configuration(MockSystemInteractions(), false);
      final cmd = Command('long sleep', 'sh', [script]);
      cmd.timeout = const Duration(seconds: 30);
      config.commands.add(cmd);
      final runner = TestRunner()..allowLocalFull = true;
      final stopwatch = Stopwatch()..start();
      final runFuture = runner.run(config, MockSystemInteractions());
      // _start is parked at `await Process.start` (with _starting set) when run
      // returns, so this kill() lands in the pre-start window.
      final killed = runner.kill();
      expect(
        killed,
        isTrue,
        reason: 'kill() during an in-flight _start must request the kill',
      );
      final report = await runFuture;
      stopwatch.stop();
      expect(report.result, TestResult.Timeout);
      expect(
        stopwatch.elapsed,
        lessThan(const Duration(seconds: 10)),
        reason:
            'the abort must return promptly, not wait out the 30s command '
            'timeout (the spawned process must be terminated)',
      );
      expect(
        Process.runSync('pgrep', ['-f', script]).exitCode,
        isNot(0),
        reason: 'the spawned process must be terminated by the abort',
      );
    }, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 20)));
  });

  group('drainGrace cancels the drain for escaped holders', () {
    posixTest(
      'an escaped stdout holder triggers cancellation after drainGrace',
      () async {
        final dir = Directory.systemTemp.createTempSync('zmt-drain-grace-');
        final script = '${dir.path}/holder.sh';
        final marker = '${dir.path}/marker';
        addTearDown(() {
          Process.runSync('pkill', ['-f', script]);
          if (dir.existsSync()) {
            dir.deleteSync(recursive: true);
          }
        });
        // The direct child exits immediately; a background grandchild inherits the
        // engine's stderr pipe and writes to it after 3s. If the engine still holds
        // the drain subscription past the 2s grace period the write succeeds; once
        // drainGrace cancels the subscription the read end closes and the write
        // fails, recording PIPE_CLOSED in the marker.
        File(script).writeAsStringSync(
          '#!/bin/sh\n'
          '( trap "" PIPE; sleep 3; echo late 1>&2 || echo PIPE_CLOSED >> '
          '$marker ) &\n'
          'exit 0\n',
        );
        final config = Configuration(MockSystemInteractions(), false);
        final cmd = Command('escaped holder', 'sh', [script]);
        cmd.expectedReturnValue = 0;
        config.commands.add(cmd);
        final stopwatch = Stopwatch()..start();
        final report = await (TestRunner()..allowLocalFull = true).run(
          config,
          MockSystemInteractions(),
          outputOnFailure: false,
        );
        stopwatch.stop();
        expect(report.result, TestResult.Undetected);
        expect(
          stopwatch.elapsed,
          lessThan(const Duration(seconds: 12)),
          reason: 'the run must not wait for the escaped holder (it escapes the tree)',
        );
        // The holder writes after the 2s drainGrace; wait for its verdict.
        await _waitFor(
          () => File(marker).existsSync(),
          timeout: const Duration(seconds: 10),
        );
        final content = File(marker).existsSync()
            ? File(marker).readAsStringSync()
            : '';
        expect(
          content.contains('PIPE_CLOSED'),
          isTrue,
          reason:
              'after drainGrace the drain subscription must be cancelled so '
              'the escaped holder\'s post-grace write hits a closed pipe '
              '(PIPE_CLOSED); without the fix the subscription leaks and the '
              'write succeeds silently',
        );
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 40)),
    );
  });

  group('per-run _treeKill reset on a reused runner', () {
    test('a timeout on a reused runner kills the second process, not the stale tree', () async {
      final dir = Directory.systemTemp.createTempSync('zmt-reuse-timeout-');
      final script1 = '${dir.path}/hold1.sh';
      final script2 = '${dir.path}/hold2.sh';
      addTearDown(() {
        Process.runSync('pkill', ['-f', script1]);
        Process.runSync('pkill', ['-f', script2]);
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      File(script1).writeAsStringSync('#!/bin/sh\nsleep 300\n');
      File(script2).writeAsStringSync('#!/bin/sh\nsleep 300\n');

      final runner = TestRunner()..allowLocalFull = true;

      // Run 1 times out on a clean runner: its timeout path sets _treeKill
      // for pid1 (the per-run reset used to clear it right here).
      final config1 = Configuration(MockSystemInteractions(), false);
      final cmd1 = Command('long sleep 1', 'sh', [script1]);
      cmd1.timeout = const Duration(seconds: 2);
      config1.commands.add(cmd1);
      final r1 = await runner.run(config1, MockSystemInteractions());
      expect(r1.result, TestResult.Timeout);

      // Run 2 on the SAME runner: with the stale _treeKill its timeout path
      // would never signal pid2, leaving it alive after reporting Timeout.
      final config2 = Configuration(MockSystemInteractions(), false);
      final cmd2 = Command('long sleep 2', 'sh', [script2]);
      cmd2.timeout = const Duration(seconds: 2);
      config2.commands.add(cmd2);
      final r2 = await runner.run(config2, MockSystemInteractions());
      expect(r2.result, TestResult.Timeout);
      expect(
        Process.runSync('pgrep', ['-f', script2]).exitCode,
        isNot(0),
        reason:
            'the second run\'s process must die with its own timeout; a stale '
            '_treeKill from the first run would leave it alive (leak)',
      );
    }, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 40)));

    test('kill() on a reused runner kills the second process', () async {
      final dir = Directory.systemTemp.createTempSync('zmt-reuse-kill-');
      final script1 = '${dir.path}/hold1.sh';
      final script2 = '${dir.path}/hold2.sh';
      final marker = '${dir.path}/up2';
      addTearDown(() {
        Process.runSync('pkill', ['-f', script1]);
        Process.runSync('pkill', ['-f', script2]);
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      File(script1).writeAsStringSync('#!/bin/sh\nsleep 300\n');
      File(script2).writeAsStringSync('#!/bin/sh\ntouch $marker\nsleep 300\n');

      final runner = TestRunner()..allowLocalFull = true;

      final config1 = Configuration(MockSystemInteractions(), false);
      final cmd1 = Command('long sleep 1', 'sh', [script1]);
      cmd1.timeout = const Duration(seconds: 2);
      config1.commands.add(cmd1);
      final r1 = await runner.run(config1, MockSystemInteractions());
      expect(r1.result, TestResult.Timeout);

      final config2 = Configuration(MockSystemInteractions(), false);
      final cmd2 = Command('long sleep 2', 'sh', [script2]);
      cmd2.timeout = const Duration(seconds: 2);
      config2.commands.add(cmd2);
      final run2 = runner.run(config2, MockSystemInteractions());

      // Wait until the second process is up and the runner has adopted it,
      // then abort it with the public kill() — the branch the stale _treeKill
      // used to swallow.
      expect(
        await _waitFor(() => File(marker).existsSync()),
        isTrue,
        reason: 'the second process must start before kill()',
      );
      expect(runner.kill(), isTrue, reason: 'kill() must request the abort');
      await run2;
      expect(
        Process.runSync('pgrep', ['-f', script2]).exitCode,
        isNot(0),
        reason:
            'kill() on a reused runner must terminate the second process; a '
            'stale _treeKill from the first run would leave it alive (leak)',
      );
    }, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 40)));
  });
}
