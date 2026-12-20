// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license
import 'package:mutation_test/src/core/commands.dart';
import 'package:mutation_test/src/configuration/configuration.dart';
import 'package:mutation_test/src/core/system_interactions.dart';
import 'package:mutation_test/src/core/test_events.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';

/// Runs the tests for mutations and stores the results.
class TestRunner {
  /// Runs all test commands from [config] in document order.
  ///
  /// The method will report aggregate of the result in and some other data.
  /// If [outputOnFailure] is true, the complete command output will be printed in case of failure.
  ///
  /// If [allowEarlyKill] is true (the default), commands configured for early
  /// termination are killed as soon as a test failure is streamed on stdout
  /// and are started with the additional flags they need for it. The baseline
  /// check of the unmodified sources disables it, so a failing baseline always
  /// produces the complete output.
  Future<TestReport> run(Configuration config, SystemInteractions system,
      {bool outputOnFailure = false, bool allowEarlyKill = true}) async {
    for (final cmd in config.commands) {
      final monitorJson =
          allowEarlyKill && cmd.resolvesJsonMonitor(config.failFastTests);
      final arguments = allowEarlyKill
          ? cmd.resolvedArguments(config.failFastTests)
          : cmd.arguments;
      final report = await _start(cmd, system, arguments,
          monitorJson: monitorJson,
          retry: cmd.resolvesRetry,
          outputOnFailure: outputOnFailure);
      if (report.result != TestResult.Undetected) {
        return report;
      }
    }
    return TestReport(TestResult.Undetected);
  }

  /// Starts the process and checks its results.
  ///
  /// The process is started with [arguments] instead of the arguments stored
  /// in [cmd], so the caller can add flags without modifying the
  /// configuration. When [monitorJson] is true, stdout is parsed for dart test
  /// protocol events and the whole process tree is killed on the first test
  /// failure or load error. [retry] is the number of retries the test runner
  /// performs for a failed test; while retries are possible only final
  /// failures are acted on.
  Future<TestReport> _start(
      Command cmd, SystemInteractions system, List<String> arguments,
      {bool monitorJson = false,
      int retry = 0,
      bool outputOnFailure = false}) async {
    var timeout = false;
    final stopwatch = Stopwatch();
    stopwatch.start();
    final process = await Process.start(cmd.command, arguments,
        workingDirectory: cmd.directory, runInShell: Platform.isWindows);
    _pid = process.pid;
    _system = system;
    _started = true;
    final stdoutCapture = _BoundedCapture();
    final stderrCapture = _BoundedCapture();
    final monitor = monitorJson ? TestEventMonitor(retry: retry) : null;
    var earlyKilled = false;
    String? killingTest;

    final awaitableStdout = process.stdout
        .transform(Utf8Decoder(allowMalformed: true))
        .forEach((chunk) {
      stdoutCapture.write(chunk);
      if (monitor != null && !earlyKilled && monitor.feedChunk(chunk)) {
        earlyKilled = true;
        killingTest = monitor.killingTest;
        final testName = killingTest == null ? '' : ' of test "$killingTest"';
        system.verboseWriteLine(
            'Early termination: failure detected$testName - killing the process tree of ${process.pid}.');
        unawaited(system.killProcessTree(process.pid));
      }
    });
    final awaitableStderr = process.stderr
        .transform(Utf8Decoder(allowMalformed: true))
        .forEach(stderrCapture.write);

    var exitFuture = process.exitCode;
    if (cmd.timeout != null) {
      exitFuture = exitFuture.timeout(cmd.timeout!, onTimeout: () async {
        system.writeLine(
            'Command time out after: ${stopwatch.elapsed}! Killing process tree with pid: ${process.pid}.');
        await system.killProcessTree(process.pid);
        timeout = true;
        return -1;
      });
    }

    final exitCode = await exitFuture;
    const drainGrace = Duration(seconds: 2);
    await awaitableStdout.timeout(drainGrace, onTimeout: () {});
    await awaitableStderr.timeout(drainGrace, onTimeout: () {});
    if (monitor != null && !earlyKilled && monitor.finish()) {
      earlyKilled = true;
      killingTest = monitor.killingTest;
    }
    _started = false;

    final matchesExpectation = exitCode == cmd.expectedReturnValue;
    if (outputOnFailure && (earlyKilled || !matchesExpectation || timeout)) {
      system.writeLine('FAILED: $cmd');
      system.writeLine(
          'Timeout: $timeout (elapsed time: ${stopwatch.elapsed} - exit code may be wrong on timeout)');
      system.writeLine(
          'Exit code: $exitCode (expected ${cmd.expectedReturnValue})');
      system.writeLine('stdout: "$stdoutCapture"');
      system.writeLine('stderr: "$stderrCapture"');
    }
    if (earlyKilled) {
      return TestReport(TestResult.Detected,
          command: cmd, killingTest: killingTest);
    }
    if (timeout) {
      return TestReport(TestResult.Timeout, command: cmd);
    }
    if (!matchesExpectation) {
      return TestReport(TestResult.Detected, command: cmd);
    }
    return TestReport(TestResult.Undetected);
  }

  int _pid = 0;
  bool _started = false;
  SystemInteractions? _system;
  Future<void>? _treeKill;

  /// Kills the current child process tree.
  ///
  /// The termination runs asynchronously; await [whenKilled] to wait for the
  /// SIGKILL escalation to finish.
  bool kill() {
    if (!_started) {
      return false;
    }
    final system = _system;
    if (system == null) {
      return false;
    }
    _treeKill = system.killProcessTree(_pid);
    return true;
  }

  /// Completes when the process tree termination started by [kill] has
  /// finished, including the SIGKILL escalation for processes that ignored
  /// SIGTERM.
  Future<void> whenKilled() async {
    await _treeKill;
  }
}

/// Captures stream output while retaining at most the last 64 KiB of text,
/// so a chatty test command cannot grow memory without bound.
class _BoundedCapture {
  static const maxChars = 64 * 1024;
  final _buffer = StringBuffer();

  void write(String chunk) {
    _buffer.write(chunk);
    if (_buffer.length > 2 * maxChars) {
      _trim();
    }
  }

  void _trim() {
    final text = _buffer.toString();
    _buffer
      ..clear()
      ..write(text.substring(text.length - maxChars));
  }

  @override
  String toString() {
    if (_buffer.length > maxChars) {
      _trim();
    }
    return _buffer.toString();
  }
}
