// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../mutation_test.dart';

extension _MutationTestConfiguration on MutationTest {
  /// The mutation rules active for [data].
  ///
  /// The AST engine only applies to Dart sources; every other file keeps using
  /// the text based rules. Every run path (classic, parallel, schemata, plan)
  /// must select its rules here, so the planned and executed mutants always
  /// agree.
  ///
  /// `ast-resolved` resolves each file through the run's [ResolvedAstEngine]
  /// (one [AnalysisContextCollection] per run) and returns type-filtered
  /// mutants; the syntactic `ast` engine keeps its current behavior untouched.
  Future<List<Mutation>> _activeMutations(MutationData data) async {
    final engineType = data.configuration.engine;
    final isDart = data.filename.path.endsWith('.dart');
    if ((engineType == MutationEngine.ast ||
            engineType == MutationEngine.astResolved) &&
        isDart) {
      validateDartSource(data.filename.path, data.contents);
      if (engineType == MutationEngine.ast) {
        // One index per file: the shared rule list of the configuration
        // would otherwise read every file's matches through the process-wide
        // parse cache, which the previously handled file may still own.
        return createAstMutations(
          firstIndex: data.configuration.astMutations.firstOrNull?.index ?? 0,
          disabledRules: data.configuration.disabledAstRules,
          index: AstRuleIndex(data.contents),
        );
      }
      final resolved = _resolvedEngine ??= ResolvedAstEngine(projectRoot);
      return resolved.mutationsForFile(
        data.filename.path,
        disabledRules: data.configuration.disabledAstRules,
      );
    }
    return data.configuration.mutations;
  }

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
    final configuration = Configuration(
      system,
      dry,
      // A defaulted projectRoot (== the working directory) keeps the
      // historical CWD-relative resolution; an explicit one is passed through.
      projectRoot: projectRoot == Directory.current.path ? null : projectRoot,
    );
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
    // Re-apply the CLI engine after XML parsing: an <engine mode="..."> element
    // parsed above would otherwise override an explicitly-passed --engine (#157).
    if (engineExplicit) {
      configuration.engine = engine;
    }
    if (addBuiltin) {
      if (configuration.engine == MutationEngine.ast ||
          configuration.engine == MutationEngine.astResolved) {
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
        configuration.files,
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

  /// Counts the mutations possible mutations in [data].
  Future<int> _countMutations(MutationData data) async {
    system.verboseWriteLine(
      'Counting mutations in file "${data.filename.path}"',
    );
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
    var count = 0;
    for (final mutation in await _activeMutations(data)) {
      count += countMutationsFor(
        mutation,
        data.contents,
        data.filename.whitelist,
        exclusions,
        index: index,
      );
    }
    return count;
  }
}

/// Exclusions for [source], adding the string literal (and adjacent string)
/// ranges of Dart sources when the text engine is used, so text rules never
/// mutate operators inside string literals (issue #2635). Comments are already
/// excluded by the builtin rules. The AST engine already skips these regions;
/// this keeps the default text engine consistent with it. Non-Dart files and
/// the AST engine are untouched.
List<Range> textExclusionsFor(
  List<Range> base,
  String source,
  String path,
  MutationEngine engine,
) {
  if (engine != MutationEngine.regex) return base;
  if (!path.endsWith('.dart')) return base;
  return [...base, ...dartNonCodeRanges(source)];
}
