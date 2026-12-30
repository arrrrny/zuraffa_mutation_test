part of '../mutant_cache.dart';

/// Computes the hex encoded SHA-256 hash of [bytes].
String sha256Bytes(List<int> bytes) {
  return sha256.convert(bytes).toString();
}

/// Computes the hex encoded SHA-256 hash of [text].
String sha256Hex(String text) {
  return sha256Bytes(utf8.encode(text));
}

String _normalizedPath(String path) => path.replaceAll('\\', '/');

String _mutantIdentity(String file, MutatedCode mutant) {
  final line = mutant.line;
  return [
    'file:${_normalizedPath(file)}',
    'rule:${line.mutation.index}:${line.mutation.id ?? ''}',
    'span:${line.line}:${line.start}:${line.end}',
    'replacement:${line.replacementIndex}',
    'mutated:${sha256Hex(mutant.text)}',
  ].join('\n');
}

/// The deterministic identity of a mutant.
///
/// It depends only on the mutated file, the rule and the match, so the same
/// mutant gets the same id on every run.
String mutantId({required String file, required MutatedCode mutant}) {
  return sha256Hex('mutant-id-v1\n${_mutantIdentity(file, mutant)}');
}

/// The fingerprint of everything a mutant's verdict depends on, except the
/// mutant itself.
///
/// Any change to the test command definition, the Dart/Flutter SDK, the tool
/// version, the coverage input, the resolved dependencies, the test
/// configuration, the source files of the project or its test files changes
/// [digest] and therefore every derived cache key.
class CacheEnvironment {
  CacheEnvironment({
    required this.commands,
    required this.dependencies,
    required this.tests,
    required this.sdkVersion,
    required this.toolVersion,
    required this.coverage,
    this.project = '',
  });

  /// Digest of the effective test command definitions.
  final String commands;

  /// Digest of the project sources that may be imported by the tests.
  final String dependencies;

  /// Digest of the test files.
  final String tests;

  /// The Dart (or Flutter) SDK version string.
  final String sdkVersion;

  /// The mutation_test version string.
  final String toolVersion;

  /// Digest of the coverage input, or "none".
  final String coverage;

  /// Digest of the project files that change how the tests behave without
  /// changing the source or test trees (dependency resolution, test runner
  /// configuration). Empty when no such files are hashed.
  final String project;

  /// The combined digest used in every cache key.
  late final String digest = sha256Hex(
    [
      'cache-environment-v1',
      'commands:$commands',
      'dependencies:$dependencies',
      'tests:$tests',
      'sdk:$sdkVersion',
      'tool:$toolVersion',
      'coverage:$coverage',
      'project:$project',
    ].join('\n'),
  );

  /// The same environment with the two tree digests replaced by per-file
  /// ones ([scopedFilesDigest]); commands, SDK, tool, coverage and project
  /// inputs are shared, so a change to any of them still invalidates all.
  CacheEnvironment scopedTo({
    required String dependencies,
    required String tests,
  }) {
    return CacheEnvironment(
      commands: commands,
      dependencies: dependencies,
      tests: tests,
      sdkVersion: sdkVersion,
      toolVersion: toolVersion,
      coverage: coverage,
      project: project,
    );
  }
}

/// Digest of exactly [files]: sorted, normalized, content hashed, with a
/// missing file recorded as absent. Used for per-file cache environments
/// derived from the import graph.
String scopedFilesDigest(SystemInteractions system, Iterable<String> files) {
  final sorted = files.map(_normalizedPath).toSet().toList()..sort();
  final buffer = StringBuffer();
  for (final file in sorted) {
    buffer.writeln('file:$file');
    buffer.writeln(
      system.fileExists(file)
          ? sha256Bytes(system.readFileBytes(file))
          : 'absent',
    );
  }
  return sha256Hex(buffer.toString());
}

String _commandDigest(Configuration configuration) {
  final buffer = StringBuffer();
  // The engine changes which mutants exist and how verdicts are produced: a
  // killed verdict from one engine must never satisfy another (E4).
  buffer.writeln('engine:${configuration.engine.name}');
  for (final command in configuration.commands) {
    buffer.writeln('command:${command.command}');
    // JSON encoding frames every argument: ['a b', 'c'] and ['a', 'b c']
    // digest differently instead of colliding on the joined string (E5).
    buffer.writeln('arguments:${jsonEncode(command.arguments)}');
    buffer.writeln(
      'resolved:${jsonEncode(command.resolvedArguments(configuration.failFastTests))}',
    );
    buffer.writeln('expected:${command.expectedReturnValue}');
    buffer.writeln('timeout:${command.timeout?.inMilliseconds}');
    buffer.writeln('directory:${command.directory}');
    buffer.writeln('group:${command.group}');
    buffer.writeln('retry:${command.retry}');
    buffer.writeln('reporter:${command.reporter}');
    buffer.writeln('failFast:${command.failFast}');
    buffer.writeln('maxMemoryMb:${command.maxMemoryMb}');
    buffer.writeln(
      'testStallTimeout:${command.testStallTimeout?.inMilliseconds}',
    );
    buffer.writeln('selectTests:${command.selectTests?.name}');
  }
  buffer.writeln('failFastTests:${configuration.failFastTests}');
  buffer.writeln('globalSelectTests:${configuration.selectTests.name}');
  buffer.writeln('untestedPolicy:${configuration.untestedPolicy.name}');
  final alwaysRun =
      configuration.alwaysRunTests.map((m) => m.normalizedPath).toList()
        ..sort();
  buffer.writeln('alwaysRunTests:${alwaysRun.join(',')}');
  return sha256Hex(buffer.toString());
}

