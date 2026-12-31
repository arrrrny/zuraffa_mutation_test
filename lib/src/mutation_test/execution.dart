// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../mutation_test.dart';

extension _MutationTestExecution on MutationTest {
  /// Performs the mutation tests in [data].
  /// The unmodified contents of the file are mutated
  /// using all mutation rules in [data] and then the tests are run.
  /// Returns the number of undetected mutations.
  ///
  /// If [schemata] is set, the mutants of a file are compiled together and
  /// switched at runtime instead of rewriting the file for every mutant.
  ///
  /// [skip] and [limit] select the slice of this file's mutations to run
  /// (shard support); the default runs all.
  Future<int> _doMutationTests(
    MutationData data, {
    Future<bool> Function(MutationData data, MutatedCode mutated) functor =
        _runTest,
    bool allowParallel = true,
    _WorkerPool? pool,
    bool schemata = false,
    int skip = 0,
    int? limit,
    List<_PlannedMutant>? planned,
    LineIndex? lineIndex,
  }) async {
    if (allowParallel && pool != null) {
      return _runParallel(
        data,
        pool,
        skip: skip,
        limit: limit,
        planned: planned,
        lineIndex: lineIndex,
      );
    }
    if (schemata && !data.configuration.dry) {
      final mutants = await _collectMutants(data, planned, lineIndex);
      final end = limit == null ? mutants.length : skip + limit;
      return _doSchemataTests(
        data,
        mutants.sublist(
          skip.clamp(0, mutants.length),
          end.clamp(0, mutants.length),
        ),
      );
    }
    if (planned != null) {
      return _doPlannedTests(
        data,
        planned,
        functor,
        skip: skip,
        limit: limit,
        lineIndex: lineIndex,
      );
    }
    var failed = 0;
    var seen = 0;
    final end = limit == null ? null : skip + limit;
    final exclusions = textExclusionsFor(
      data.configuration.exclusions,
      data.contents,
      data.filename.path,
      data.configuration.engine,
    );
    final index = FileMutationIndex(
      data.contents,
      data.filename.whitelist,
      exclusions,
    );
    for (final mutation in await _activeMutations(data)) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final m in mutation.allMutations(
          data.contents,
          data.filename.whitelist,
          exclusions,
          index: index,
        )) {
          if (end != null && seen >= end) {
            return failed;
          }
          final inSlice = end == null || seen >= skip;
          seen += 1;
          if (!inSlice) {
            continue;
          }
          data.results.system.verboseWriteLine('${m.line}');
          if (!_continue) {
            return failed;
          }
          final result = await functor(data, m);
          if (result) {
            failed += 1;
          }
          if (_checkBail(data)) {
            return failed;
          }
        }
      } catch (e) {
        throw _mutationProcessingError(data.filename.path, mutation, e);
      }
    }
    return failed;
  }

  /// Runs the `[skip, skip + limit)` slice of the precomputed [planned]
  /// mutants, replaying each from its stored match.
  Future<int> _doPlannedTests(
    MutationData data,
    List<_PlannedMutant> planned,
    Future<bool> Function(MutationData data, MutatedCode mutated) functor, {
    int skip = 0,
    int? limit,
    LineIndex? lineIndex,
  }) async {
    var failed = 0;
    final start = skip.clamp(0, planned.length);
    final end = limit == null
        ? planned.length
        : (skip + limit).clamp(0, planned.length);
    Mutation? lastRule;
    for (var i = start; i < end; i++) {
      if (!_continue) {
        return failed;
      }
      final plannedMutant = planned[i];
      if (plannedMutant.mutation != lastRule) {
        data.results.system.verboseWriteLine(
          'Pattern: ${plannedMutant.mutation.pattern}',
        );
        lastRule = plannedMutant.mutation;
      }
      final m = plannedMutant.replay(data.contents, lineIndex);
      data.results.system.verboseWriteLine('${m.line}');
      var result = false;
      try {
        result = await functor(data, m);
      } catch (e) {
        throw _mutationProcessingError(
          data.filename.path,
          plannedMutant.mutation,
          e,
        );
      }
      if (result) {
        failed += 1;
      }
      if (_checkBail(data)) {
        return failed;
      }
    }
    return failed;
  }
}

/// Creates the error reported when a mutation rule cannot be applied.
MutationError _mutationProcessingError(
  String path,
  Mutation mutation,
  Object error,
) {
  var errorText =
      'There was an error while processing file "$path" with pattern ';
  if (mutation.id != null) {
    errorText += '(id: "${mutation.id}") ';
  }
  return MutationError(
    '$errorText"${mutation.pattern}"\n\n $error \n\n Rerun with -v to see a more detailed report.',
  );
}

