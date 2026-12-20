// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/core.dart';
import 'package:mutation_test/src/core/file_mutation_index.dart';
import 'package:mutation_test/src/reports/create_report.dart';
import 'package:mutation_test/src/reports/report_data.dart';
import 'package:mutation_test/src/configuration/configuration.dart';
import 'package:mutation_test/src/reports/report_formats.dart';
import 'package:mutation_test/src/configuration/builtin_rules.dart';
import 'package:mutation_test/src/configuration/coverage.dart';

/// This is the primary interface for the mutation testing.
///
/// To do a test run, create an instance of this class, then
/// call the method [runMutationTest()].
class MutationTest {
  /// The list of input files.
  List<String> inputs;

  /// The list of rule files to load.
  List<String>? ruleFiles;

  /// The path where the reports are generated if the report format is not none.
  String outputPath;

  /// The format in which reports are generated.
  ReportFormat format;

  /// The results of the test run
  late ReportData reporter;

  /// If the test runner should print many messages to the command line.
  bool verbose;

  /// Performs a dry run - no actual mutations are applied and no test commands are run.
  bool dry;

  /// If the builtin rules should be loaded.
  bool builtinRules;

  /// The progress bar printed to the command line.
  late AppProgressBar bar;

  /// If any messages should be printed to the command line.
  bool quiet;

  /// If strings should be excluded.
  bool excludeStrings;

  /// If the mutants should be compiled once and switched at runtime.
  ///
  /// Experimental optimization: instead of rewriting the source file for every
  /// mutant, all mutants of a batch are injected at once behind a runtime
  /// switch reading [activeMutantEnvironmentVariable]. Mutants that cannot be
  /// expressed that way fall back to the classic per mutant path.
  final bool schemata;

  /// Stops test commands on the first failing test.
  final bool failFastTests;

  /// Stops the run after this many surviving mutants.
  final int? maxSurvivors;

  /// Abstraction for the system.
  late SystemInteractions system;

  /// Factory creating other objects
  late PlatformFactory platformFactory;

  late ProjectLineCoverage coverageData;

  /// The slice of the mutant plan this run executes (null = all mutants).
  final Shard? shard;

  /// When true, reports are rendered with normalized volatile fields.
  final bool deterministic;

  /// Counts mutations seen across files so far - the basis for the shard
  /// slice selection.
  int _globalMutantIndex = 0;

  /// The files visited by the last [plan] call. [runMutationTest] consumes them
  /// instead of re-parsing configurations or re-reading sources.
  final List<_PlannedFile> _plannedFiles = [];

  /// Runs the mutation tests using the inputs from [inputs].
  /// Undetected modifications are written to a file in [outputPath] using the
  /// specified [format].
  ///
  /// The test runner will use builtin mutation rules if [builtinRules] is set to true.
  /// Additionally the [ruleFiles] will be loaded.
  ///
  /// The amount of output to the command line is controlled via [verbose].
  /// You can perform a [dry] run that wil not run any tests or perform any modifications,
  /// but will list all found mutations per file.
  /// Returns true if all modifications were detected by the test commands.
  ///
  /// You can provide the path to a file with the coverage information of your project in
  /// the lcov coverage format via the [coverage] argument. If not provided, all mutations
  /// will be run. However, if there is coverage information, only the mutations with test
  /// coverage are actually run.
  ///
  /// Writing output to the command line can be suppressed if [quiet] is set.
  ///
  /// [shard] selects the slice of the ordered mutant plan this run executes
  /// (null = run everything). When [deterministic] is set, the reports are
  /// rendered with normalized volatile fields (timestamps, hostname, elapsed
  /// times) for byte-identical output.
  MutationTest(
      this.inputs, this.outputPath, this.verbose, this.dry, this.format,
      {this.ruleFiles,
      this.builtinRules = true,
      this.quiet = false,
      PlatformFactory? platform,
      String? coverage,
      this.excludeStrings = false,
      this.schemata = false,
      this.shard,
      this.deterministic = false,
      this.failFastTests = false,
      this.maxSurvivors}) {
    platformFactory = platform ?? PlatformFactory();
    system = platformFactory.createSystemInteractions(
        verbose: verbose, quiet: quiet);
    reporter = ReportData(builtinRules, system);
    bar = AppProgressBar(0, 0.8, system);
    if (coverage != null) {
      coverageData = ProjectLineCoverage.fromLCOV(system.readFile(coverage));
    } else {
      coverageData = ProjectLineCoverage();
    }
  }

