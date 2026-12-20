// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license
import 'package:mutation_test/src/core/commands.dart';
import 'package:mutation_test/src/configuration/configuration.dart';
import 'package:mutation_test/src/core/system_interactions.dart';
import 'package:mutation_test/src/core/test_selection.dart';
import 'package:mutation_test/src/core/test_events.dart';
import 'dart:async';
import 'dart:io';
import 'dart:convert';

/// Runs the tests for mutations and stores the results.
class TestRunner {
  /// Optional mapper for the working directory of every command.
  ///
  /// Parallel workers set this so that each command runs inside their
  /// isolated workspace instead of the primary working tree.
  String? Function(String? directory)? mapWorkingDirectory;

  Configuration? _selectionConfiguration;
  TestSelectionEngine? _selection;

  TestSelectionEngine _selectionEngine(
      Configuration config, SystemInteractions system) {
    if (_selection == null || !identical(_selectionConfiguration, config)) {
      _selectionConfiguration = config;
      _selection = TestSelectionEngine(system, config);
    }
    return _selection!;
  }

  /// Prints the number of test files the import graph selected for
  /// [targetFile], so test selection can be audited. Verbose runs print it
  /// for every file, dry runs always print it.
  void reportSelection(
      Configuration config, SystemInteractions system, String targetFile,
      {bool dry = false}) {
    for (final command in config.commands) {
      final engine = _selectionEngine(config, system);
      if (engine.effectiveSelection(command) != TestSelection.imports) {
        continue;
      }
      final count = engine.impactedTests(command, targetFile).length;
      final line = 'select-tests: $targetFile -> $count impacted test file(s)';
      if (dry) {
        system.writeLine(line);
      } else {
        system.verboseWriteLine(line);
      }
      return;
    }
  }

  /// Runs all test commands from [config] in document order.
  ///
  /// When [targetFile] is given and test selection is active, each command
  /// runs only the tests that can observe a mutation in that file.
  /// The method will report aggregate of the result in and some other data.
  /// If [outputOnFailure] is true, the complete command output will be printed in case of failure.
  /// [environment] is passed to every started process. It is merged with the
  /// environment of this process. Only the commands matching [include] are run.
  ///
  /// If [allowEarlyKill] is true (the default), commands configured for early
  /// termination are killed as soon as a test failure is streamed on stdout
  /// and are started with the additional flags they need for it. The baseline
  /// check of the unmodified sources disables it, so a failing baseline always
  /// produces the complete output.
  Future<TestReport> run(Configuration config, SystemInteractions system,
      {bool outputOnFailure = false,
      Map<String, String>? environment,
      bool Function(Command)? include,
      bool allowEarlyKill = true,
      String? targetFile}) async {
    for (final cmd in config.commands) {
      if (include != null && !include(cmd)) {
        continue;
      }
      var effective = cmd;
      if (targetFile != null) {
        final selected =
            _selectionEngine(config, system).commandFor(cmd, targetFile);
        if (selected == null) {
          return TestReport(TestResult.NotCovered, command: cmd);
        }
        effective = selected;
      }
      final monitorJson =
          allowEarlyKill && effective.resolvesJsonMonitor(config.failFastTests);
      final arguments = allowEarlyKill
          ? effective.resolvedArguments(config.failFastTests)
          : effective.arguments;
      final report = await _start(effective, system, arguments,
          monitorJson: monitorJson,
          retry: effective.resolvesRetry,
          outputOnFailure: outputOnFailure,
          environment: environment);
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
  /// failures are acted on. [environment] is passed to the started process.
  Future<TestReport> _start(
      Command cmd, SystemInteractions system, List<String> arguments,
      {bool monitorJson = false,
      int retry = 0,
      bool outputOnFailure = false,
      Map<String, String>? environment}) async {
    var timeout = false;
    final stopwatch = Stopwatch();
    stopwatch.start();
    final workingDirectory = mapWorkingDirectory != null
        ? mapWorkingDirectory!(cmd.directory)
        : cmd.directory;
    final process = await Process.start(cmd.command, arguments,
        workingDirectory: workingDirectory,
        environment: environment,
        runInShell: Platform.isWindows);
    _pid = process.pid;
    _started = true;
    var stdout = '';
    var stderr = '';
    final monitor = monitorJson ? TestEventMonitor(retry: retry) : null;
    var earlyKilled = false;
    String? killingTest;

    final awaitableStdout = process.stdout
        .transform(Utf8Decoder(allowMalformed: true))
        .forEach((chunk) {
      stdout += chunk;
      if (monitor != null && !earlyKilled && monitor.feedChunk(chunk)) {
        earlyKilled = true;
        killingTest = monitor.killingTest;
        final testName = killingTest == null ? '' : ' of test "$killingTest"';
        system.verboseWriteLine(
            'Early termination: failure detected$testName - killing the process tree of ${process.pid}.');
        unawaited(_killProcessTree(process.pid));
      }
    });
    final awaitableStderr = process.stderr
        .transform(Utf8Decoder(allowMalformed: true))
        .forEach((chunk) {
      stderr += chunk;
    });

    var exitFuture = process.exitCode;
    if (cmd.timeout != null) {
      exitFuture = exitFuture.timeout(cmd.timeout!, onTimeout: () {
        system.writeLine(
            'Command time out after: ${stopwatch.elapsed}! Killing process with pid: ${process.pid}.');
        process.kill(ProcessSignal.sigterm);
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
      system.writeLine('stdout: "$stdout"');
      system.writeLine('stderr: "$stderr"');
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

  /// Kills [pid] and all of its descendants.
  ///
  /// The child processes of a test run keep running when only the parent is
  /// killed, so the tree is collected first on unix systems.
  Future<void> _killProcessTree(int pid) async {
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', ['/F', '/T', '/PID', '$pid']);
      } catch (_) {
        // the process may already be gone
      }
      return;
    }
    final descendants = <int>[];
    try {
      final ps = await Process.run('ps', ['-eo', 'pid=,ppid=']);
      final children = <int, List<int>>{};
      for (final line in '${ps.stdout}'.split('\n')) {
        final parts = line.trim().split(RegExp(r'\s+'));
        if (parts.length < 2) {
          continue;
        }
        final child = int.tryParse(parts[0]);
        final parent = int.tryParse(parts[1]);
        if (child == null || parent == null) {
          continue;
        }
        children.putIfAbsent(parent, () => []).add(child);
      }
      final queue = <int>[...?children[pid]];
      while (queue.isNotEmpty) {
        final current = queue.removeAt(0);
        descendants.add(current);
        queue.addAll(children[current] ?? const []);
      }
    } catch (_) {
      // fall back to killing the direct child only
    }
    for (final child in descendants.reversed) {
      Process.killPid(child, ProcessSignal.sigkill);
    }
    Process.killPid(pid, ProcessSignal.sigkill);
  }

  int _pid = 0;
  bool _started = false;

  /// Kills the current child process
  bool kill() {
    if (!_started) {
      return false;
    }
    return Process.killPid(_pid, ProcessSignal.sigterm);
  }
}
