// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/core/local_scope_policy.dart';
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/file_mutation_index.dart';
import 'package:zuraffa_mutation_test/src/core/test_selection.dart';
import 'package:zuraffa_mutation_test/src/reports/create_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:zuraffa_mutation_test/src/configuration/builtin_rules.dart';
import 'package:zuraffa_mutation_test/src/configuration/coverage.dart';
import 'package:zuraffa_mutation_test/src/configuration/per_test_coverage.dart';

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

  /// Explicitly permits a full local run for this invocation only.
  ///
  /// Local runs without this option or [changedSince] are refused before any
  /// source is mutated or test process starts. GitHub Actions needs neither.
  final bool allowLocalFull;

  /// Selects files changed since this Git ref, including working-tree edits
  /// and untracked files. Cannot be combined with [allowLocalFull].
  final String? changedSince;

  MutationScopeDecision? _scopeDecision;

  /// The coverage input file, kept to fingerprint the coverage data.
  String? coveragePath;

  /// The per-test coverage index for adaptive test selection (null = every
  /// mutant runs the file-level suite). Kills are recorded into it during
  /// the run.
  PerTestCoverageIndex? perTestCoverage;

  /// Where the updated per-test coverage index is written when the run
  /// ends, if enabled.
  final String? writePerTestCoverage;

  MutationCache? _cache;
  ResumeJournal? _journal;
  Map<String, ResumeEntry> _resumedEntries = const {};

  /// The cache scope state of each configuration of this run.
  ///
  /// A run may process several input XML documents with different test
  /// commands, so neither the global environment nor the import graph engine
  /// nor the per-file memo may be shared between configurations.
  final Map<Configuration, _CacheScopeState> _cacheScopeStates = {};

  _CacheScopeState _cacheScopeStateFor(Configuration configuration) {
    return _cacheScopeStates.putIfAbsent(
      configuration,
      () => _CacheScopeState(
        global: createCacheEnvironment(
          system: system,
          configuration: configuration,
          coveragePath: coveragePath,
        ),
      ),
    );
  }

  CacheEnvironment _environmentFor(Configuration configuration) {
    return _cacheScopeStateFor(configuration).global;
  }

  /// The cache environment of [file]: the global one, or - when every test
  /// command runs with import-graph selection and the graph proves the
  /// file's closure - one scoped to that file, so edits to unrelated files
  /// keep the cached verdicts. Any doubt falls back to the global digest.
  CacheEnvironment _environmentForFile(
    Configuration configuration,
    String file,
  ) {
    final state = _cacheScopeStateFor(configuration);
    final global = state.global;
    var scopeable = state.scopeable;
    if (scopeable == null) {
      scopeable = state.scopeable = canScopeCache(configuration);
      if (!scopeable) {
        system.verboseWriteLine(
          'cache: full-tree environment digest (per-file scoping needs --select-tests=imports on every test command)',
        );
      }
    }
    if (!scopeable) {
      return global;
    }
    state.engine ??= TestSelectionEngine(system, configuration);
    return state.scoped.putIfAbsent(file, () {
      final dependencies = <String>{};
      final tests = <String>{};
      for (final command in configuration.commands) {
        final scope = state.engine!.cacheScopeFor(command, file);
        if (scope == null) {
          system.verboseWriteLine(
            'cache: $file uses the full-tree environment digest (the import graph cannot prove its closure)',
          );
          return global;
        }
        dependencies.addAll(scope.dependencies);
        tests.addAll(scope.tests);
      }
      // The import graph lists Dart files only; fixtures, goldens and
      // templates below the same roots still change test outcomes.
      dependencies.addAll(
        state.assets ??= nonDartFiles(system, [
          ...defaultDependencyRoots,
          ...defaultTestRoots,
        ]),
      );
      return global.scopedTo(
        dependencies: scopedFilesDigest(system, dependencies),
        tests: scopedFilesDigest(system, tests),
      );
    });
  }

  /// Abstraction for the system.
  late SystemInteractions system;

  /// Factory creating other objects
  late PlatformFactory platformFactory;

  late ProjectLineCoverage coverageData;

  /// The number of mutants that are executed in parallel.
  int concurrency;

  /// If true, mutations run in an isolated workspace even with one worker.
  bool sandbox;

  /// The root directory of the project. Worker sandboxes are derived from it.
  String projectRoot;

  /// Base directory for the worker sandboxes. A temporary directory is
  /// created (and removed) per run when this is null.
  String? sandboxBasePath;

  /// Whether a worker workspace may be created with a copy-on-write clone.
  bool useCopyOnWrite;

  /// The slice of the mutant plan this run executes (null = all mutants).
  final Shard? shard;

  /// The mutation engine used for Dart source files.
  final MutationEngine engine;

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
    this.inputs,
    this.outputPath,
    this.verbose,
    this.dry,
    this.format, {
    this.ruleFiles,
    this.builtinRules = true,
    this.quiet = false,
    PlatformFactory? platform,
    String? coverage,
    String? perTestCoverage,
    this.writePerTestCoverage,
    this.excludeStrings = false,
    this.concurrency = 1,
    this.sandbox = false,
    String? projectRoot,
    this.sandboxBasePath,
    this.useCopyOnWrite = true,
    this.selectTests = TestSelection.none,
    this.untestedPolicy = UntestedPolicy.fullSuite,
    this.alwaysRunTests = const [],
    this.schemata = false,
    this.shard,
    this.deterministic = false,
    this.engine = MutationEngine.regex,
    this.failFastTests = false,
    this.maxSurvivors,
    this.cacheDirectory,
    this.cacheReadOnly = false,
    this.resumeFile,
    this.allowLocalFull = false,
    this.changedSince,
  }) : projectRoot = projectRoot ?? Directory.current.path {
    if (concurrency < 1) {
      throw ArgumentError.value(concurrency, 'concurrency', 'must be >= 1');
    }
    platformFactory = platform ?? PlatformFactory();
    system = platformFactory.createSystemInteractions(
      verbose: verbose,
      quiet: quiet,
    );
    reporter = ReportData(builtinRules, system);
    bar = AppProgressBar(0, 0.8, system);
    if (coverage != null) {
      coveragePath = coverage;
      coverageData = ProjectLineCoverage.fromLCOV(system.readFile(coverage));
    } else {
      coverageData = ProjectLineCoverage();
    }
    if (perTestCoverage != null) {
      this.perTestCoverage = PerTestCoverageIndex.fromJson(
        Map<String, dynamic>.from(
          jsonDecode(system.readFile(perTestCoverage)) as Map,
        ),
      );
    } else if (writePerTestCoverage != null) {
      // Collecting without loading a previous index: start empty so that
      // kills are recorded instead of silently dropped.
      this.perTestCoverage = PerTestCoverageIndex();
    }
  }

  /// Runs the mutation tests asynchronously.
  /// The test run uses the options given during construction.
  ///
  /// During testing, a new process will be spawned for each given command.
  Future<bool> runMutationTest() async {
    await _authorizeScope();
    if (_isEmptyChangedScope) {
      system.writeLine(
        'No changed files in the selected scope; nothing to mutate.',
      );
      return true;
    }
    _initializeIncrementalState();
    try {
      final mutationPlan = await plan(withSession: true);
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
        if (data.session != null) {
          data.contentsHash = sha256Hex(planned.source);
        }
        data.results.startFileTest(planned.target.path, planned.source);

        final count = planned.mutants.length;
        var shardCount = count;
        var shardOffset = 0;
        if (shard != null) {
          final (start, end) = shard!.sliceBoundsAt(
            count,
            _globalMutantIndex,
            planTotal,
          );
          shardCount = end - start;
          shardOffset = start;
          _globalMutantIndex += count;
        }
        data.bar.startFile(planned.target.path, shardCount);
        if (shardCount == 0) {
          continue;
        }

        data.test.reportSelection(
          data.configuration,
          data.results.system,
          planned.target.path,
          dry: dry,
        );
        final pooled = _runsInSandbox(data) ? _createWorkerPool(data) : null;
        var failed = 0;
        Object? failure;
        StackTrace? failureStack;
        try {
          failed = await _doMutationTests(
            data,
            pool: pooled,
            schemata: schemata,
            skip: shardOffset,
            limit: shardCount,
            planned: planned.mutants,
            lineIndex: planned.lineIndex,
          );
        } catch (error, stackTrace) {
          failure = error;
          failureStack = stackTrace;
        }
        if (failure != null || !_continue) {
          // Let an in-flight test process tree die before the source is
          // restored: a still running test must not observe the restored file.
          await _awaitKilledRunners();
        }
        if (!dry && pooled == null) {
          // restore original, no matter what happened
          try {
            system.writeFile(planned.target.path, planned.source);
          } catch (restoreError, restoreStack) {
            if (failure == null) {
              Error.throwWithStackTrace(restoreError, restoreStack);
            }
            // An in-flight failure wins; report the restore error beside it.
            system.writeLine(
              'Failed to restore ${planned.target.path}: $restoreError',
            );
          }
        }
        pooled?.dispose();
        if (failure != null) {
          Error.throwWithStackTrace(failure, failureStack!);
        }
        data.bar.endFile(failed);
        foundAll = data.results.success && foundAll;
        if (dry) {
          continue;
        }
        if (!_continue) {
          break;
        }
      }
      if (_cache != null || _journal != null) {
        reporter.cacheEnabled = _cache != null;
        reporter.resumeEnabled = _journal != null;
        reporter.cacheHits = _cache?.hits ?? 0;
        reporter.cacheMisses = _cache?.misses ?? 0;
        reporter.resumeSkips = _journal?.skipped ?? 0;
      }
      createReport(
        reporter,
        outputPath,
        format,
        coverageData,
        shard,
        deterministic,
        planTotal,
      );
      if (writePerTestCoverage != null) {
        final index = perTestCoverage;
        // Never replace an existing index with `{}`: an empty collection is
        // only worth writing when there is nothing to lose at that path.
        if (index != null &&
            (!index.isEmpty || !system.fileExists(writePerTestCoverage!))) {
          system.writeFile(
            writePerTestCoverage!,
            const JsonEncoder.withIndent('  ').convert(index.toJson()),
          );
        }
      }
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

  /// Counts all mutations done by all input files
  Future<int> count() async {
    await _authorizeScope();
    if (_isEmptyChangedScope) {
      system.writeLine(
        'No changed files in the selected scope; nothing to mutate.',
      );
      return 0;
    }
    var totalCount = 0;
    var fileCount = 0;
    for (final file in inputs) {
      final data = _createMutationDataFromMembers(file, false);
      if (_hasChangedScope && data.configuration.files.isEmpty) {
        continue;
      }
      for (final current in data.configuration.files) {
        totalCount += await _readFileAndCountMutations(current, data);
        fileCount += 1;
      }
    }
    if (inputs.isEmpty) {
      final data = _createMutationDataFromMembers('', true);
      if (_hasChangedScope && data.configuration.files.isEmpty) {
        system.writeLine('Found 0 mutations in 0 source files!');
        return 0;
      }
      for (final current in data.configuration.files) {
        totalCount += await _readFileAndCountMutations(current, data);
        fileCount += 1;
      }
    }
    system.writeLine('Found $totalCount mutations in $fileCount source files!');
    bar.mutationCount = totalCount;
    return totalCount;
  }

  /// The mutation rules active for [data].
  ///
  /// The AST engine only applies to Dart sources; every other file keeps using
  /// the text based rules. Every run path (classic, parallel, schemata, plan)
  /// must select its rules here, so the planned and executed mutants always
  /// agree.
  List<Mutation> _activeMutations(MutationData data) {
    final useAst =
        data.configuration.engine == MutationEngine.ast &&
        data.filename.path.endsWith('.dart');
    if (useAst) {
      validateDartSource(data.filename.path, data.contents);
      return data.configuration.astMutations;
    }
    return data.configuration.mutations;
  }

  /// Plans all mutations in a single pass: parses configurations, reads
  /// every target file once, and runs every rule + exclusion scan once.
  ///
  /// The returned [MutantPlan] is consumed by [runMutationTest] so the run
  /// phase performs zero duplicate reads or parses.
  Future<MutantPlan> plan({bool withSession = false}) async {
    await _authorizeScope();
    final mutants = <MutantDescriptor>[];
    _plannedFiles.clear();
    final files = inputs.isNotEmpty ? inputs : const [''];
    final useDefaultConfig = inputs.isEmpty;
    for (final file in files) {
      final data = _createMutationDataFromMembers(
        file,
        useDefaultConfig,
        withSession: withSession,
      );
      if (_hasChangedScope && data.configuration.files.isEmpty) {
        continue;
      }
      for (final current in data.configuration.files) {
        final source = system.readFile(current.path);
        data.filename = current;
        data.contents = source;
        final index = FileMutationIndex(
          source,
          current.whitelist,
          data.configuration.exclusions,
        );
        final planned = <_PlannedMutant>[];
        var ruleIndex = 0;
        for (final mutation in _activeMutations(data)) {
          try {
            for (final m in mutation.allMutations(
              source,
              current.whitelist,
              data.configuration.exclusions,
              index: index,
            )) {
              planned.add(
                _PlannedMutant(mutation, m.match!, m.line.replacementIndex),
              );
              mutants.add(
                MutantDescriptor(
                  current.path,
                  ruleIndex,
                  m.line.start,
                  m.line.end,
                  m.line.replacementIndex,
                  m.line.line,
                ),
              );
            }
          } catch (e) {
            var errorText =
                'There was an error while processing file "${current.path}" with pattern ';
            if (mutation.id != null) {
              errorText += '(id: "${mutation.id}") ';
            }
            throw MutationError(
              '$errorText"${mutation.pattern}"\n\n $e \n\n Rerun with -v to see a more detailed report.',
            );
          }
          ruleIndex += 1;
        }
        _plannedFiles.add(
          _PlannedFile(data, current, source, planned, index.lineIndex),
        );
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

  bool get _hasChangedScope =>
      _scopeDecision?.authorization == MutationScopeAuthorization.changed;

  bool get _isEmptyChangedScope =>
      _hasChangedScope && _scopeDecision!.changedFiles.isEmpty;

  Future<void> _authorizeScope() async {
    if (_scopeDecision != null || dry && changedSince == null) {
      return;
    }
    _scopeDecision = await const GitMutationScopePolicy().authorize(
      context: Platform.environment['GITHUB_ACTIONS'] == 'true'
          ? MutationRunContext.hosted
          : MutationRunContext.local,
      allowLocalFull: allowLocalFull,
      changedSince: changedSince,
      projectRoot: projectRoot,
    );
  }

  MutationData _createMutationDataFromMembers(
    String file,
    bool useDefaultConfig, {
    bool withSession = false,
  }) {
    return _createMutationData(
      file,
      outputPath,
      dry,
      format,
      ruleFiles: ruleFiles,
      addBuiltin: builtinRules,
      useDefaultConfig: useDefaultConfig,
      withSession: withSession,
    );
  }

  Future<int> _readFileAndCountMutations(
    TargetFile current,
    MutationData data,
  ) async {
    final source = system.readFile(current.path);
    data.filename = current;
    data.contents = source;
    return await _countMutations(data);
  }

  MutationData _createMutationData(
    String inputFile,
    String outputPath,
    bool dry,
    ReportFormat format, {
    List<String>? ruleFiles,
    bool addBuiltin = true,
    bool useDefaultConfig = false,
    bool withSession = true,
  }) {
    final configuration = Configuration(system, dry);
    configuration.engine = engine;
    configuration.scopeDecision = _scopeDecision;
    final tests = platformFactory.createTestRunner()
      ..allowLocalFull = allowLocalFull;
    reporter.addInputFile(inputFile);
    _activeTestRunners.add(tests);
    if (ruleFiles != null && ruleFiles.isNotEmpty) {
      for (final rf in ruleFiles) {
        configuration.addRulesFromFile(rf);
        reporter.addInputFile(rf);
      }
    }
    if (!useDefaultConfig) {
      if (inputFile.endsWith('.xml')) {
        system.verboseWriteLine(
          'Loading additional XML configuration : "$inputFile"',
        );
        configuration.addRulesFromFile(inputFile);
      } else {
        configuration.files.add(TargetFile(inputFile, []));
      }
    } else {
      system.verboseWriteLine(
        'No input files found - assuming default dart configuration!',
      );
      configuration.parseXMLString(dartDefaultConfiguration());
    }
    if (excludeStrings) {
      system.writeLine('[experimental] exclusion of strings is enabled');
      configuration.parseXMLString(dartExcludeStringsConfiguration());
    }
    if (addBuiltin) {
      if (configuration.engine == MutationEngine.ast) {
        system.verboseWriteLine('Adding the builtin AST mutation rules!');
        configuration.addAstBuiltinRules();
      }
      system.verboseWriteLine('Adding the builtin default mutation rules!');
      reporter.addInputFile('Builtin Rules');
      configuration.parseXMLString(builtinMutationRules());
    }
    configuration.selectTests = selectTests;
    configuration.untestedPolicy = untestedPolicy;
    configuration.alwaysRunTests = alwaysRunTests
        .map((pattern) => PathMatcher(pattern, false))
        .toList();
    final decision = _scopeDecision;
    if (decision != null &&
        decision.authorization == MutationScopeAuthorization.changed) {
      const GitMutationScopePolicy().restrictToChangedFiles(
        configuration,
        decision.changedFiles,
        projectRoot: projectRoot,
      );
      if (configuration.files.isEmpty) {
        return MutationData(
          configuration,
          tests,
          TargetFile('', []),
          '',
          reporter,
          bar,
          coverageData,
          projectRoot: projectRoot,
        );
      }
    }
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
        environment: _environmentFor(configuration),
        environmentFor: (file) => _environmentForFile(configuration, file),
      );
    }
    return MutationData(
      configuration,
      tests,
      TargetFile('', []),
      '',
      reporter,
      bar,
      coverageData,
      session: session,
      perTestCoverage: perTestCoverage,
      projectRoot: projectRoot,
    );
  }

  /// Checks if the tests in [cfg] can be run by the test runner [executor] on the unmodified sources.
  Future<void> checkTests(Configuration cfg, TestRunner executor) async {
    system.verboseWriteLine(
      'Checking if the test commands work with unmodified sources ...',
    );
    if (cfg.dry) {
      return;
    }
    final test = await executor.run(
      cfg,
      system,
      outputOnFailure: true,
      allowEarlyKill: false,
    );
    if (test.result != TestResult.Undetected) {
      throw MutationError(
        'Running the test commands failed with unmodified code! Aborting.',
      );
    }
  }

  /// Counts the mutations possible mutations in [data].
  Future<int> _countMutations(MutationData data) async {
    system.verboseWriteLine(
      'Counting mutations in file "${data.filename.path}"',
    );
    final index = FileMutationIndex(
      data.contents,
      data.filename.whitelist,
      data.configuration.exclusions,
    );
    var count = 0;
    for (final mutation in _activeMutations(data)) {
      count += countMutationsFor(
        mutation,
        data.contents,
        data.filename.whitelist,
        data.configuration.exclusions,
        index: index,
      );
    }
    return count;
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
      return _runParallel(data, pool, skip: skip, limit: limit);
    }
    if (schemata && !data.configuration.dry) {
      final mutants = _collectMutants(data, planned, lineIndex);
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
    final index = FileMutationIndex(
      data.contents,
      data.filename.whitelist,
      data.configuration.exclusions,
    );
    for (final mutation in _activeMutations(data)) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final m in mutation.allMutations(
          data.contents,
          data.filename.whitelist,
          data.configuration.exclusions,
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

  /// Materializes the mutants of [data] in canonical order.
  ///
  /// [skip] and [limit] select the slice of this file's mutations to run
  /// (shard support); the default materializes all.
  List<_MutantTask> _materializeMutations(
    MutationData data, {
    int skip = 0,
    int? limit,
  }) {
    final tasks = <_MutantTask>[];
    var seen = 0;
    final end = limit == null ? null : skip + limit;
    final index = FileMutationIndex(
      data.contents,
      data.filename.whitelist,
      data.configuration.exclusions,
    );
    for (final mutation in _activeMutations(data)) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final mutated in mutation.allMutations(
          data.contents,
          data.filename.whitelist,
          data.configuration.exclusions,
          index: index,
        )) {
          if (end != null && seen >= end) {
            return tasks;
          }
          final inSlice = end == null || seen >= skip;
          seen += 1;
          if (!inSlice) {
            continue;
          }
          data.results.system.verboseWriteLine('${mutated.line}');
          tasks.add(_MutantTask(mutated));
        }
      } catch (e) {
        throw _mutationProcessingError(data.filename.path, mutation, e);
      }
    }
    return tasks;
  }

  /// Runs the mutants of [data] on the workers of [pool].
  ///
  /// The test results are applied to the report in canonical order after all
  /// workers finished, so the generated reports do not depend on the order in
  /// which the workers complete.
  Future<int> _runParallel(
    MutationData data,
    _WorkerPool pool, {
    int skip = 0,
    int? limit,
  }) async {
    final tasks = _materializeMutations(data, skip: skip, limit: limit);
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

  /// Collects every mutant of the current file, in the same deterministic
  /// order the classic path visits them.
  List<MutatedCode> _collectMutants(
    MutationData data, [
    List<_PlannedMutant>? planned,
    LineIndex? lineIndex,
  ]) {
    if (planned != null) {
      return [for (final p in planned) p.replay(data.contents, lineIndex)];
    }
    final index = FileMutationIndex(
      data.contents,
      data.filename.whitelist,
      data.configuration.exclusions,
    );
    final mutants = <MutatedCode>[];
    for (final mutation in _activeMutations(data)) {
      data.results.system.verboseWriteLine('Pattern: ${mutation.pattern}');
      try {
        for (final m in mutation.allMutations(
          data.contents,
          data.filename.whitelist,
          data.configuration.exclusions,
          index: index,
        )) {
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
          '$errorText"${mutation.pattern}"\n\n $e \n\n Rerun with -v to see a more detailed report.',
        );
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
    for (var i = 0; i < mutants.length; i++) {
      final m = mutants[i];
      if (!data.coverageData.isCoveredByTests(path, m.line.line)) {
        data.results.addTestReport(
          path,
          m.line,
          TestReport(TestResult.NotCovered),
        );
        failed += 1;
        continue;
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
      );
      if (baseline.result != TestResult.Undetected) {
        system.verboseWriteLine(
          '[schemata] baseline failed for a batch of ${batch.length} mutants - isolating',
        );
        return null;
      }
      var failed = 0;
      for (final guard in batch) {
        if (!_continue || data.results.bailTriggered) {
          break;
        }
        final timer = Stopwatch()..start();
        final report = await data.test.run(
          data.configuration,
          data.results.system,
          include: (cmd) => cmd.group != 'compile',
          environment: {activeMutantEnvironmentVariable: guard.mutant.id},
        );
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
    List<MutatedCode> classic,
  ) async {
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

  /// All test runners that may currently have a child process running.
  final Set<TestRunner> _activeTestRunners = {};

  bool _bailTriggered = false;

  /// Whether the run was stopped because the maximum number of surviving
  /// mutants was reached.
  bool get bailTriggered => _bailTriggered;

  /// Aborts the tests and restores the original state of the source code.
  void abortMutationTest() {
    _continue = false;
    system.writeLine('Abort requested! Waiting for unfinished tasks...');
    for (final runner in _activeTestRunners.toList()) {
      runner.kill();
    }
  }

  /// Waits until every in-flight test process tree has finished terminating.
  Future<void> _awaitKilledRunners() async {
    for (final runner in _activeTestRunners.toList()) {
      await runner.whenKilled();
    }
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

/// One planned mutant: the match and replacement variant discovered during
/// planning, enough to rebuild its [MutatedCode] without rescanning the file.
class _PlannedMutant {
  final Mutation mutation;
  final Match match;
  final int replacementIndex;

  const _PlannedMutant(this.mutation, this.match, this.replacementIndex);

  MutatedCode replay(String source, [LineIndex? lineIndex]) {
    final mutatedText = mutation.replacements[replacementIndex].replace(
      source,
      match,
    );
    final line = createMutatedLine(
      match.start,
      match.end,
      source,
      mutatedText,
      mutation,
      lineIndex: lineIndex,
    );
    line.replacementIndex = replacementIndex;
    return MutatedCode(
      mutatedText,
      line,
      start: match.start,
      end: match.end,
      match: match,
    );
  }
}

/// A file visited by [MutationTest.plan]: its parsed configuration, the source
/// read once, and the ordered mutants discovered from it.
class _PlannedFile {
  final MutationData data;
  final TargetFile target;
  final String source;
  final List<_PlannedMutant> mutants;
  final LineIndex lineIndex;

  const _PlannedFile(
    this.data,
    this.target,
    this.source,
    this.mutants,
    this.lineIndex,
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
    return p.normalize(p.relative(reportedPath, from: projectRoot));
  }
  final directory = command?.directory;
  if (directory == null || directory.isEmpty || directory == '.') {
    return reportedPath;
  }
  return p.normalize(p.join(directory, reportedPath));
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

/// The cache environment and per-file scope memo of one configuration.
class _CacheScopeState {
  _CacheScopeState({required this.global});

  final CacheEnvironment global;

  /// Whether per-file scoping is possible for this configuration; null until
  /// decided, so the decision - and its verbose line - is made once.
  bool? scopeable;
  TestSelectionEngine? engine;

  /// Non-Dart files below the hashed roots, shared by every scoped
  /// environment of this configuration.
  List<String>? assets;
  final Map<String, CacheEnvironment> scoped = {};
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