  /// Runs the mutation tests asynchronously.
  /// The test run uses the options given during construction.
  ///
  /// During testing, a new process will be spawned for each given command.
  Future<bool> runMutationTest() async {
    final mutationPlan = await plan();
    final planTotal = mutationPlan.totalCount;
    if (shard != null) {
      // The progress total reflects THIS shard's slice, not the plan.
      bar.mutationCount = shard!.sliceLength(planTotal);
    }
    var foundAll = true;
    final checkedConfigurations = <MutationData>{};
    for (final planned in _plannedFiles) {
      if (!_continue) {
        foundAll = false;
        break;
      }
      final data = planned.data;
      if (checkedConfigurations.add(data)) {
        await checkTests(data.configuration, data.test);
      }
      data.filename = planned.target;
      data.contents = planned.source;
      data.results.startFileTest(planned.target.path, planned.source);

      final count = planned.mutants.length;
      var shardCount = count;
      var shardOffset = 0;
      if (shard != null) {
        final (start, end) =
            shard!.sliceBoundsAt(count, _globalMutantIndex, planTotal);
        shardCount = end - start;
        shardOffset = start;
        _globalMutantIndex += count;
      }
      data.bar.startFile(planned.target.path, shardCount);
      if (shardCount == 0) {
        continue;
      }

      try {
        final failed = await _doMutationTests(data,
            schemata: schemata,
            skip: shardOffset,
            limit: shardCount,
            planned: planned.mutants);
        data.bar.endFile(failed);
        foundAll = data.results.success && foundAll;
      } finally {
        // restore original, no matter what happened
        if (!dry) {
          system.writeFile(planned.target.path, planned.source);
        }
      }
      if (dry) {
        continue;
      }
      if (!_continue) {
        break;
      }
    }
    createReport(reporter, outputPath, format, coverageData, shard,
        deterministic, planTotal);
    return foundAll && !_bailTriggered;
  }

  /// Counts all mutations done by all input files
  Future<int> count() async {
    var totalCount = 0;
    var fileCount = 0;
    for (final file in inputs) {
      final data = _createMutationDataFromMembers(file, false);
      for (final current in data.configuration.files) {
        totalCount += await _readFileAndCountMutations(current, data);
        fileCount += 1;
      }
    }
    if (inputs.isEmpty) {
      final data = _createMutationDataFromMembers('', true);
      for (final current in data.configuration.files) {
        totalCount += await _readFileAndCountMutations(current, data);
        fileCount += 1;
      }
    }
    system.writeLine('Found $totalCount mutations in $fileCount source files!');
    bar.mutationCount = totalCount;
    return totalCount;
  }

  /// Plans all mutations in a single pass: parses configurations, reads
  /// every target file once, and runs every rule + exclusion scan once.
  ///
  /// The returned [MutantPlan] is consumed by [runMutationTest] so the run
  /// phase performs zero duplicate reads or parses.
  Future<MutantPlan> plan() async {
    final mutants = <MutantDescriptor>[];
    _plannedFiles.clear();
    final files = inputs.isNotEmpty ? inputs : const [''];
    final useDefaultConfig = inputs.isEmpty;
    for (final file in files) {
      final data = _createMutationDataFromMembers(file, useDefaultConfig);
      for (final current in data.configuration.files) {
        final source = system.readFile(current.path);
        final index = FileMutationIndex(
            source, current.whitelist, data.configuration.exclusions);
        final planned = <_PlannedMutant>[];
        var ruleIndex = 0;
        for (final mutation in data.configuration.mutations) {
          try {
            for (final m in mutation.allMutations(
                source, current.whitelist, data.configuration.exclusions,
                index: index)) {
              planned.add(
                  _PlannedMutant(mutation, m.match!, m.line.replacementIndex));
              mutants.add(MutantDescriptor(
                  current.path,
                  ruleIndex,
                  m.line.start,
                  m.line.end,
                  m.line.replacementIndex,
                  m.line.line));
            }
          } catch (e) {
            var errorText =
                'There was an error while processing file "${current.path}" with pattern ';
            if (mutation.id != null) {
              errorText += '(id: "${mutation.id}") ';
            }
            throw MutationError(
                '$errorText"${mutation.pattern}"\n\n $e \n\n Rerun with -v to see a more detailed report.');
          }
          ruleIndex += 1;
        }
        _plannedFiles.add(_PlannedFile(data, current, source, planned));
      }
    }
    final totalCount = mutants.length;
    system.writeLine('Planned $totalCount mutations!');
    bar.mutationCount = totalCount;
    return MutantPlan(mutants, totalCount);
  }

  /// Gets the number of total mutations found.
  /// You must call count() or runMutationTest() first.
  int get total => bar.total.maximum;

