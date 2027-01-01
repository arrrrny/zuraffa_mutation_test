part of '../mutation_test.dart';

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
  final ReportData reporter;

  /// If the test runner should print many messages to the command line.
  bool verbose;

  /// Performs a dry run - no actual mutations are applied and no test commands are run.
  bool dry;

  /// If the builtin rules should be loaded.
  bool builtinRules;

  /// The progress bar printed to the command line.
  final AppProgressBar bar;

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
  final String? coveragePath;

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

  /// Abstraction for the system.
  final SystemInteractions system;

  /// Factory creating other objects
  final PlatformFactory platformFactory;

  final ProjectLineCoverage coverageData;

  /// The number of mutants that are executed in parallel.
  int concurrency;

  /// How long the run may stay silent (no progress, no live child, no output)
  /// before the run-level stall detector aborts it and reports a stall.
  /// Default: 120s.
  Duration stallWindow;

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

  /// Whether [engine] was set explicitly on the command line.
  ///
  /// When true, an `<engine mode="...">` element in the XML configuration must
  /// not override it (issue #157). Defaults to false so the historical
  /// "XML wins when no flag was passed" behavior is preserved.
  final bool engineExplicit;

  /// The type-resolved engine, created lazily on first `ast-resolved` file
  /// and reused for every file of the run (one [AnalysisContextCollection]).
  /// Disposed in [runMutationTest]'s `finally`.
  ResolvedAstEngine? _resolvedEngine;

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
  factory MutationTest(
    List<String> inputs,
    String outputPath,
    bool verbose,
    bool dry,
    ReportFormat format, {
    List<String>? ruleFiles,
    bool builtinRules = true,
    bool quiet = false,
    PlatformFactory? platform,
    String? coverage,
    String? perTestCoverage,
    String? writePerTestCoverage,
    bool excludeStrings = false,
    int concurrency = 1,
    Duration stallWindow = const Duration(seconds: 120),
    bool sandbox = false,
    String? projectRoot,
    String? sandboxBasePath,
    bool useCopyOnWrite = true,
    TestSelection selectTests = TestSelection.none,
    UntestedPolicy untestedPolicy = UntestedPolicy.fullSuite,
    List<String> alwaysRunTests = const [],
    bool schemata = false,
    Shard? shard,
    bool deterministic = false,
    MutationEngine engine = MutationEngine.regex,
    bool engineExplicit = false,
    bool failFastTests = false,
    int? maxSurvivors,
    String? cacheDirectory,
    bool cacheReadOnly = false,
    String? resumeFile,
    bool allowLocalFull = false,
    String? changedSince,
  }) {
    if (concurrency < 1) {
      throw ArgumentError.value(concurrency, 'concurrency', 'must be >= 1');
    }
    if (schemata && (concurrency > 1 || sandbox)) {
      throw MutationError(
        'schemata mode cannot be combined with concurrency > 1 or sandbox',
      );
    }
    // Built once so the reporter, the progress bar and the coverage reader
    // all write through the same system abstraction.
    final collaborators = _RunCollaborators.build(
      platform ?? PlatformFactory(),
      verbose,
      quiet,
      coverage: coverage,
      projectRoot: projectRoot ?? Directory.current.path,
    );
    return MutationTest._(
      inputs,
      outputPath,
      verbose,
      dry,
      format,
      collaborators,
      ruleFiles,
      builtinRules,
      quiet,
      perTestCoverage,
      writePerTestCoverage,
      excludeStrings,
      concurrency,
      stallWindow,
      sandbox,
      projectRoot ?? Directory.current.path,
      sandboxBasePath,
      useCopyOnWrite,
      selectTests,
      untestedPolicy,
      alwaysRunTests,
      schemata,
      shard,
      deterministic,
      engine,
      engineExplicit,
      failFastTests,
      maxSurvivors,
      cacheDirectory,
      cacheReadOnly,
      resumeFile,
      allowLocalFull,
      changedSince,
    );
  }

  MutationTest._(
    this.inputs,
    this.outputPath,
    this.verbose,
    this.dry,
    this.format,
    _RunCollaborators collaborators,
    this.ruleFiles,
    this.builtinRules,
    this.quiet,
    String? perTestCoverage,
    this.writePerTestCoverage,
    this.excludeStrings,
    this.concurrency,
    this.stallWindow,
    this.sandbox,
    this.projectRoot,
    this.sandboxBasePath,
    this.useCopyOnWrite,
    this.selectTests,
    this.untestedPolicy,
    this.alwaysRunTests,
    this.schemata,
    this.shard,
    this.deterministic,
    this.engine,
    this.engineExplicit,
    this.failFastTests,
    this.maxSurvivors,
    this.cacheDirectory,
    this.cacheReadOnly,
    this.resumeFile,
    this.allowLocalFull,
    this.changedSince,
  ) : platformFactory = collaborators.platformFactory,
      system = collaborators.system,
      coveragePath = collaborators.coveragePath,
      coverageData = collaborators.coverageData,
      reporter = ReportData(builtinRules, collaborators.system),
      bar = AppProgressBar(0, 0.8, collaborators.system) {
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
    // Reset per-run cursor state: a second run on the same instance (e.g. a
    // shard re-run) must not inherit the previous run's end state.
    _globalMutantIndex = 0;
    _continue = true;
    _bailTriggered = false;
    await _authorizeScope();
    if (_isEmptyChangedScope) {
      system.writeLine(
        'No changed files in the selected scope; nothing to mutate.',
      );
      // Emit the report artifact even for an empty scope so consumers always
      // find it (planTotal 0; a NONE format still writes nothing).
      createReport(
        reporter,
        outputPath,
        format,
        coverage: coverageData,
        shard: shard,
        deterministic: deterministic,
        planTotal: 0,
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
        coverage: coverageData,
        shard: shard,
        deterministic: deterministic,
        planTotal: planTotal,
        scopedFiles: [for (final p in _plannedFiles) p.target.path],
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
      final resolved = _resolvedEngine;
      _resolvedEngine = null;
      if (resolved != null) await resolved.dispose();
      clearAstParseCache();
    }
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
        final exclusions = textExclusionsFor(
          data.configuration.exclusions,
          source,
          current.path,
          data.configuration.engine,
        );
        final index = FileMutationIndex(source, current.whitelist, exclusions);
        final planned = <_PlannedMutant>[];
        var ruleIndex = 0;
        final mutations = await _activeMutations(data);
        for (final mutation in mutations) {
          try {
            for (final m in mutation.allMutations(
              source,
              current.whitelist,
              exclusions,
              index: index,
            )) {
              planned.add(
                _PlannedMutant(mutation, m.match!, m.line.replacementIndex),
              );
              mutants.add(
                MutantDescriptor(
                  current.path,
                  ruleIndex,
                  m.match!.start,
                  m.match!.end,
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

/// The collaborators a [MutationTest] run shares, built once so the system
/// abstraction is the same object for the reporter, the progress bar and the
/// coverage reader.
class _RunCollaborators {
  _RunCollaborators._(
    this.platformFactory,
    this.system,
    this.coveragePath,
    this.coverageData,
  );

  factory _RunCollaborators.build(
    PlatformFactory platformFactory,
    bool verbose,
    bool quiet, {
    String? coverage,
    required String projectRoot,
  }) {
    final system = platformFactory.createSystemInteractions(
      verbose: verbose,
      quiet: quiet,
    );
    return _RunCollaborators._(
      platformFactory,
      system,
      coverage,
      coverage == null
          ? ProjectLineCoverage()
          : ProjectLineCoverage.fromLCOV(
              system.readFile(coverage),
              projectRoot: projectRoot,
            ),
    );
  }

  final PlatformFactory platformFactory;
  final SystemInteractions system;
  final String? coveragePath;
  final ProjectLineCoverage coverageData;
}
