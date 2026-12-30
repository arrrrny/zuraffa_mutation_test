// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:io';

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

// WORKAROUND(windows-ci-regression): https://github.com/arrrrny/zuraffa_mutation_test/issues/229 — .workarounds/windows-ci-regression/workaround.md
final _posixOnly = Platform.isWindows ? 'POSIX-only process test' : null;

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
  group('drainGrace cancels the drain for escaped holders', () {
    test(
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
    test(
      'a timeout on a reused runner kills the second process, not the stale tree',
      () async {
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
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 40)),
    );

    test(
      'kill() on a reused runner kills the second process',
      () async {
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
        File(script2)
            .writeAsStringSync('#!/bin/sh\ntouch $marker\nsleep 300\n');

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
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 40)),
    );
  });
}
