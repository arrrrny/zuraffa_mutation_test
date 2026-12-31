// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/core/test_selection.dart';
import 'package:zuraffa_mutation_test/src/core/test_events.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';
import 'package:zuraffa_mutation_test/src/core/local_scope_policy.dart';

import 'dart:async';
import 'dart:io';
import 'dart:convert';
part 'test_runner_helpers.dart';

/// Runs the tests for mutations and stores the results.
class TestRunner {
  /// Explicitly permits direct local test-process execution.
  ///
  /// Engine callers normally receive authorization through
  /// `Configuration.scopeDecision`; direct runner callers must set this field.
  bool allowLocalFull = false;

  /// Optional mapper for the working directory of every command.
  ///
  /// Parallel workers set this so that each command runs inside their
  /// isolated workspace instead of the primary working tree.
  String? Function(String? directory)? mapWorkingDirectory;

  Configuration? _selectionConfiguration;
  TestSelectionEngine? _selection;

  TestSelectionEngine _selectionEngine(
    Configuration config,
    SystemInteractions system,
  ) {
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
    Configuration config,
    SystemInteractions system,
    String targetFile, {
    bool dry = false,
  }) {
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
  ///
  /// When [testTargets] is given, every test command runs exactly those
  /// test files, in the given order (adaptive per-test selection); the
  /// file-level selection is then not applied.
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
    for (final cmd in config.commands) {
      if (include != null && !include(cmd)) {
        continue;
      }
      var effective = cmd;
      if (testTargets != null && testTargets.isNotEmpty) {
        if (targetFile != null) {
          // Per-test coverage: run the recorded killers first and then the
          // rest of the eligible suite, so a mutant killed by a test the
          // index does not know about is still detected.
          final prioritized = _selectionEngine(
            config,
            system,
          ).commandForPrioritizedTests(cmd, testTargets, targetFile);
          if (prioritized == null) {
            return TestReport(TestResult.NotCovered, command: cmd);
          }
          effective = prioritized;
        } else {
          effective = _selectionEngine(
            config,
            system,
          ).commandForTests(cmd, testTargets);
        }
      } else if (targetFile != null) {
        final selected = _selectionEngine(
          config,
          system,
        ).commandFor(cmd, targetFile);
        if (selected == null) {
          return TestReport(TestResult.NotCovered, command: cmd);
        }
        effective = selected;
      } else if (cmd.hasTestsPlaceholder) {
        // Baseline run (no target file / test targets): expand the `{tests}`
        // placeholder to the command's roots so the literal never reaches the
        // test process (issue #90). `checkTests()` and any full run go
        // through here with targetFile/testTargets null.
        effective = _selectionEngine(config, system).commandForFullSuite(cmd);
      }
      final monitorJson =
          allowEarlyKill && effective.resolvesJsonMonitor(config.failFastTests);
      final arguments = effective.resolvedArguments(
        config.failFastTests,
        earlyKill: allowEarlyKill,
      );
      if (effective.stallLimitIsInert) {
        final reporter = effective.reporterInArguments ?? effective.reporter;
        system.writeLine(
          'Warning: test-stall-timeout needs the json test events, but the '
          '"$reporter" reporter is configured - the stall watchdog cannot fire.',
        );
      }
      final report = await _start(
        effective,
        system,
        arguments,
        config: config,
        monitorJson: monitorJson,
        retry: effective.resolvesRetry,
        outputOnFailure: outputOnFailure,
        environment: environment,
      );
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
    Command cmd,
    SystemInteractions system,
    List<String> arguments, {
    required Configuration config,
    bool monitorJson = false,
    int retry = 0,
    bool outputOnFailure = false,
    Map<String, String>? environment,
  }) async {
    var timeout = false;
    var memoryExceeded = false;
    var stalled = false;
    _killRequested = false;
    _starting = false;
    final stopwatch = Stopwatch();
    stopwatch.start();
    final workingDirectory = mapWorkingDirectory != null
        ? mapWorkingDirectory!(cmd.directory)
        : cmd.directory;
    if (!_allowsProcess(config)) {
      throw MutationError(GitMutationScopePolicy.localFullRefusal);
    }
    _starting = true;
    // POSIX: spawn the command in a new session/process group when a launcher
    // exists, so the child pid is the pgid and the timeout/abort kill can
    // signal the whole tree with one negative-pgid signal (issue #142). With
    // no launcher (Windows, or a host without setsid/perl) spawn directly and
    // keep the existing ps-based tree kill.
    final launcher = _processLauncher;
    final inNewSession = launcher != null && !Platform.isWindows;
    final process = await Process.start(
      launcher?.executable ?? cmd.command,
      launcher == null
          ? arguments
          : [...launcher.prefix, cmd.command, ...arguments],
      workingDirectory: workingDirectory,
      environment: environment,
      runInShell: Platform.isWindows && !inNewSession,
    );
    _pid = process.pid;
    _processGroupLeader = inNewSession;
    _system = system;
    _started = true;
    _treeKill = null;
    _starting = false;

    // One kill future per run: the abort, early termination, timeout,
    // memory and stall paths must never signal the same pid twice.
    Future<void> killTree() {
      return _treeKill ??= system.killProcessTree(
        process.pid,
        isProcessGroupLeader: inNewSession,
      );
    }

    if (_killRequested) {
      // kill() arrived while Process.start was still pending: the process now
      // exists, so terminate it immediately instead of letting it run to
      // completion. The launcher may not have called setsid() yet when the
      // start resolves (perl's startup window on macOS), so the pid may not
      // be the process-group leader yet and a group-only kill would miss it:
      // terminate the process directly, then the group for any descendants.
      try {
        process.kill();
      } on ProcessException {
        // already gone
      }
      await killTree();
      await process.exitCode.timeout(
        const Duration(seconds: 5),
        onTimeout: () => -1,
      );
      _started = false;
      return TestReport(TestResult.Timeout, command: cmd);
    }

    final stdoutCapture = _BoundedCapture();
    final stderrCapture = _BoundedCapture();
    final monitor = (monitorJson || cmd.testStallTimeout != null)
        ? TestEventMonitor(retry: retry)
        : null;
    var earlyKilled = false;
    String? killingTest;
    String? killingTestFile;
    int? killingTestDurationMs;

    Timer? memoryWatch;
    var rssCheckInFlight = false;
    var finished = false;
    if (cmd.maxMemoryMb != null) {
      memoryWatch = Timer.periodic(const Duration(milliseconds: 500), (_) {
        if (memoryExceeded || rssCheckInFlight || finished) {
          return;
        }
        rssCheckInFlight = true;
        // Async read: a hung ps must never freeze the isolate. The in-flight
        // guard serializes overlapping ticks so one hung ps cannot spawn a
        // fresh ps on every 500ms tick.
        unawaited(() async {
          try {
            final rssKb = await system.processTreeRssKbAsync(process.pid);
            if (finished ||
                memoryExceeded ||
                rssKb == null ||
                rssKb <= cmd.maxMemoryMb! * 1024) {
              return;
            }
            memoryExceeded = true;
            system.writeLine(
              'Memory limit of ${cmd.maxMemoryMb} MB exceeded (${rssKb ~/ 1024} MB). '
              'Killing process tree with pid: ${process.pid}.',
            );
            unawaited(killTree());
          } finally {
            rssCheckInFlight = false;
          }
        }());
      });
    }
    Timer? stallWatch;
    if (cmd.testStallTimeout != null && monitor != null) {
      final stallLimit = cmd.testStallTimeout!;
      stallWatch = Timer.periodic(const Duration(seconds: 1), (_) {
        if (stalled) {
          return;
        }
        final started = monitor.oldestRunningTestStart;
        if (started == null ||
            DateTime.now().difference(started) <= stallLimit) {
          return;
        }
        stalled = true;
        system.writeLine(
          'Test stall timeout of ${stallLimit.inSeconds} s exceeded. '
          'Killing process tree with pid: ${process.pid}.',
        );
        unawaited(killTree());
      });
    }

    final stdoutDrain = _startDrain(
      process.stdout,
      (chunk) {
        stdoutCapture.write(chunk);
        if (monitor != null) {
          final failedEvent = monitor.feedChunk(chunk);
          if (monitorJson && !earlyKilled && failedEvent) {
            earlyKilled = true;
            killingTest = monitor.killingTest;
            killingTestFile = monitor.killingTestFile;
            killingTestDurationMs = monitor.killingTestDurationMs;
            final testName = killingTest == null
                ? ''
                : ' of test "$killingTest"';
            system.verboseWriteLine(
              'Early termination: failure detected$testName - killing the process tree of ${process.pid}.',
            );
            unawaited(killTree());
          }
        }
      },
      onError: (error, _) {
        system.verboseWriteLine('stdout stream error: $error');
      },
    );
    final stderrDrain = _startDrain(
      process.stderr,
      stderrCapture.write,
      onError: (error, _) {
        system.verboseWriteLine('stderr stream error: $error');
      },
    );

    var exitFuture = process.exitCode;
    if (cmd.timeout != null) {
      exitFuture = exitFuture.timeout(
        cmd.timeout!,
        onTimeout: () async {
          system.writeLine(
            'Command time out after: ${stopwatch.elapsed}! Killing process tree with pid: ${process.pid}.',
          );
          await killTree();
          timeout = true;
          return -1;
        },
      );
    }

    late int exitCode;
    try {
      exitCode = await exitFuture;
      // The process is gone (or was killed): no watchdog may signal it now.
      memoryWatch?.cancel();
      stallWatch?.cancel();
      const drainGrace = Duration(seconds: 2);
      // Let the pipes flush for the grace period after the process exits, then
      // cancel the subscriptions so an escaped stdout/stderr holder cannot
      // leak the decoder listeners past the grace period.
      stdoutDrain.startGrace(drainGrace);
      stderrDrain.startGrace(drainGrace);
      await Future.wait([stdoutDrain.done, stderrDrain.done]);
      if (monitor != null) {
        final failedAtEnd = monitor.finish();
        if (monitorJson && !earlyKilled && failedAtEnd) {
          earlyKilled = true;
          killingTest = monitor.killingTest;
          killingTestFile = monitor.killingTestFile;
          killingTestDurationMs = monitor.killingTestDurationMs;
        }
      }
      if (_treeKill != null) {
        // Finish the SIGKILL escalation, then reap the child: its exit code
        // future still completes even when it was killed through a timeout.
        await _treeKill;
        await process.exitCode.timeout(
          const Duration(seconds: 5),
          onTimeout: () => -1,
        );
      }
    } finally {
      memoryWatch?.cancel();
      stallWatch?.cancel();
      finished = true;
      _started = false;
    }

    final matchesExpectation = exitCode == cmd.expectedReturnValue;
    if (outputOnFailure &&
        (earlyKilled ||
            !matchesExpectation ||
            timeout ||
            memoryExceeded ||
            stalled)) {
      system.writeLine('FAILED: $cmd');
      system.writeLine(
        'Timeout: $timeout (elapsed time: ${stopwatch.elapsed} - exit code may be wrong on timeout)',
      );
      system.writeLine(
        'Exit code: $exitCode (expected ${cmd.expectedReturnValue})',
      );
      system.writeLine('stdout: "$stdoutCapture"');
      system.writeLine('stderr: "$stderrCapture"');
    }
    if (earlyKilled) {
      return TestReport(
        TestResult.Detected,
        command: cmd,
        killingTest: killingTest,
        killingTestFile: killingTestFile,
        killingTestDurationMs: killingTestDurationMs,
      );
    }
    if (memoryExceeded || stalled) {
      // A cap killed the run: the tests did not detect the mutation.
      return TestReport(TestResult.Timeout, command: cmd);
    }
    if (timeout) {
      return TestReport(TestResult.Timeout, command: cmd);
    }
    if (!matchesExpectation) {
      return TestReport(TestResult.Detected, command: cmd);
    }
    return TestReport(TestResult.Undetected);
  }

  bool _allowsProcess(Configuration config) {
    if (config.dry) {
      return true;
    }
    final hosted = Platform.environment['GITHUB_ACTIONS'] == 'true';
    if (hosted) {
      return true;
    }
    final decision = config.scopeDecision;
    if (decision?.authorization == MutationScopeAuthorization.hosted) {
      return false;
    }
    return allowLocalFull || decision != null;
  }

  static _SessionLauncher? _launcherCache;
  static bool _launcherProbed = false;

  /// The POSIX session/process-group launcher, probed once per process and
  /// cached, or null when neither `setsid` nor a `perl POSIX::setsid` shim
  /// exists. Null makes the runner spawn directly and keep the ps-based tree
  /// kill (issue #142).
  static _SessionLauncher? get _processLauncher {
    if (_launcherProbed) return _launcherCache;
    _launcherProbed = true;
    if (Platform.isWindows) return _launcherCache = null;
    if (_onPath('setsid')) {
      // setsid execs the command in a new session in place, so the child pid
      // is the session/process-group id.
      return _launcherCache = _SessionLauncher('setsid', const ['--']);
    }
    if (_onPath('perl')) {
      // macOS fallback: perl's POSIX::setsid() then exec in place, the same
      // pid == pgid guarantee, with no compiled helper and no new dependency.
      return _launcherCache = _SessionLauncher('perl', const [
        '-MPOSIX',
        '-e',
        'POSIX::setsid() or die; exec @ARGV',
        '--',
      ]);
    }
    return _launcherCache = null;
  }

  static bool _onPath(String name) {
    final path = Platform.environment['PATH'] ?? '';
    for (final directory in path.split(':')) {
      if (directory.isEmpty) continue;
      final file = File('$directory/$name');
      try {
        if (file.existsSync() && (file.statSync().mode & 0x111) != 0) {
          return true;
        }
      } on FileSystemException {
        // not present or not executable here
      }
    }
    return false;
  }

  int _pid = 0;
  bool _processGroupLeader = false;
  bool _started = false;
  bool _starting = false;
  bool _killRequested = false;
  SystemInteractions? _system;
  Future<void>? _treeKill;

  /// Kills the current child process tree.
  ///
  /// The termination runs asynchronously; await [whenKilled] to wait for the
  /// SIGKILL escalation to finish.
  bool kill() {
    if (_starting) {
      _killRequested = true;
      return true;
    }
    if (!_started) {
      return false;
    }
    final system = _system;
    if (system == null) {
      return false;
    }
    _treeKill ??= system.killProcessTree(
      _pid,
      isProcessGroupLeader: _processGroupLeader,
    );
    return true;
  }

  /// Completes when the process tree termination started by [kill] has
  /// finished, including the SIGKILL escalation for processes that ignored
  /// SIGTERM.
  Future<void> whenKilled() async {
    await _treeKill;
  }

  /// Whether a child test process is currently running for this runner.
  ///
  /// Used by the run-level stall detector as a liveness signal: a live child
  /// means the run is working on a mutant and must not be reported stalled.
  bool get hasLiveChild => _started && _pid != 0;
}
