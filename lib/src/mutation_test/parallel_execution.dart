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
        : _materializeMutations(data, skip: skip, limit: limit);
    if (tasks.isEmpty) {
      return 0;
    }
    final workerCount = concurrency < tasks.length ? concurrency : tasks.length;
    await pool.ensure(workerCount);
    final outcomes = List<_MutantOutcome?>.filled(tasks.length, null);
    Object? error;
    StackTrace? stackTrace;
    var stop = false;
    var next = 0;

    Future<void> work(int index) async {
      final workspace = pool.workspaces[index];
      final runner = pool.runners[index];
      final target = workspace.mapPath(data.filename.path);
      while (!stop && _continue) {
        final taskIndex = next;
        if (taskIndex >= tasks.length) {
          return;
        }
        next += 1;
        try {
          final outcome = await _evaluate(
            data,
            tasks[taskIndex].mutated,
            targetPath: target,
            runner: runner,
          );
          tasks[taskIndex].releaseText();
          outcomes[taskIndex] = outcome;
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

    await Future.wait([for (var i = 0; i < workerCount; ++i) work(i)]);
    if (error != null) {
      Error.throwWithStackTrace(error!, stackTrace!);
    }
    var failed = 0;
    for (var i = 0; i < tasks.length; ++i) {
      final outcome = outcomes[i];
      if (outcome == null) {
        continue;
      }
      _applyOutcome(data, tasks[i].mutated, outcome);
      if (outcome.failed) {
        failed += 1;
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
