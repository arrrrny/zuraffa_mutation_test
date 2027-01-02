// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../mutation_test.dart';

extension _MutationTestParallel on MutationTest {
  /// Whether mutations for [data] run inside worker sandboxes.
  bool _runsInSandbox(MutationData data) =>
      !data.configuration.dry && (concurrency > 1 || sandbox);

  _WorkerPool _createWorkerPool(MutationData data) {
    final ownsBase = sandboxBasePath == null;
    final base =
        sandboxBasePath ??
        Directory.systemTemp.createTempSync('mutation_test_').path;
    return _WorkerPool(
      projectRoot: projectRoot,
      sandboxBase: base,
      ownsBase: ownsBase,
      targetFiles: [for (final file in data.configuration.files) file.path],
      useCopyOnWrite: useCopyOnWrite,
      platformFactory: platformFactory,
      activeRunners: _activeTestRunners,
    );
  }

  /// Runs the mutants of [data] on the workers of [pool].
  ///
  /// When [planned] is given (the filtered plan — string-literal exclusions
  /// applied), the tasks are replayed from it so the pool path executes
  /// exactly the mutants the sequential path runs; otherwise the mutants are
  /// materialized from the raw exclusions.
  Future<int> _runParallel(
    MutationData data,
    _WorkerPool pool, {
    int skip = 0,
    int? limit,
    List<_PlannedMutant>? planned,
    LineIndex? lineIndex,
  }) async {
    final tasks = planned != null
        ? _plannedTasks(data, planned, lineIndex, skip: skip, limit: limit)
        : await _materializeMutations(data, skip: skip, limit: limit);
    if (tasks.isEmpty) {
      return 0;
    }

    // Cache/resume pre-pass: replay recorded mutants without dispatching them,
    // and keep the ordered indices of the misses that still have to run.
    final useSession = !data.configuration.dry && data.session != null;
    final replays = List<MutantReplay?>.filled(tasks.length, null);
    final pending = <int>[];
    if (useSession) {
      for (var i = 0; i < tasks.length; i++) {
        final replay = data.session!.lookup(
          file: data.filename.path,
          sourceHash: data.contentsHash,
          mutant: tasks[i].mutated,
        );
        replays[i] = replay;
        if (replay == null) {
          pending.add(i);
        }
      }
    } else {
      for (var i = 0; i < tasks.length; i++) {
        pending.add(i);
      }
    }

    final workerCount = concurrency < pending.length
        ? concurrency
        : pending.length;
    final outcomes = List<_MutantOutcome?>.filled(tasks.length, null);
    Object? error;
    StackTrace? stackTrace;
    var stop = false;
    var next = 0;
    var observedSurvivors = 0;

    final stallTracker = StallTracker(
      window: stallWindow,
      hasLiveChild: () => pool.runners.any((r) => r.hasLiveChild),
    );
    String describeTask(int taskIndex) {
      final line = tasks[taskIndex].mutated.line;
      return 'line ${line.line} (${line.mutation.pattern}) '
          'in ${data.filename.path} [${taskIndex + 1}/${tasks.length}]';
    }

    Future<void> work(int index) async {
      final workspace = pool.workspaces[index];
      final runner = pool.runners[index];
      final target = workspace.mapPath(data.filename.path);
      while (!stop && _continue) {
        if (next >= pending.length) {
          return;
        }
        final taskIndex = pending[next];
        next += 1;
        stallTracker.setCurrentMutant(
          describeTask(taskIndex),
          phase: 'parallel evaluation',
        );
        stallTracker.signalActivity();
        try {
          final outcome = await _evaluate(
            data,
            tasks[taskIndex].mutated,
            targetPath: target,
            runner: runner,
          );
          outcomes[taskIndex] = outcome;
          stallTracker.signalActivity();
          if (outcome.failed && data.results.maxSurvivors != null) {
            observedSurvivors += 1;
            if (observedSurvivors >= data.results.maxSurvivors!) {
              stop = true;
            }
          }
          if (!useSession) {
            // Nothing will read the text; free it now (unchanged behavior).
            tasks[taskIndex].releaseText();
          }
          if (outcome.ranTest) {
            // This block has no await, so exactly one worker updates the
            // progress bar at a time and no lines can interleave.
            data.bar.increment();
            data.bar.render();
          }
        } catch (e, st) {
          error ??= e;
          stackTrace ??= st;
          stop = true;
          for (final active in pool.runners) {
            active.kill();
          }
          return;
        }
      }
    }

    if (workerCount > 0) {
      await pool.ensure(workerCount);
      final stallCompleter = Completer<StallReport?>();
      final stallTimer = Timer.periodic(const Duration(milliseconds: 250), (
        timer,
      ) {
        if (stallCompleter.isCompleted) return;
        final report = stallTracker.check();
        if (report != null) stallCompleter.complete(report);
      });
      try {
        // Race the workers against the stall detector: a run that goes silent
        // (no progress, no live child, no output) for the configured window is
        // aborted here, with the workers killed and the last mutant/phase
        // reported, instead of surviving until an external watchdog.
        final result = await Future.any<Object?>([
          Future.wait([for (var i = 0; i < workerCount; ++i) work(i)])
              .then((_) => 'done'),
          stallCompleter.future.then((r) => r),
        ]);
        if (result is StallReport) {
          // Stop the worker loops before killing: the workers are abandoned
          // when this throw wins the race, and without these flags they would
          // re-loop and dispatch the next pending mutant on the reusable
          // runners until the caller disposes the pool.
          stop = true;
          _continue = false;
          for (final active in pool.runners) {
            active.kill();
          }
          throw MutationStallError(result);
        }
      } finally {
        stallTimer.cancel();
      }
    }
    void recordOutcome(int index, _MutantOutcome outcome) {
      data.session?.record(
        file: data.filename.path,
        sourceHash: data.contentsHash,
        mutant: tasks[index].mutated,
        verdict: MutantVerdict(
          outcome.report.result,
          killingTest: outcome.report.killingTest,
          killingTestFile: outcome.report.killingTestFile,
          killingTestDurationMs: outcome.report.killingTestDurationMs,
          elapsedMs: outcome.elapsed?.inMilliseconds ?? 0,
          command: outcome.report.command?.original,
          group: outcome.report.command?.group ?? '',
        ),
      );
    }

    if (error != null) {
      if (useSession) {
        for (var i = 0; i < tasks.length; i++) {
          final outcome = outcomes[i];
          if (outcome == null) continue;
          recordOutcome(i, outcome);
          tasks[i].releaseText();
        }
      }
      Error.throwWithStackTrace(error!, stackTrace!);
    }

    // Aggregate in canonical order, replaying cached verdicts and recording
    // every evaluated mutant. releaseText() runs only after record() hashed
    // the intact text (or immediately, when there is no session to record).
    var failed = 0;
    for (var i = 0; i < tasks.length; i++) {
      final replay = replays[i];
      if (replay != null) {
        if (_replayVerdict(data, tasks[i].mutated, replay, data.session!)) {
          failed += 1;
        }
        tasks[i].releaseText();
        if (_checkBail(data)) {
          return failed;
        }
        continue;
      }
      final outcome = outcomes[i];
      if (outcome == null) {
        // Never ran (stopped early): nothing to record or report.
        continue;
      }
      _applyOutcome(data, tasks[i].mutated, outcome);
      recordOutcome(i, outcome);
      tasks[i].releaseText();
      if (outcome.failed) {
        failed += 1;
      }
      if (_checkBail(data)) {
        return failed;
      }
    }
    return failed;
  }
}

