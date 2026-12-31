// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/import_graph.dart';
import 'package:zuraffa_mutation_test/src/core/paths.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:path/path.dart' as p;

class _TestArguments {
  final List<String> roots;
  final Set<int> rootIndexes;
  _TestArguments(this.roots, this.rootIndexes);
}

/// The project files a mutant's verdict depends on, as far as the import
/// graph can prove it: the transitive imports of the mutated file and the
/// impacted test files with their own transitive imports (helpers, fixtures).
class CacheScope {
  CacheScope({required this.dependencies, required this.tests});

  final List<String> dependencies;
  final List<String> tests;
}

/// The configuration surface the import-graph test selection reads.
///
/// A narrow host interface so the selection engine depends on four fields
/// rather than on the whole [Configuration] - which would make the
/// configuration and the core selection layer import each other.
abstract interface class TestSelectionHost {
  List<Command> get commands;
  TestSelection get selectTests;
  UntestedPolicy get untestedPolicy;
  List<PathMatcher> get alwaysRunTests;
}

/// Whether every command of [configuration] is a dart/flutter test command
/// running with import-graph selection - the precondition for per-file
/// cache environments. Anything else depends on the whole tree.
bool canScopeCache(TestSelectionHost configuration) {
  if (configuration.commands.isEmpty) {
    return false;
  }
  for (final command in configuration.commands) {
    if ((command.selectTests ?? configuration.selectTests) !=
        TestSelection.imports) {
      return false;
    }
    if (!command.runsDartOrFlutterTests && !command.hasTestsPlaceholder) {
      return false;
    }
  }
  return true;
}

/// Applies the static Dart import graph to the configured test commands.
///
/// For a mutated file it computes the test files that can possibly observe
/// the mutation, applies the configured [UntestedPolicy] when none exist, and
/// rewrites the command arguments while keeping every runner flag.
class TestSelectionEngine {
  TestSelectionEngine(this.system, this.configuration, {this.projectRoot});

  final SystemInteractions system;
  final TestSelectionHost configuration;

  /// When set (and not `.`), the graph, test roots and rewritten paths resolve
  /// under this root instead of the working directory. Null or `.` keeps the
  /// historical CWD-relative behavior untouched.
  final String? projectRoot;

  ImportGraph? _graph;
  final Map<Command, _TestArguments> _arguments = {};

  /// The selection that applies to [command]: its own attribute wins over
  /// the global configuration.
  TestSelection effectiveSelection(Command command) =>
      command.selectTests ?? configuration.selectTests;

  /// The sorted test files that can observe a mutation in [targetFile].
  List<String> impactedTests(Command command, String targetFile) {
    return _graphFor().impactedTests(
      targetFile,
      alwaysRun: configuration.alwaysRunTests,
    );
  }

  /// The files a mutant in [targetFile] depends on, or null when the
  /// closure cannot be proven and the caller must use the full tree.
  ///
  /// Null when the command does not run with import-graph selection, is not
  /// a test command, the target or any impacted test has unresolved imports,
  /// an always-run pattern matches no known test file, or no test observes
  /// the target (the full suite runs then).
  CacheScope? cacheScopeFor(Command command, String targetFile) {
    if (effectiveSelection(command) != TestSelection.imports) {
      return null;
    }
    if (!_isTestCommand(command)) {
      return null;
    }
    final graph = _graphFor();
    for (final matcher in configuration.alwaysRunTests) {
      if (!graph.testFiles.any(matcher.matches)) {
        return null;
      }
    }
    if (graph.hasUnresolvedDependencies(targetFile)) {
      return null;
    }
    final impacted = graph.impactedTests(
      targetFile,
      alwaysRun: configuration.alwaysRunTests,
    );
    if (impacted.isEmpty) {
      return null;
    }
    final tests = <String>{};
    for (final test in impacted) {
      if (graph.hasUnresolvedDependencies(test)) {
        return null;
      }
      tests.add(test);
      tests.addAll(graph.transitiveDependencies(test));
    }
    return CacheScope(
      dependencies: graph.transitiveDependencies(targetFile),
      tests: tests.toList()..sort(),
    );
  }