  MutationData _createMutationDataFromMembers(
      String file, bool useDefaultConfig) {
    return _createMutationData(file, outputPath, dry, format,
        ruleFiles: ruleFiles,
        addBuiltin: builtinRules,
        useDefaultConfig: useDefaultConfig);
  }

  Future<int> _readFileAndCountMutations(
      TargetFile current, MutationData data) async {
    final source = system.readFile(current.path);
    data.filename = current;
    data.contents = source;
    return await _countMutations(data);
  }

  MutationData _createMutationData(
      String inputFile, String outputPath, bool dry, ReportFormat format,
      {List<String>? ruleFiles,
      bool addBuiltin = true,
      bool useDefaultConfig = false}) {
    final configuration = Configuration(system, dry);
    final tests = platformFactory.createTestRunner();
    reporter.addInputFile(inputFile);
    _testRunner = tests;
    if (ruleFiles != null && ruleFiles.isNotEmpty) {
      for (final rf in ruleFiles) {
        configuration.addRulesFromFile(rf);
        reporter.addInputFile(rf);
      }
    }
    if (addBuiltin) {
      system.verboseWriteLine('Adding the builtin default mutation rules!');
      reporter.addInputFile('Builtin Rules');
      configuration.parseXMLString(builtinMutationRules());
    }
    if (!useDefaultConfig) {
      if (inputFile.endsWith('.xml')) {
        system.verboseWriteLine(
            'Loading additional XML configuration : "$inputFile"');
        configuration.addRulesFromFile(inputFile);
      } else {
        configuration.files.add(TargetFile(inputFile, []));
      }
    } else {
      system.verboseWriteLine(
          'No input files found - assuming default dart configuration!');
      configuration.parseXMLString(dartDefaultConfiguration());
    }
    if (excludeStrings) {
      system.writeLine('[experimental] exclusion of strings is enabled');
      configuration.parseXMLString(dartExcludeStringsConfiguration());
    }
    configuration.inferCommandsIfEmpty();
    configuration.failFastTests = failFastTests;
    configuration.validate();
    reporter.quality = configuration.ratings;
    reporter.maxSurvivors = maxSurvivors;
    bar.threshold = configuration.ratings.failure;
    return MutationData(configuration, tests, TargetFile('', []), '', reporter,
        bar, coverageData);
  }

  /// Checks if the tests in [cfg] can be run by the test runner [executor] on the unmodified sources.
  Future<void> checkTests(Configuration cfg, TestRunner executor) async {
    system.verboseWriteLine(
        'Checking if the test commands work with unmodified sources ...');
    if (cfg.dry) {
      return;
    }
    final test = await executor.run(cfg, system,
        outputOnFailure: true, allowEarlyKill: false);
    if (test.result != TestResult.Undetected) {
      throw MutationError(
          'Running the test commands failed with unmodified code! Aborting.');
    }
  }

