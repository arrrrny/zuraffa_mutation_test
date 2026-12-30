// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

// WORKAROUND(windows-ci-regression): https://github.com/arrrrny/zuraffa_mutation_test/issues/229 — .workarounds/windows-ci-regression/workaround.md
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

void main() {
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
    test(
      'kill() during Process.start terminates the spawned process immediately',
      () async {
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
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 20)),
    );
  });
}