  /// The command to run exactly [tests], in the given order.
  ///
  /// The `{tests}` placeholder is expanded, configured test roots are
  /// replaced and the paths are made relative to the command's working
  /// directory. Unlike [commandFor], the order is preserved: adaptive
  /// per-test selection relies on it.
  Command commandForTests(Command command, List<String> tests) {
    if (!_isTestCommand(command)) {
      return command;
    }
    return _rewrite(command, tests, sort: false);
  }

  /// The command that runs the recorded killers of a mutated line first and
  /// then every other test that can observe it.
  ///
  /// Per-test coverage records the killers of a line, but a mutant can still
  /// be killed by a different test the index does not know about. Running only
  /// the recorded killers would report that mutant as undetected, so the
  /// killers run first in their recorded order and the rest of the eligible
  /// suite follows in sorted order.
  ///
  /// Returns null when the mutation cannot be observed at all and the untested
  /// policy is [UntestedPolicy.skip]; the caller then reports the mutation as
  /// not covered.
  Command? commandForPrioritizedTests(
    Command command,
    List<String> preferredTests,
    String targetFile,
  ) {
    if (!_isTestCommand(command)) {
      return command;
    }
    final imports = effectiveSelection(command) == TestSelection.imports;
    Command? fileSelection;
    if (imports) {
      fileSelection = commandFor(command, targetFile);
      if (fileSelection == null) {
        return null;
      }
    }
    final roots = _testArguments(command).roots;
    final alwaysRun = configuration.alwaysRunTests;
    final eligible = <String>{};
    if (imports) {
      final impacted = impactedTests(command, targetFile).where(
        (file) =>
            roots.any((root) => file == root || p.isWithin(root, file)) ||
            alwaysRun.any((matcher) => matcher.matches(file)),
      );
      if (impacted.isEmpty &&
          configuration.untestedPolicy == UntestedPolicy.fullSuite) {
        for (final file in _testFilesUnder(roots)) {
          eligible.add(canonicalPath(file));
        }
      } else {
        for (final file in impacted) {
          eligible.add(canonicalPath(file));
        }
      }
    } else {
      for (final file in _testFilesUnder(roots)) {
        eligible.add(canonicalPath(file));
      }
      for (final matcher in alwaysRun) {
        final directory = matcher.directoryBeforeFirstWildcard;
        if (directory == '.' || !system.directoryExists(directory)) {
          continue;
        }
        for (final file in _testFilesUnder([directory])) {
          if (matcher.matches(file)) {
            eligible.add(canonicalPath(file));
          }
        }
      }
    }
    final ordered = <String>[];
    final seen = <String>{};
    for (final preferred in preferredTests) {
      final canonical = canonicalPath(preferred);
      if (!system.fileExists(canonical)) {
        continue;
      }
      if (!eligible.contains(canonical)) {
        continue;
      }
      if (seen.add(canonical)) {
        ordered.add(canonical);
      }
    }
    for (final file in eligible.toList()..sort()) {
      if (seen.add(file)) {
        ordered.add(file);
      }
    }
    if (ordered.isEmpty) {
      return imports ? fileSelection! : command;
    }
    return _rewrite(command, ordered, sort: false);
  }

  /// Every `*_test.dart` file under [roots] (recursively), as canonical paths.
  List<String> _testFilesUnder(List<String> roots) {
    final found = <String>{};
    for (final root in roots) {
      if (system.fileExists(root)) {
        if (root.endsWith('_test.dart')) {
          found.add(canonicalPath(root));
        }
        continue;
      }
      if (!system.directoryExists(root)) {
        continue;
      }
      for (final file in system.listDirectoryContents(root, true, [
        RegExp(r'_test\.dart$'),
      ])) {
        if (file.endsWith('_test.dart')) {
          found.add(canonicalPath(file));
        }
      }
    }
    return found.toList();
  }

  /// The command to run for a mutation in [targetFile].
  ///
  /// Returns null if the mutation cannot be observed by any test and the
  /// untested policy is [UntestedPolicy.skip] - the caller must then report
  /// the mutation as not covered instead of as killed.
  Command? commandFor(Command command, String targetFile) {
    if (effectiveSelection(command) != TestSelection.imports) {
      return command;
    }
    if (!_isTestCommand(command)) {
      return command;
    }
    final roots = _testArguments(command).roots;
    final tests = impactedTests(command, targetFile)
        .where(
          (file) =>
              roots.any((root) => file == root || p.isWithin(root, file)) ||
              configuration.alwaysRunTests.any(
                (matcher) => matcher.matches(file),
              ),
        )
        .toList();
    if (tests.isEmpty) {
      if (configuration.untestedPolicy == UntestedPolicy.skip) {
        system.writeLine(
          'select-tests: no test imports "$targetFile" - skipping the mutation (untested-policy=skip)',
        );
        return null;
      }
      system.writeLine(
        'select-tests: no test imports "$targetFile" - running the full test suite (untested-policy=full-suite)',
      );
      if (command.hasTestsPlaceholder) {
        return _commandForFullSuite(command);
      }
      return command;
    }
    return _rewrite(command, tests);
  }