  /// Counts the mutations possible mutations in [data].
  Future<int> _countMutations(MutationData data) async {
    system
        .verboseWriteLine('Counting mutations in file "${data.filename.path}"');
    return _doMutationTests(data,
        functor: (MutationData data, MutatedCode mutated) async {
      return true;
    });
  }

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
  Future<int> _doMutationTests(MutationData data,
      {Future<bool> Function(MutationData data, MutatedCode mutated) functor =
          _runTest,
      bool schemata = false,
      int skip = 0,
      int? limit,
      List<_PlannedMutant>? planned}) async {
    if (schemata && !data.configuration.dry) {
      final mutants = _collectMutants(data, planned);
      final end = limit == null ? mutants.length : skip + limit;
      return _doSchemataTests(
          data,
          mutants.sublist(
              skip.clamp(0, mutants.length), end.clamp(0, mutants.length)));
    }
    if (planned != null) {
      return _doPlannedTests(data, planned, functor, skip: skip, limit: limit);
    }
    var failed = 0;
    var seen = 0;
    final end = limit == null ? null : skip + limit;
    final index = FileMutationIndex(
        data.contents, data.filename.whitelist, data.configuration.exclusions);
    for (final mutation in data.configuration.mutations) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final m in mutation.allMutations(data.contents,
            data.filename.whitelist, data.configuration.exclusions,
            index: index)) {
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
        var errorText =
            'There was an error while processing file "${data.filename.path}" with pattern ';
        if (mutation.id != null) {
          errorText += '(id: "${mutation.id}") ';
        }
        throw MutationError(
            '$errorText"${mutation.pattern}"\n\n $e \n\n Rerun with -v to see a more detailed report.');
      }
    }
    return failed;
  }

  /// Runs the `[skip, skip + limit)` slice of the precomputed [planned]
  /// mutants, replaying each from its stored match.
  Future<int> _doPlannedTests(MutationData data, List<_PlannedMutant> planned,
      Future<bool> Function(MutationData data, MutatedCode mutated) functor,
      {int skip = 0, int? limit}) async {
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
        data.results.system
            .verboseWriteLine('Pattern: ${plannedMutant.mutation.pattern}');
        lastRule = plannedMutant.mutation;
      }
      final m = plannedMutant.replay(data.contents);
      data.results.system.verboseWriteLine('${m.line}');
      final result = await functor(data, m);
      if (result) {
        failed += 1;
      }
      if (_checkBail(data)) {
        return failed;
      }
    }
    return failed;
  }

  /// Collects every mutant of the current file, in the same deterministic
  /// order the classic path visits them.
  List<MutatedCode> _collectMutants(MutationData data,
      [List<_PlannedMutant>? planned]) {
    if (planned != null) {
      return [for (final p in planned) p.replay(data.contents)];
    }
    final index = FileMutationIndex(
        data.contents, data.filename.whitelist, data.configuration.exclusions);
    final mutants = <MutatedCode>[];
    for (final mutation in data.configuration.mutations) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final m in mutation.allMutations(data.contents,
            data.filename.whitelist, data.configuration.exclusions,
            index: index)) {
          data.results.system.verboseWriteLine('${m.line}');
          mutants.add(m);
        }
      } catch (e) {
        var errorText =
            'There was an error while processing file "${data.filename.path}" with pattern ';
        if (mutation.id != null) {
          errorText += '(id: "${mutation.id}") ';
        }
        throw MutationError(
            '$errorText"${mutation.pattern}"\n\n $e \n\n Rerun with -v to see a more detailed report.');
      }
    }
    return mutants;
  }

  /// Runs [mutants] in schemata mode.
  ///
  /// The mutants that share a non overlapping span are injected into one
  /// instrumented file, compiled once and then evaluated by switching
  /// [activeMutantEnvironmentVariable]. Everything that cannot be expressed as
  /// a runtime switch is run through the classic path, so the verdicts are the
  /// same as in classic mode.
  Future<int> _doSchemataTests(
      MutationData data, List<MutatedCode> mutants) async {
    final path = data.filename.path;
    final source = data.contents;
    var failed = 0;
    if (!path.endsWith('.dart')) {
      system.writeLine(
          '[schemata] "$path" is not a Dart file - falling back to classic mode.');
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
    for (var i = 0; i < mutants.length; i++) {
      final m = mutants[i];
      if (!data.coverageData.isCoveredByTests(path, m.line.line)) {
        data.results
            .addTestReport(path, m.line, TestReport(TestResult.NotCovered));
        failed += 1;
        continue;
      }
      byId['m$i'] = m;
      schemaMutants.add(
          SchemaMutant.fromMutatedCode('m$i', m.start, m.end, m.text, source));
    }

    final plan = SchemaEngine.plan(source, schemaMutants);
    final classic = <MutatedCode>[];
    for (final fallback in plan.fallbacks) {
      system.verboseWriteLine(
          '[schemata] classic fallback for ${fallback.mutant.id}: ${fallback.reason}');
      classic.add(byId[fallback.mutant.id]!);
    }
    system.verboseWriteLine('[schemata] ${plan.guardedCount} mutants in '
        '${plan.batches.length} schema batches, ${classic.length} classic fallbacks');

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
        'Bail limit reached: ${data.results.maxSurvivors} surviving mutant(s). Stopping the mutation test run.');
    return true;
  }

  /// Instruments, compiles and runs one schema [batch].
  ///
  /// Returns the number of undetected mutants, or null if the instrumented
  /// source did not compile or did not pass the tests with no active mutant.
  /// In that case the caller isolates the batch.
  Future<int?> _runSchemaBatch(MutationData data, String source,
      List<SchemaGuard> batch, Map<String, MutatedCode> byId) async {
    final path = data.filename.path;
    final instrumented = SchemaEngine.render(source, batch);
    data.results.system.writeFile(path, instrumented);
    try {
      final compile = await data.test.run(
          data.configuration, data.results.system,
          include: (cmd) => cmd.group == 'compile',
          environment: {activeMutantEnvironmentVariable: ''});
      if (compile.result != TestResult.Undetected) {
        system.verboseWriteLine(
            '[schemata] compilation failed for a batch of ${batch.length} mutants - isolating');
        return null;
      }
      final baseline = await data.test.run(
          data.configuration, data.results.system,
          outputOnFailure: true,
          include: (cmd) => cmd.group != 'compile',
          environment: {activeMutantEnvironmentVariable: ''});
      if (baseline.result != TestResult.Undetected) {
        system.verboseWriteLine(
            '[schemata] baseline failed for a batch of ${batch.length} mutants - isolating');
        return null;
      }
      var failed = 0;
      for (final guard in batch) {
        if (!_continue || data.results.bailTriggered) {
          break;
        }
        final timer = Stopwatch()..start();
        final report = await data.test.run(
            data.configuration, data.results.system,
            include: (cmd) => cmd.group != 'compile',
            environment: {activeMutantEnvironmentVariable: guard.mutant.id});
        timer.stop();
        final mutated = byId[guard.mutant.id]!;
        mutated.line.elapsed = timer.elapsed;
        data.results.addTestReport(path, mutated.line, report);
        data.bar.increment();
        data.bar.render();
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
      List<MutatedCode> classic) async {
    if (batch.length == 1) {
      classic.add(byId[batch.first.mutant.id]!);
      return 0;
    }
    final middle = batch.length ~/ 2;
    var failed = 0;
    for (final half in [batch.sublist(0, middle), batch.sublist(middle)]) {
      if (!_continue) {
        classic.addAll(half.map((guard) => byId[guard.mutant.id]!));
        continue;
      }
      final result = await _runSchemaBatch(data, source, half, byId);
      if (result == null) {
        failed += await _isolateSchemaBatch(data, source, half, byId, classic);
      } else {
        failed += result;
      }
    }
    return failed;
  }

  /// No new tests are started if this is set to false
  bool _continue = true;

  bool _bailTriggered = false;

  /// Whether the run was stopped because the maximum number of surviving
  /// mutants was reached.
  bool get bailTriggered => _bailTriggered;

  /// Reference to the test process. We need to sent a sigkill to the child process, otherwise the program might hang
  TestRunner? _testRunner;

  /// Aborts the tests and restores the original state of the source code.
  void abortMutationTest() {
    _continue = false;
    system.writeLine('Abort requested! Waiting for unfinished tasks...');
    if (_testRunner != null) {
      _testRunner!.kill();
    }
  }
}

/// One planned mutant: the match and replacement variant discovered during
/// planning, enough to rebuild its [MutatedCode] without rescanning the file.
class _PlannedMutant {
  final Mutation mutation;
  final Match match;
  final int replacementIndex;

  const _PlannedMutant(this.mutation, this.match, this.replacementIndex);

  MutatedCode replay(String source) {
    final mutatedText =
        mutation.replacements[replacementIndex].replace(source, match);
    final line = createMutatedLine(
        match.start, match.end, source, mutatedText, mutation);
    line.replacementIndex = replacementIndex;
    return MutatedCode(mutatedText, line,
        start: match.start, end: match.end, match: match);
  }
}

/// A file visited by [MutationTest.plan]: its parsed configuration, the source
/// read once, and the ordered mutants discovered from it.
class _PlannedFile {
  final MutationData data;
  final TargetFile target;
  final String source;
  final List<_PlannedMutant> mutants;

  const _PlannedFile(this.data, this.target, this.source, this.mutants);
}

/// Writes the [mutated] code to disk and runs the tests.
/// Undetected Mutations are added to the TestRunner in [data].
/// Returns true if the mutation was not found by the tests.
Future<bool> _runTest(MutationData data, MutatedCode mutated) async {
  if (!data.coverageData
      .isCoveredByTests(data.filename.path, mutated.line.line)) {
    data.results.addTestReport(
        data.filename.path, mutated.line, TestReport(TestResult.NotCovered));
    return true;
  }
  if (data.configuration.dry) {
    data.results.addTestReport(
        data.filename.path, mutated.line, TestReport(TestResult.Undetected));
    return true;
  }
  final Stopwatch timer = Stopwatch()..start();
  data.results.system.writeFile(data.filename.path, mutated.text);
  final test = await data.test.run(data.configuration, data.results.system);
  timer.stop();
  mutated.line.elapsed = timer.elapsed;
  data.results.addTestReport(data.filename.path, mutated.line, test);
  if (test.killingTest != null) {
    data.results.system.verboseWriteLine('Killed by test: ${test.killingTest}');
  }
  if (test.result == TestResult.Undetected &&
      data.results.maxSurvivors != null) {
    data.results.survivorCount += 1;
    if (data.results.survivorCount >= data.results.maxSurvivors!) {
      data.results.bailTriggered = true;
    }
  }
  data.bar.increment();
  data.bar.render();
  return test.result == TestResult.Undetected;
}
