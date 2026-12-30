// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../mutation_test.dart';

extension _MutationTestSchemata on MutationTest {
  /// Runs [mutants] in schemata mode.
  ///
  /// The mutants that share a non overlapping span are injected into one
  /// instrumented file, compiled once and then evaluated by switching
  /// [activeMutantEnvironmentVariable]. Everything that cannot be expressed as
  /// a runtime switch is run through the classic path, so the verdicts are the
  /// same as in classic mode.
  Future<int> _doSchemataTests(
    MutationData data,
    List<MutatedCode> mutants,
  ) async {
    final path = data.filename.path;
    final source = data.contents;
    var failed = 0;
    if (!path.endsWith('.dart')) {
      system.writeLine(
        '[schemata] "$path" is not a Dart file - falling back to classic mode.',
      );
      for (final m in mutants) {
        if (!_continue) {
          return failed;
        }
        if (await _runTest(data, m)) {
          failed += 1;
        }
        if (_checkBail(data)) {
          return failed;
        }
      }
      return failed;
    }

    final byId = <String, MutatedCode>{};
    final schemaMutants = <SchemaMutant>[];
    final session = data.configuration.dry ? null : data.session;
    for (var i = 0; i < mutants.length; i++) {
      final m = mutants[i];
      if (!data.coverageData.isCoveredByTests(
        path,
        m.line.line,
        m.line.lineEnd,
      )) {
        data.results.addTestReport(
          path,
          m.line,
          TestReport(TestResult.NotCovered),
        );
        failed += 1;
        continue;
      }
      if (session != null) {
        final replay = session.lookup(
          file: path,
          sourceHash: data.contentsHash,
          mutant: m,
        );
        if (replay != null) {
          if (_replayVerdict(data, m, replay, session)) {
            failed += 1;
          }
          if (_checkBail(data)) {
            return failed;
          }
          continue;
        }
      }
      byId['m$i'] = m;
      schemaMutants.add(
        SchemaMutant.fromMutatedCode('m$i', m.start, m.end, m.text, source),
      );
    }

    final plan = SchemaEngine.plan(source, schemaMutants);
    final classic = <MutatedCode>[];
    for (final fallback in plan.fallbacks) {
      system.verboseWriteLine(
        '[schemata] classic fallback for ${fallback.mutant.id}: ${fallback.reason}',
      );
      classic.add(byId[fallback.mutant.id]!);
    }
    system.verboseWriteLine(
      '[schemata] ${plan.guardedCount} mutants in '
      '${plan.batches.length} schema batches, ${classic.length} classic fallbacks',
    );

    for (final batch in plan.batches) {
      if (!_continue) {
        break;
      }
      final result = await _runSchemaBatch(data, source, batch, byId);
      if (result == null) {
        failed += await _isolateSchemaBatch(data, source, batch, byId, classic);
      } else {
        failed += result;
      }
      if (_checkBail(data)) {
        return failed;
      }
    }
    for (final m in classic) {
      if (!_continue) {
        break;
      }
      if (await _runTest(data, m)) {
        failed += 1;
      }
      if (_checkBail(data)) {
        return failed;
      }
    }
    return failed;
  }

  /// Mirrors the classic bail handling for the schemata path.
  ///
  /// Returns true - and stops starting new tests - once the survivor limit
  /// has been reached.
  bool _checkBail(MutationData data) {
    if (!data.results.bailTriggered) {
      return false;
    }
    _bailTriggered = true;
    _continue = false;
    data.results.system.writeLine(
      'Bail limit reached: ${data.results.maxSurvivors} surviving mutant(s). Stopping the mutation test run.',
    );
    return true;
  }