  /// The command for a baseline run (no mutation target): expands `{tests}`
  /// to the command's configured/discovered test roots so the literal
  /// placeholder never reaches the test process, or removes the placeholder
  /// when the command declares no roots (the runner then discovers them).
  /// Without this, a baseline `checkTests()`/full run would pass the literal
  /// placeholder to the test command and abort with a false failure.
  Command commandForFullSuite(Command command) {
    if (!command.hasTestsPlaceholder || !_isTestCommand(command)) {
      return command;
    }
    return _commandForFullSuite(command);
  }

  Command _commandForFullSuite(Command command) {
    final roots = _testArguments(command).roots;
    if (roots.isEmpty) {
      return command.copyWithArguments(
        command.arguments
            .where((argument) => !argument.contains(Command.testsPlaceholder))
            .toList(),
      );
    }
    return _rewrite(command, roots);
  }

  ImportGraph _graphFor() {
    final existing = _graph;
    if (existing != null) {
      return existing;
    }
    final effectiveRoot = _effectivePackageRoot();
    final graph = ImportGraph(
      system,
      packageName: _packageName(effectiveRoot),
      // `.` (the CWD case) keeps the original null projectRoot exactly
      projectRoot: effectiveRoot == '.' ? null : effectiveRoot,
    );
    for (final command in configuration.commands) {
      if (effectiveSelection(command) != TestSelection.imports) {
        continue;
      }
      if (!_isTestCommand(command)) {
        continue;
      }
      for (final root in _testArguments(command).roots) {
        graph.addTestRoot(root);
      }
    }
    // Always-run patterns may point outside every command root, so their
    // fixed directory prefix is registered as a root too - otherwise those
    // tests are never discovered and the pattern silently does nothing.
    for (final matcher in configuration.alwaysRunTests) {
      final directory = matcher.directoryBeforeFirstWildcard;
      if (directory != '.' && system.directoryExists(directory)) {
        graph.addTestRoot(directory);
      }
    }
    graph.build();
    return _graph = graph;
  }

  String _packageName(String root) {
    // canonicalize so a `.` root reads the same key as the historical
    // literal 'pubspec.yaml' (mock tests and CWD callers depend on it)
    final pubspec = canonicalPath(p.join(root, 'pubspec.yaml'));
    if (!system.fileExists(pubspec)) {
      return '';
    }
    final match = RegExp(
      r'^name:\s*([A-Za-z0-9_]+)',
      multiLine: true,
    ).firstMatch(system.readFile(pubspec));
    return match?.group(1) ?? '';
  }

  /// The directory [command] executes in, expressed in the [projectRoot]
  /// coordinate when one is set, so graph roots and rewritten paths stay in
  /// one coordinate system. Null or `.` projectRoot returns the command
  /// directory untouched - the historical CWD-relative behavior.
  String _workingDirectory(Command command) {
    final base = command.directory ?? '.';
    final root = projectRoot;
    if (root == null || root == '.') return base;
    // Canonicalize (forward slashes) so graph roots, mock lookups and the
    // rewritten arguments all share one separator style on Windows.
    return _normalize(p.join(root, base));
  }

