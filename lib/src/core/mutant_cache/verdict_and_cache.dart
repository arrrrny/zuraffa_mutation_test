part of '../mutant_cache.dart';

/// The replayed verdict of a mutant.
class MutantVerdict {
  MutantVerdict(
    this.result, {
    this.killingTest,
    this.killingTestFile,
    this.killingTestDurationMs,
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
    final killingTestFile = json['killingTestFile'];
    final killingTestDurationMs = json['killingTestDurationMs'];
    final elapsedMs = json['elapsedMs'];
    final command = json['command'];
    final group = json['group'];
    return MutantVerdict(
      result,
      killingTest: killingTest is String ? killingTest : null,
      killingTestFile: killingTestFile is String ? killingTestFile : null,
      killingTestDurationMs: killingTestDurationMs is int
          ? killingTestDurationMs
          : null,
      elapsedMs: elapsedMs is int ? elapsedMs : 0,
      command: command is String ? command : null,
      group: group is String ? group : '',
    );
  }

  final TestResult result;
  final String? killingTest;
  final String? killingTestFile;
  final int? killingTestDurationMs;
  final int elapsedMs;
  final String? command;
  final String group;

  Map<String, dynamic> toJson() => {
    'verdict': result.name,
    'killingTest': killingTest,
    'killingTestFile': killingTestFile,
    'killingTestDurationMs': killingTestDurationMs,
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
    return TestReport(
      result,
      command: resolved,
      killingTest: killingTest,
      killingTestFile: killingTestFile,
      killingTestDurationMs: killingTestDurationMs,
    );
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
    try {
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
    } catch (_) {
      // A failed write or rename must not leave the temporary file behind.
      if (temporary.existsSync()) {
        try {
          temporary.deleteSync();
        } on FileSystemException {
          // Cleanup is best-effort: the original error is rethrown below.
        }
      }
      rethrow;
    }
  }
}
