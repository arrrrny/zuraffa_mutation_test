// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/version.dart';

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
  for (final command in configuration.commands) {
    buffer.writeln('command:${command.command}');
    buffer.writeln('arguments:${command.arguments.join(' ')}');
    buffer.writeln(
      'resolved:${command.resolvedArguments(configuration.failFastTests).join(' ')}',
    );
    buffer.writeln('expected:${command.expectedReturnValue}');
    buffer.writeln('timeout:${command.timeout?.inMilliseconds}');
    buffer.writeln('directory:${command.directory}');
    buffer.writeln('group:${command.group}');
    buffer.writeln('retry:${command.retry}');
    buffer.writeln('reporter:${command.reporter}');
    buffer.writeln('failFast:${command.failFast}');
  }
  buffer.writeln('failFastTests:${configuration.failFastTests}');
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
List<String> nonDartFiles(SystemInteractions system, Iterable<String> roots) {
  final files = <String>[];
  for (final root in roots) {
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
  ],
  String? sdkVersion,
  String? toolVersion,
}) {
  var coverage = 'none';
  if (coveragePath != null && system.fileExists(coveragePath)) {
    coverage = sha256Bytes(system.readFileBytes(coveragePath));
  }
  return CacheEnvironment(
    commands: _commandDigest(configuration),
    dependencies: _rootsDigest(system, dependencyRoots),
    tests: _rootsDigest(system, testRoots),
    sdkVersion: sdkVersion ?? Platform.version,
    toolVersion: toolVersion ?? mutationTestVersion(),
    coverage: coverage,
    project: _filesDigest(system, environmentFiles),
  );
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

/// The replayed verdict of a mutant.
class MutantVerdict {
  MutantVerdict(
    this.result, {
    this.killingTest,
    this.elapsedMs = 0,
    this.command,
    this.group = '',
  });

  /// Restores a verdict from its JSON representation.
  factory MutantVerdict.fromJson(Map<String, dynamic> json) {
    final verdict = json['verdict'];
    final result = verdict is String
        ? TestResult.values.firstWhere(
            (value) => value.name == verdict,
            orElse: () => TestResult.Undetected,
          )
        : TestResult.Undetected;
    final killingTest = json['killingTest'];
    final elapsedMs = json['elapsedMs'];
    final command = json['command'];
    final group = json['group'];
    return MutantVerdict(
      result,
      killingTest: killingTest is String ? killingTest : null,
      elapsedMs: elapsedMs is int ? elapsedMs : 0,
      command: command is String ? command : null,
      group: group is String ? group : '',
    );
  }

  final TestResult result;
  final String? killingTest;
  final int elapsedMs;
  final String? command;
  final String group;

  Map<String, dynamic> toJson() => {
    'verdict': result.name,
    'killingTest': killingTest,
    'elapsedMs': elapsedMs,
    'command': command,
    'group': group,
  };

  /// Rebuilds the [TestReport] this verdict was derived from.
  TestReport toTestReport(Configuration configuration) {
    Command? resolved;
    final original = command;
    if (original != null) {
      for (final candidate in configuration.commands) {
        if (candidate.original == original) {
          resolved = candidate;
          break;
        }
      }
      if (resolved == null) {
        final parts = original.split(' ');
        resolved = Command(
          original,
          parts.first,
          parts.length > 1 ? parts.sublist(1) : [],
        )..group = group;
      }
    }
    return TestReport(result, command: resolved, killingTest: killingTest);
  }
}

/// A directory backed, content addressed cache of mutant verdicts.
///
/// Every entry is one JSON document named after its key. Entries are written
/// to a unique temporary file and renamed into place, so a reader never sees a
/// partial entry and concurrent workers cannot corrupt each other.
class MutationCache {
  MutationCache(this.directory, {this.readOnly = false});

  /// The cache directory.
  final String directory;

  /// A read only cache never writes entries.
  final bool readOnly;

  /// The number of replayed entries.
  int hits = 0;

  /// The number of keys that were not in the cache.
  int misses = 0;

  int _sequence = 0;

  String _pathFor(String key) {
    final root = directory.endsWith('/')
        ? directory.substring(0, directory.length - 1)
        : directory;
    return '$root/$key.json';
  }

  /// Returns the stored verdict for [key], or null on a miss or a corrupt
  /// entry.
  MutantVerdict? lookup(String key) {
    final file = File(_pathFor(key));
    if (!file.existsSync()) {
      misses += 1;
      return null;
    }
    try {
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map<String, dynamic> ||
          decoded['version'] != 1 ||
          decoded['key'] != key ||
          !TestResult.values.any((value) => value.name == decoded['verdict'])) {
        misses += 1;
        return null;
      }
      hits += 1;
      return MutantVerdict.fromJson(decoded);
    } catch (_) {
      misses += 1;
      return null;
    }
  }

  /// Stores [verdict] under [key] with an atomic write (temporary file plus
  /// rename).
  void store(String key, MutantVerdict verdict) {
    if (readOnly) {
      return;
    }
    final target = File(_pathFor(key));
    target.parent.createSync(recursive: true);
    final temporary = File('${target.path}.$pid.${_sequence++}.tmp');
    temporary.writeAsStringSync(
      jsonEncode({'version': 1, 'key': key, ...verdict.toJson()}),
      flush: true,
    );
    try {
      temporary.renameSync(target.path);
    } on FileSystemException {
      // Windows cannot rename over an existing file. The entry is content
      // addressed, so replacing it is idempotent.
      if (target.existsSync()) {
        target.deleteSync();
      }
      temporary.renameSync(target.path);
    }
  }
}