/// Hashes every file below [roots].
///
/// A root that does not exist is recorded as absent. Missing roots keep the
/// digest stable for projects that do not follow the lib/test layout.
String _rootsDigest(SystemInteractions system, List<String> roots) {
  final buffer = StringBuffer();
  for (final root in roots) {
    buffer.writeln('root:$root');
    if (!system.directoryExists(root)) {
      buffer.writeln('absent');
      continue;
    }
    final files = system.listDirectoryContents(root, true, const <RegExp>[]);
    files.sort();
    for (final file in files) {
      buffer.writeln(_normalizedPath(file));
      buffer.writeln(sha256Bytes(system.readFileBytes(file)));
    }
  }
  return sha256Hex(buffer.toString());
}

/// The dependency and test roots [createCacheEnvironment] hashes by default -
/// and the roots whose non-Dart files a scoped environment must keep covering.
const List<String> defaultDependencyRoots = <String>['lib'];
const List<String> defaultTestRoots = <String>['test'];

/// Every non-Dart file below [roots], sorted.
///
/// The import graph lists Dart files only, but fixtures, goldens and templates
/// below the same roots still change test outcomes - the full-tree digest
/// hashed them, so a scoped digest must too.
List<String> nonDartFiles(
  SystemInteractions system,
  Iterable<String> roots, {
  String? projectRoot,
}) {
  final files = <String>[];
  for (final root in _resolveRoots(roots.toList(), projectRoot)) {
    if (!system.directoryExists(root)) {
      continue;
    }
    for (final file in system.listDirectoryContents(
      root,
      true,
      const <RegExp>[],
    )) {
      if (!file.endsWith('.dart')) {
        files.add(file);
      }
    }
  }
  files.sort();
  return files;
}

/// Hashes the contents of [files] that exist.
///
/// A file that does not exist is recorded as absent, so creating it later
/// changes the digest. Missing files keep the digest stable for projects
/// without a lockfile or a test configuration.
String _filesDigest(SystemInteractions system, List<String> files) {
  final buffer = StringBuffer();
  for (final file in files) {
    buffer.writeln('file:${_normalizedPath(file)}');
    if (!system.fileExists(file)) {
      buffer.writeln('absent');
      continue;
    }
    buffer.writeln(sha256Bytes(system.readFileBytes(file)));
  }
  return sha256Hex(buffer.toString());
}

/// Builds the [CacheEnvironment] of a run.
///
/// The dependency and test digests are conservative fallbacks for a real
/// dependency graph: every file below [dependencyRoots] and [testRoots] is
/// hashed, so a change to any imported library or test invalidates the
/// affected cache entries.
///
/// [environmentFiles] are hashed on top of the roots: the resolved
/// dependency versions and the test runner configuration change test
/// outcomes without touching a single source file.
CacheEnvironment createCacheEnvironment({
  required SystemInteractions system,
  required Configuration configuration,
  String? coveragePath,
  List<String> dependencyRoots = defaultDependencyRoots,
  List<String> testRoots = defaultTestRoots,
  List<String> environmentFiles = const [
    'pubspec.yaml',
    'pubspec.lock',
    'dart_test.yaml',
    'analysis_options.yaml',
  ],
  String? sdkVersion,
  String? toolVersion,
  String? projectRoot,
}) {
  var coverage = 'none';
  if (coveragePath != null && system.fileExists(coveragePath)) {
    coverage = sha256Bytes(system.readFileBytes(coveragePath));
  }
  final effectiveDependencyRoots = _resolveRoots(dependencyRoots, projectRoot);
  final effectiveTestRoots = _resolveRoots(testRoots, projectRoot);
  final effectiveEnvironmentFiles = _resolveRoots(
    environmentFiles,
    projectRoot,
  );
  return CacheEnvironment(
    commands: _commandDigest(configuration),
    dependencies: _rootsDigest(system, effectiveDependencyRoots),
    tests: _rootsDigest(system, effectiveTestRoots),
    sdkVersion: sdkVersion ?? Platform.version,
    toolVersion: toolVersion ?? mutationTestVersion(),
    coverage: coverage,
    project: _filesDigest(system, effectiveEnvironmentFiles),
  );
}

/// Resolves every relative [roots] entry against [projectRoot]; absolute
/// entries are left alone and a null/`.` projectRoot returns [roots] untouched
/// (the historical CWD-relative behavior).
List<String> _resolveRoots(List<String> roots, String? projectRoot) {
  if (projectRoot == null || projectRoot == '.') return roots;
  return [
    for (final root in roots) _resolveAgainstProjectRoot(root, projectRoot),
  ];
}

/// Joins one relative [path] onto [projectRoot]; absolute paths are left
/// alone. The separator is `/` to match `canonicalPath` and the native file
/// APIs, which accept `/` on every platform.
String _resolveAgainstProjectRoot(String path, String projectRoot) {
  if (path.isEmpty || path.startsWith('/')) return path;
  final base = projectRoot.endsWith('/')
      ? projectRoot.substring(0, projectRoot.length - 1)
      : projectRoot;
  return '$base/$path';
}

/// The content addressed cache key of [mutant] in [file].
String mutantCacheKey({
  required String file,
  required MutatedCode mutant,
  required CacheEnvironment environment,
}) {
  return sha256Hex(
    [
      'mutant-cache-v1',
      _mutantIdentity(file, mutant),
      'environment:${environment.digest}',
    ].join('\n'),
  );
}