  /// The package root the import graph serves: the single test command
  /// working directory holding its own pubspec.yaml (a monorepo subdir) when
  /// there is exactly one, else the project root. Null or `.` projectRoot is
  /// the working directory.
  String _effectivePackageRoot() {
    if (projectRoot == null || projectRoot == '.') return '.';
    final roots = <String>{};
    for (final command in configuration.commands) {
      if (effectiveSelection(command) != TestSelection.imports) continue;
      if (!_isTestCommand(command)) continue;
      final candidate = _normalize(
        p.join(projectRoot!, command.directory ?? '.'),
      );
      // Canonicalize the pubspec lookup key too: the candidate is already
      // canonical (forward slashes), but a native p.join would reintroduce
      // the platform separator (backslash on Windows) and miss the canonical
      // mock/file key. Same treatment as _packageName/_workingDirectory.
      if (system.fileExists(canonicalPath(p.join(candidate, 'pubspec.yaml')))) {
        roots.add(candidate);
      }
    }
    return roots.length == 1
        ? canonicalPath(roots.first)
        : canonicalPath(projectRoot!);
  }

  _TestArguments _testArguments(Command command) {
    final cached = _arguments[command];
    if (cached != null) {
      return cached;
    }
    // Value-taking options live in one shared, SDK-verified list so the two
    // scanners cannot drift (commands.dart.valueTakingDartOptions).
    final roots = <String>[];
    final rootIndexes = <int>{};
    final workingDirectory = _workingDirectory(command);
    final needsSubcommand = _isDartOrFlutter(command.command);
    var skippedSubcommand = false;
    var skipValue = false;
    for (var i = 0; i < command.arguments.length; i += 1) {
      final argument = command.arguments[i];
      if (skipValue) {
        // The separate value token of a value-taking option.
        skipValue = false;
        continue;
      }
      if (argument == '--') {
        // Everything after `--` is handed to the runner, not a test root.
        break;
      }
      if (valueTakingDartOptions.contains(argument)) {
        // Skip the separate value token; an inline `=value` needs none.
        if (!argument.contains('=')) {
          skipValue = true;
        }
        continue;
      }
      if (argument.startsWith('-') ||
          argument.contains(Command.testsPlaceholder)) {
        continue;
      }
      if (needsSubcommand && !skippedSubcommand) {
        // "dart test ..." - the first positional argument is the subcommand.
        skippedSubcommand = true;
        continue;
      }
      final path = _normalize(p.join(workingDirectory, argument));
      if (_isTestRoot(path)) {
        roots.add(path);
        rootIndexes.add(i);
      }
    }
    if (roots.isEmpty) {
      final fallback = _normalize(p.join(workingDirectory, 'test'));
      if (_isTestRoot(fallback)) {
        roots.add(fallback);
      }
    }
    final result = _TestArguments(roots, rootIndexes);
    _arguments[command] = result;
    return result;
  }

  bool _isDartOrFlutter(String program) {
    final name = p.basename(program);
    return name == 'dart' || name == 'flutter';
  }

  /// Whether [command] runs tests at all.
  ///
  /// Compile or build commands (`make -j8`) must never be rewritten with test
  /// files: their failure would be reported as a killed mutant.
  bool _isTestCommand(Command command) =>
      command.runsDartOrFlutterTests ||
      command.hasTestsPlaceholder ||
      _testArguments(command).rootIndexes.isNotEmpty;

  bool _isTestRoot(String path) {
    if (system.fileExists(path)) {
      return path.endsWith('_test.dart');
    }
    if (!system.directoryExists(path)) {
      return false;
    }
    return system
        .listDirectoryContents(path, true, [RegExp(r'\.dart$')])
        .any((file) => file.endsWith('_test.dart'));
  }

  Command _rewrite(Command command, List<String> tests, {bool sort = true}) {
    final workingDirectory = _workingDirectory(command);
    final relative = tests
        .map((test) => _normalize(p.relative(test, from: workingDirectory)))
        .toList();
    if (sort) {
      relative.sort();
    }
    final rootIndexes = _testArguments(command).rootIndexes;
    final arguments = <String>[];
    var usedPlaceholder = false;
    for (var i = 0; i < command.arguments.length; i += 1) {
      final argument = command.arguments[i];
      if (argument.contains(Command.testsPlaceholder)) {
        usedPlaceholder = true;
        if (argument == Command.testsPlaceholder) {
          arguments.addAll(relative);
        } else {
          arguments.add(
            argument.replaceAll(Command.testsPlaceholder, relative.join(' ')),
          );
        }
        continue;
      }
      if (rootIndexes.contains(i)) {
        continue;
      }
      arguments.add(argument);
    }
    if (!usedPlaceholder) {
      arguments.addAll(relative);
    }
    return command.copyWithArguments(arguments);
  }

  String _normalize(String path) => canonicalPath(path);
}