/// One completed mutant in the checkpoint journal.
class ResumeEntry {
  ResumeEntry({
    required this.id,
    required this.file,
    required this.fileHash,
    required this.environment,
    required this.verdict,
  });

  /// Restores an entry from a decoded NDJSON line, or null if the line is not
  /// a complete entry (a crash can leave a partial last line).
  static ResumeEntry? tryParse(String line) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      final id = decoded['id'];
      final file = decoded['file'];
      final fileHash = decoded['fileHash'];
      final environment = decoded['environment'];
      final verdict = decoded['verdict'];
      if (id is! String ||
          file is! String ||
          fileHash is! String ||
          environment is! String ||
          verdict is! Map<String, dynamic>) {
        return null;
      }
      return ResumeEntry(
        id: id,
        file: file,
        fileHash: fileHash,
        environment: environment,
        verdict: MutantVerdict.fromJson(verdict),
      );
    } catch (_) {
      return null;
    }
  }

  final String id;
  final String file;
  final String fileHash;
  final String environment;
  final MutantVerdict verdict;

  Map<String, dynamic> toJson() => {
    'id': id,
    'file': file,
    'fileHash': fileHash,
    'environment': environment,
    'verdict': verdict.toJson(),
  };
}

/// The append only NDJSON checkpoint journal of a sweep.
///
/// Every completed mutant is written and flushed immediately, so an
/// interrupted run loses at most the mutant that was in flight.
class ResumeJournal {
  ResumeJournal._(this.path, this._handle);

  /// Opens (or creates) the journal at [path] for appending.
  factory ResumeJournal.open(String path) {
    final file = File(path);
    file.parent.createSync(recursive: true);
    return ResumeJournal._(path, file.openSync(mode: FileMode.append));
  }

  /// Reads the completed mutants of a journal.
  ///
  /// Blank lines, partial trailing lines and malformed records are ignored;
  /// the last record of an id wins.
  static Map<String, ResumeEntry> readEntries(String path) {
    final entries = <String, ResumeEntry>{};
    final file = File(path);
    if (!file.existsSync()) {
      return entries;
    }
    for (final line in file.readAsLinesSync()) {
      if (line.trim().isEmpty) {
        continue;
      }
      final entry = ResumeEntry.tryParse(line);
      if (entry != null) {
        entries[entry.id] = entry;
      }
    }
    return entries;
  }

  /// The journal file.
  final String path;

  final RandomAccessFile _handle;

  /// The number of mutants skipped because the journal had them.
  int skipped = 0;

  /// Appends one completed mutant and flushes it to disk.
  void append(ResumeEntry entry) {
    _handle.writeStringSync('${jsonEncode(entry.toJson())}\n');
    _handle.flushSync();
  }

  /// Closes the journal file.
  void close() {
    _handle.closeSync();
  }
}

/// The outcome of a cache or journal lookup.
class MutantReplay {
  MutantReplay(this.verdict, {required this.fromResume});

  final MutantVerdict verdict;

  /// Whether the verdict came from the checkpoint journal (already replayed
  /// once) instead of the cache.
  final bool fromResume;
}

/// Ties the cache and the checkpoint journal to one configuration.
class MutantSession {
  MutantSession({
    this.cache,
    this.journal,
    Map<String, ResumeEntry> resumed = const {},
    required this.environment,
    this.environmentFor,
  }) : resumed = Map.of(resumed);

  final MutationCache? cache;
  final ResumeJournal? journal;
  final Map<String, ResumeEntry> resumed;

  /// The environment of the whole run - the fallback for every file.
  final CacheEnvironment environment;

  /// Resolves the environment of a mutated file, so edits to files outside
  /// its proven closure keep the cached verdicts. Null = [environment] for
  /// every file.
  final CacheEnvironment Function(String file)? environmentFor;

  CacheEnvironment _environmentFor(String file) =>
      environmentFor?.call(file) ?? environment;

  /// Looks up the verdict of [mutant] in [file].
  ///
  /// A journal entry is only replayed when the source file and the
  /// environment are unchanged; a cache entry is keyed by the environment
  /// already.
  MutantReplay? lookup({
    required String file,
    required String sourceHash,
    required MutatedCode mutant,
  }) {
    final environment = _environmentFor(file);
    final entry = resumed[mutantId(file: file, mutant: mutant)];
    if (entry != null &&
        entry.fileHash == sourceHash &&
        entry.environment == environment.digest) {
      journal?.skipped = (journal?.skipped ?? 0) + 1;
      return MutantReplay(entry.verdict, fromResume: true);
    }
    final cached = cache?.lookup(
      mutantCacheKey(file: file, mutant: mutant, environment: environment),
    );
    if (cached != null) {
      return MutantReplay(cached, fromResume: false);
    }
    return null;
  }

  /// Records the [verdict] of a completed mutant in the journal and the
  /// cache.
  void record({
    required String file,
    required String sourceHash,
    required MutatedCode mutant,
    required MutantVerdict verdict,
  }) {
    final environment = _environmentFor(file);
    journal?.append(
      ResumeEntry(
        id: mutantId(file: file, mutant: mutant),
        file: file,
        fileHash: sourceHash,
        environment: environment.digest,
        verdict: verdict,
      ),
    );
    cache?.store(
      mutantCacheKey(file: file, mutant: mutant, environment: environment),
      verdict,
    );
  }
}
