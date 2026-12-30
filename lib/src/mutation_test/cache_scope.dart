// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../mutation_test.dart';

extension _MutationTestCacheScope on MutationTest {
  _CacheScopeState _cacheScopeStateFor(Configuration configuration) {
    final effectiveProjectRoot = projectRoot == Directory.current.path
        ? null
        : projectRoot;
    return _cacheScopeStates.putIfAbsent(
      configuration,
      () => _CacheScopeState(
        global: createCacheEnvironment(
          system: system,
          configuration: configuration,
          coveragePath: coveragePath,
          projectRoot: effectiveProjectRoot,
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
    // A defaulted projectRoot (== the working directory) keeps the
    // historical CWD-relative scoping; an explicit one is passed through.
    final effectiveProjectRoot = projectRoot == Directory.current.path
        ? null
        : projectRoot;
    state.engine ??= TestSelectionEngine(
      system,
      configuration,
      projectRoot: effectiveProjectRoot,
    );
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
      // templates below the same roots still change test outcomes, including
      // custom command roots such as integration_test/ or sub/test/.
      dependencies.addAll(
        state.assets ??= nonDartFiles(
          system,
          _assetRoots(system, configuration),
          projectRoot: effectiveProjectRoot,
        ),
      );
      return global.scopedTo(
        dependencies: scopedFilesDigest(system, dependencies),
        tests: scopedFilesDigest(system, tests),
      );
    });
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
}

/// The roots whose non-Dart files a scoped digest must cover: the default
/// dependency and test roots plus every custom root a command or an
/// always-run pattern points at (integration_test/, sub/test/, ...).
///
/// A root that does not exist is skipped: a command argument or pattern that
/// names nothing contributes no assets. The result is deduplicated.
List<String> _assetRoots(
  SystemInteractions system,
  Configuration configuration,
) {
  final roots = <String>{...defaultDependencyRoots, ...defaultTestRoots};
  for (final matcher in configuration.alwaysRunTests) {
    final directory = matcher.directoryBeforeFirstWildcard;
    if (directory != '.') {
      roots.add(directory);
    }
  }
  for (final command in configuration.commands) {
    for (final argument in command.arguments) {
      if (argument.startsWith('-')) continue;
      if (!system.directoryExists(argument)) continue;
      roots.add(argument);
    }
  }
  return roots.toList();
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
