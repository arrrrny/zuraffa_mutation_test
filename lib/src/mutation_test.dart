// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/core.dart';
import 'package:mutation_test/src/reports/create_report.dart';
import 'package:mutation_test/src/reports/report_data.dart';
import 'package:mutation_test/src/configuration/configuration.dart';
import 'package:mutation_test/src/configuration/path_matcher.dart';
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

  /// How tests are selected for a mutation.
  TestSelection selectTests;

  /// What to do when no test statically depends on a mutated file.
  UntestedPolicy untestedPolicy;

  /// Test globs that are always run, regardless of the import graph.
  List<String> alwaysRunTests;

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

  /// The directory of the content-addressed mutant result cache, if enabled.
  final String? cacheDirectory;

  /// Whether the cache is only read, never written.
  final bool cacheReadOnly;

  /// The checkpoint journal to resume an interrupted sweep from, if enabled.
  final String? resumeFile;

  /// The coverage input file, kept to fingerprint the coverage data.
  String? coveragePath;

  MutationCache? _cache;
  ResumeJournal? _journal;
  Map<String, ResumeEntry> _resumedEntries = const {};

  /// The cache environment of this run, hashed once on first use.
  ///
  /// It depends on the configuration, the coverage input and the source
  /// tree, never on the file being mutated.
  CacheEnvironment? _cacheEnvironment;

  CacheEnvironment _environmentFor(Configuration configuration) {
    return _cacheEnvironment ??= createCacheEnvironment(
        system: system,
        configuration: configuration,
        coveragePath: coveragePath);
  }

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
      this.selectTests = TestSelection.none,
      this.untestedPolicy = UntestedPolicy.fullSuite,
      this.alwaysRunTests = const [],
      this.schemata = false,
      this.shard,
      this.deterministic = false,
      this.failFastTests = false,
      this.maxSurvivors,
      this.cacheDirectory,
      this.cacheReadOnly = false,
      this.resumeFile}) {
    platformFactory = platform ?? PlatformFactory();
    system = platformFactory.createSystemInteractions(
        verbose: verbose, quiet: quiet);
    reporter = ReportData(builtinRules, system);
    bar = AppProgressBar(0, 0.8, system);
    if (coverage != null) {
      coveragePath = coverage;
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
    _initializeIncrementalState();
    try {
      final planTotal = await count();
      if (shard != null) {
        // The progress total reflects THIS shard's slice, not the plan.
        bar.mutationCount = shard!.sliceLength(planTotal);
      }
      var foundAll = true;
      if (inputs.isNotEmpty) {
        for (final file in inputs) {
          if (!_continue) {
            foundAll = false;
            break;
          }
          final result = await _runMutationTest(file, dry, planTotal,
              ruleFiles: ruleFiles, addBuiltin: builtinRules);
          foundAll = result && foundAll;
        }
      } else {
        foundAll = await _runMutationTest('', dry, planTotal,
            ruleFiles: ruleFiles,
            addBuiltin: builtinRules,
            useDefaultConfig: true);
      }
      if (_cache != null || _journal != null) {
        reporter.cacheEnabled = _cache != null;
        reporter.resumeEnabled = _journal != null;
        reporter.cacheHits = _cache?.hits ?? 0;
        reporter.cacheMisses = _cache?.misses ?? 0;
        reporter.resumeSkips = _journal?.skipped ?? 0;
      }
      createReport(reporter, outputPath, format, coverageData, shard,
          deterministic, planTotal);
      return foundAll && !_bailTriggered;
    } finally {
      _journal?.close();
      _journal = null;
      _cache = null;
      _resumedEntries = const {};
    }
  }

  void _initializeIncrementalState() {
    _cache = cacheDirectory == null
        ? null
        : MutationCache(cacheDirectory!, readOnly: cacheReadOnly);
    final resume = resumeFile;
    if (resume == null) {
      _journal = null;
      _resumedEntries = const {};
    } else {
      _resumedEntries = ResumeJournal.readEntries(resume);
      _journal = ResumeJournal.open(resume);
    }
  }

  /// Runs the mutation tests using the xml configuration file [inputFile].
  ///
  /// The test runner will use builtin mutation rules if [addBuiltin] is set to true.
  /// Additionally the [ruleFiles] will be loaded.
  ///
  /// The amount of output to the command line is controlled via [verbose].
  /// You can perform a [dry] run that wil not run any tests or perform any modifications,
  /// but will list all found mutations per file.
  /// Returns true if all modifications were detected by the test commands.
  Future<bool> _runMutationTest(String inputFile, bool dry, int planTotal,
      {List<String>? ruleFiles,
      bool addBuiltin = true,
      bool useDefaultConfig = false}) async {
    final data = _createMutationData(inputFile, outputPath, dry, format,
        ruleFiles: ruleFiles,
        addBuiltin: addBuiltin,
        useDefaultConfig: useDefaultConfig);

    await checkTests(data.configuration, data.test);

    for (final current in data.configuration.files) {
      final source = system.readFile(current.path);
      data.filename = current;
      data.contents = source;
      if (data.session != null) {
        data.contentsHash = sha256Hex(source);
      }

      final count = await _countMutations(data);
      data.results.startFileTest(current.path, data.contents);
      var shardCount = count;
      var shardOffset = 0;
      if (shard != null) {
        final (start, end) =
            shard!.sliceBoundsAt(count, _globalMutantIndex, planTotal);
        shardCount = end - start;
        shardOffset = start;
        _globalMutantIndex += count;
      }
      data.bar.startFile(current.path, shardCount);
      if (shardCount == 0) {
        continue;
      }

      data.test.reportSelection(
          data.configuration, data.results.system, current.path,
          dry: dry);
      try {
        final failed = await _doMutationTests(data,
            schemata: schemata, skip: shardOffset, limit: shardCount);
        data.bar.endFile(failed);
      } finally {
        // restore original, no matter what happened
        if (!dry) {
          system.writeFile(current.path, source);
        }
      }
      if (dry) {
        continue;
      }
      if (!_continue) {
        break;
      }
    }
    return data.results.success;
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

  /// Gets the number of total mutations found.
  /// You must call count() or runMutationTest() first.
  int get total => bar.total.maximum;

  MutationData _createMutationDataFromMembers(
      String file, bool useDefaultConfig) {
    return _createMutationData(file, outputPath, dry, format,
        ruleFiles: ruleFiles,
        addBuiltin: builtinRules,
        useDefaultConfig: useDefaultConfig,
        withSession: false);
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
      bool useDefaultConfig = false,
      bool withSession = true}) {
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
    configuration.selectTests = selectTests;
    configuration.untestedPolicy = untestedPolicy;
    configuration.alwaysRunTests =
        alwaysRunTests.map((pattern) => PathMatcher(pattern, false)).toList();
    configuration.inferCommandsIfEmpty();
    configuration.failFastTests = failFastTests;
    configuration.validate();
    reporter.quality = configuration.ratings;
    reporter.maxSurvivors = maxSurvivors;
    bar.threshold = configuration.ratings.failure;
    MutantSession? session;
    if (withSession && (_cache != null || _journal != null)) {
      session = MutantSession(
          cache: _cache,
          journal: _journal,
          resumed: _resumedEntries,
          environment: _environmentFor(configuration));
    }
    return MutationData(configuration, tests, TargetFile('', []), '', reporter,
        bar, coverageData,
        session: session);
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
      int? limit}) async {
    if (schemata && !data.configuration.dry) {
      final mutants = _collectMutants(data);
      final end = limit == null ? mutants.length : skip + limit;
      return _doSchemataTests(
          data,
          mutants.sublist(
              skip.clamp(0, mutants.length), end.clamp(0, mutants.length)));
    }
    var failed = 0;
    var seen = 0;
    final end = limit == null ? null : skip + limit;
    for (final mutation in data.configuration.mutations) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final m in mutation.allMutations(data.contents,
            data.filename.whitelist, data.configuration.exclusions)) {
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

  /// Collects every mutant of the current file, in the same deterministic
  /// order the classic path visits them.
  List<MutatedCode> _collectMutants(MutationData data) {
    final mutants = <MutatedCode>[];
    for (final mutation in data.configuration.mutations) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final m in mutation.allMutations(data.contents,
            data.filename.whitelist, data.configuration.exclusions)) {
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

/// Writes the [mutated] code to disk and runs the tests.
/// Undetected Mutations are added to the TestRunner in [data].
/// Returns true if the mutation was not found by the tests.
Future<bool> _runTest(MutationData data, MutatedCode mutated) async {
  final session = data.configuration.dry ? null : data.session;
  if (session != null) {
    final replay = session.lookup(
        file: data.filename.path,
        sourceHash: data.contentsHash,
        mutant: mutated);
    if (replay != null) {
      return _replayVerdict(data, mutated, replay, session);
    }
  }
  if (!data.coverageData.isCoveredByTests(
      data.filename.path, mutated.line.line, mutated.line.lineEnd)) {
    session?.record(
        file: data.filename.path,
        sourceHash: data.contentsHash,
        mutant: mutated,
        verdict: MutantVerdict(TestResult.NotCovered));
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
  final test = await data.test.run(data.configuration, data.results.system,
      targetFile: data.filename.path);
  timer.stop();
  mutated.line.elapsed = timer.elapsed;
  session?.record(
      file: data.filename.path,
      sourceHash: data.contentsHash,
      mutant: mutated,
      verdict: MutantVerdict(test.result,
          killingTest: test.killingTest,
          elapsedMs: timer.elapsedMilliseconds,
          command: test.command?.original,
          group: test.command?.group ?? ''));
  return _recordVerdict(data, mutated, test);
}

/// Replays a stored verdict without running the tests.
bool _replayVerdict(MutationData data, MutatedCode mutated, MutantReplay replay,
    MutantSession session) {
  final verdict = replay.verdict;
  mutated.line.elapsed = Duration(milliseconds: verdict.elapsedMs);
  final report = verdict.toTestReport(data.configuration);
  if (!replay.fromResume) {
    // A cache hit is a completed mutant too: keep the checkpoint complete.
    session.record(
        file: data.filename.path,
        sourceHash: data.contentsHash,
        mutant: mutated,
        verdict: verdict);
  }
  if (verdict.result == TestResult.NotCovered) {
    data.results.addTestReport(data.filename.path, mutated.line, report);
    return true;
  }
  return _recordVerdict(data, mutated, report);
}

/// Adds [test] to the results and applies the survivor limit.
bool _recordVerdict(MutationData data, MutatedCode mutated, TestReport test) {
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