/// The isolated workspaces and test runners of a parallel run.
class _WorkerPool {
  _WorkerPool({
    required this.projectRoot,
    required this.sandboxBase,
    required this.ownsBase,
    required this.targetFiles,
    required this.useCopyOnWrite,
    required this.platformFactory,
    required this.activeRunners,
  });

  final String projectRoot;
  final String sandboxBase;
  final bool ownsBase;
  final List<String> targetFiles;
  final bool useCopyOnWrite;
  final PlatformFactory platformFactory;
  final Set<TestRunner> activeRunners;
  final List<WorkerWorkspace> workspaces = [];
  final List<TestRunner> runners = [];

  /// Creates workers until [count] workers exist.
  Future<void> ensure(int count) async {
    while (workspaces.length < count) {
      final workspace = await WorkerWorkspace.create(
        projectRoot: projectRoot,
        sandboxBase: sandboxBase,
        index: workspaces.length,
        targetFiles: targetFiles,
        useCopyOnWrite: useCopyOnWrite,
      );
      workspaces.add(workspace);
      final runner = platformFactory.createTestRunner();
      runner.mapWorkingDirectory = workspace.mapDirectory;
      runners.add(runner);
      activeRunners.add(runner);
    }
  }

  /// Removes the workers and their sandboxes.
  void dispose() {
    for (final runner in runners) {
      activeRunners.remove(runner);
    }
    for (final workspace in workspaces) {
      workspace.dispose();
    }
    if (ownsBase) {
      try {
        Directory(sandboxBase).deleteSync(recursive: true);
      } on FileSystemException {
        // best effort cleanup
      }
    }
  }
}