/// Writes the [mutated] code to disk and runs the tests.
/// Undetected Mutations are added to the TestRunner in [data].
/// Returns true if the mutation was not found by the tests.
Future<bool> _runTest(MutationData data, MutatedCode mutated) async {
  final session = data.configuration.dry ? null : data.session;
  if (session != null) {
    final replay = session.lookup(
      file: data.filename.path,
      sourceHash: data.contentsHash,
      mutant: mutated,
    );
    if (replay != null) {
      return _replayVerdict(data, mutated, replay, session);
    }
  }
  final outcome = await _evaluate(
    data,
    mutated,
    targetPath: data.filename.path,
    runner: data.test,
  );
  _applyOutcome(data, mutated, outcome);
  if (outcome.ranTest) {
    data.bar.increment();
    data.bar.render();
  }
  session?.record(
    file: data.filename.path,
    sourceHash: data.contentsHash,
    mutant: mutated,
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
  return outcome.failed;
}

/// Runs the tests for [mutated] in [targetPath] with [runner].
Future<_MutantOutcome> _evaluate(
  MutationData data,
  MutatedCode mutated, {
  required String targetPath,
  required TestRunner runner,
}) async {
  if (!data.coverageData.isCoveredByTests(
    data.filename.path,
    mutated.line.line,
    mutated.line.lineEnd,
  )) {
    return _MutantOutcome(TestReport(TestResult.NotCovered), null, true);
  }
  if (data.configuration.dry) {
    return _MutantOutcome(TestReport(TestResult.Undetected), null, true);
  }
  final timer = Stopwatch()..start();
  data.results.system.writeFile(targetPath, mutated.text);
  final perTest = data.perTestCoverage;
  final targets = perTest?.orderedTargets(
    data.filename.path,
    mutated.line.line,
  );
  final test = await runner.run(
    data.configuration,
    data.results.system,
    targetFile: data.filename.path,
    testTargets: (targets == null || targets.isEmpty) ? null : targets,
  );
  timer.stop();
  final killingTestFile = test.killingTestFile;
  if (perTest != null && killingTestFile != null) {
    perTest.recordKill(
      data.filename.path,
      mutated.line.line,
      _rootRelativeTestPath(test.command, killingTestFile, data.projectRoot),
      test.killingTestDurationMs?.toDouble(),
    );
  }
  return _MutantOutcome(
    test,
    timer.elapsed,
    test.result == TestResult.Undetected,
  );
}

/// Makes a test path reported by the test runner - relative to the working
/// directory of [command], or absolute - relative to [projectRoot], the frame
/// the per-test coverage index stores its targets in.
String _rootRelativeTestPath(
  Command? command,
  String reportedPath,
  String projectRoot,
) {
  if (p.isAbsolute(reportedPath)) {
    return canonicalPath(p.relative(reportedPath, from: projectRoot));
  }
  final directory = command?.directory;
  if (directory == null || directory.isEmpty || directory == '.') {
    return canonicalPath(reportedPath);
  }
  return canonicalPath(p.join(directory, reportedPath));
}

/// Replays a stored verdict without running the tests.
bool _replayVerdict(
  MutationData data,
  MutatedCode mutated,
  MutantReplay replay,
  MutantSession session,
) {
  final verdict = replay.verdict;
  final report = verdict.toTestReport(data.configuration);
  if (data.perTestCoverage != null && report.killingTestFile != null) {
    data.perTestCoverage!.recordKill(
      data.filename.path,
      mutated.line.line,
      _rootRelativeTestPath(
        report.command,
        report.killingTestFile!,
        data.projectRoot,
      ),
      report.killingTestDurationMs?.toDouble(),
    );
  }
  if (!replay.fromResume) {
    // A cache hit is a completed mutant too: keep the checkpoint complete.
    session.record(
      file: data.filename.path,
      sourceHash: data.contentsHash,
      mutant: mutated,
      verdict: verdict,
    );
  }
  final outcome = _MutantOutcome(
    report,
    Duration(milliseconds: verdict.elapsedMs),
    verdict.result == TestResult.NotCovered ||
        verdict.result == TestResult.Undetected,
  );
  _applyOutcome(data, mutated, outcome);
  if (verdict.result != TestResult.NotCovered) {
    data.bar.increment();
    data.bar.render();
  }
  return outcome.failed;
}

/// Records the [outcome] of [mutated] in the report of [data].
void _applyOutcome(
  MutationData data,
  MutatedCode mutated,
  _MutantOutcome outcome,
) {
  final report = outcome.report;
  if (outcome.elapsed != null) {
    mutated.line.elapsed = outcome.elapsed!;
  }
  data.results.addTestReport(data.filename.path, mutated.line, report);
  if (report.killingTest != null) {
    data.results.system.verboseWriteLine(
      'Killed by test: ${report.killingTest}',
    );
  }
  if (report.result == TestResult.Undetected &&
      data.results.maxSurvivors != null) {
    data.results.survivorCount += 1;
    if (data.results.survivorCount >= data.results.maxSurvivors!) {
      data.results.bailTriggered = true;
    }
  }
}

/// A mutant that waits for its test run.
class _MutantTask {
  _MutantTask(this.mutated);

  MutatedCode mutated;

  /// Drops the full text of the mutated file once it was written to a
  /// worker's sandbox: the ordered aggregation only needs [MutatedCode.line],
  /// so peak memory stays bounded by the in-flight mutants instead of
  /// growing with every mutant of the file.
  void releaseText() {
    mutated = MutatedCode('', mutated.line);
  }
}

/// The result of running the tests for one mutant.
class _MutantOutcome {
  _MutantOutcome(this.report, this.elapsed, this.failed);

  final TestReport report;
  final Duration? elapsed;
  final bool failed;

  /// Whether the tests were actually executed (no dry run, covered line).
  bool get ranTest => elapsed != null;
}