  /// Instruments, compiles and runs one schema [batch].
  ///
  /// Returns the number of undetected mutants, or null if the instrumented
  /// source did not compile or did not pass the tests with no active mutant.
  /// In that case the caller isolates the batch.
  Future<int?> _runSchemaBatch(
    MutationData data,
    String source,
    List<SchemaGuard> batch,
    Map<String, MutatedCode> byId,
  ) async {
    final path = data.filename.path;
    final instrumented = SchemaEngine.render(source, batch);
    data.results.system.writeFile(path, instrumented);
    try {
      final compile = await data.test.run(
        data.configuration,
        data.results.system,
        include: (cmd) => cmd.group == 'compile',
        environment: {activeMutantEnvironmentVariable: ''},
        allowEarlyKill: false,
      );
      if (compile.result != TestResult.Undetected) {
        system.verboseWriteLine(
          '[schemata] compilation failed for a batch of ${batch.length} mutants - isolating',
        );
        return null;
      }
      final baseline = await data.test.run(
        data.configuration,
        data.results.system,
        outputOnFailure: true,
        include: (cmd) => cmd.group != 'compile',
        environment: {activeMutantEnvironmentVariable: ''},
        allowEarlyKill: false,
      );
      if (baseline.result != TestResult.Undetected) {
        system.verboseWriteLine(
          '[schemata] baseline failed for a batch of ${batch.length} mutants - isolating',
        );
        return null;
      }
      final session = data.configuration.dry ? null : data.session;
      final perTest = data.perTestCoverage;
      var failed = 0;
      for (final guard in batch) {
        if (!_continue || data.results.bailTriggered) {
          break;
        }
        final timer = Stopwatch()..start();
        final mutated = byId[guard.mutant.id]!;
        final targets = perTest?.orderedTargets(path, mutated.line.line);
        final report = await data.test.run(
          data.configuration,
          data.results.system,
          targetFile: path,
          testTargets: (targets == null || targets.isEmpty) ? null : targets,
          include: (cmd) => cmd.group != 'compile',
          environment: {activeMutantEnvironmentVariable: guard.mutant.id},
        );
        timer.stop();
        mutated.line.elapsed = timer.elapsed;
        data.results.addTestReport(path, mutated.line, report);
        data.bar.increment();
        data.bar.render();
        if (report.killingTest != null) {
          data.results.system.verboseWriteLine(
            'Killed by test: ${report.killingTest}',
          );
        }
        if (perTest != null) {
          final killingTestFile = report.killingTestFile;
          if (killingTestFile != null) {
            perTest.recordKill(
              path,
              mutated.line.line,
              _rootRelativeTestPath(
                report.command,
                killingTestFile,
                data.projectRoot,
              ),
              report.killingTestDurationMs?.toDouble(),
            );
          }
        }
        session?.record(
          file: path,
          sourceHash: data.contentsHash,
          mutant: mutated,
          verdict: MutantVerdict(
            report.result,
            killingTest: report.killingTest,
            killingTestFile: report.killingTestFile,
            killingTestDurationMs: report.killingTestDurationMs,
            elapsedMs: timer.elapsed.inMilliseconds,
            command: report.command?.original,
            group: report.command?.group ?? '',
          ),
        );
        if (report.result == TestResult.Undetected) {
          failed += 1;
          if (data.results.maxSurvivors != null) {
            data.results.survivorCount += 1;
            if (data.results.survivorCount >= data.results.maxSurvivors!) {
              data.results.bailTriggered = true;
            }
          }
        }
      }
      return failed;
    } finally {
      data.results.system.writeFile(path, source);
    }
  }

  /// Binary searches the failing [batch] for the mutants that cannot live in
  /// the same instrumented file. Mutants that keep failing alone are appended
  /// to [classic].
  Future<int> _isolateSchemaBatch(
    MutationData data,
    String source,
    List<SchemaGuard> batch,
    Map<String, MutatedCode> byId,
    List<MutatedCode> classic,
  ) async {
    if (batch.length == 1) {
      classic.add(byId[batch.first.mutant.id]!);
      return 0;
    }
    final middle = batch.length ~/ 2;
    var failed = 0;
    for (final half in [batch.sublist(0, middle), batch.sublist(middle)]) {
      if (!_continue || _checkBail(data)) {
        classic.addAll(half.map((guard) => byId[guard.mutant.id]!));
        continue;
      }
      final result = await _runSchemaBatch(data, source, half, byId);
      if (result == null) {
        failed += await _isolateSchemaBatch(data, source, half, byId, classic);
      } else {
        failed += result;
      }
      if (_checkBail(data)) {
        break;
      }
    }
    return failed;
  }
}
