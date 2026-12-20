// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

/// A single test target recorded in the per-test coverage index.
///
/// Test paths are relative to the project root, the same frame the import
/// graph uses, so a target can be handed to any test command of the
/// configuration.
class TestTarget {
  /// The path of the test file.
  final String path;

  /// The baseline execution duration in milliseconds.
  double durationMs;

  /// How many mutants this target has killed so far (for this file/line).
  int kills;

  TestTarget(this.path, {this.durationMs = 0.0, this.kills = 0});

  Map<String, dynamic> toJson() => <String, dynamic>{
    'path': path,
    'durationMs': durationMs,
    'kills': kills,
  };

  TestTarget.fromJson(Map<String, dynamic> json)
    : path = json['path'] as String,
      durationMs = (json['durationMs'] as num).toDouble(),
      kills = json['kills'] as int;
}

/// The per-test coverage index: maps `(sourceFile, line)` to the test
/// targets that execute that line, with baseline durations and kill
/// history for adaptive fastest-killer-first ordering.
///
/// Loadable from a JSON artifact (`--per-test-coverage`) and collectable
/// during a run: every kill is recorded against the killing test file and
/// the updated index can be written back (`--write-per-test-coverage`).
/// When a line has no recorded targets, callers fail closed and run the
/// file-level suite instead (never falsely skip).
class PerTestCoverageIndex {
  final Map<String, Map<int, List<TestTarget>>> _files = {};

  /// The lines that have recorded targets for [file].
  Iterable<int> linesOf(String file) => _files[file]?.keys ?? const [];

  /// True when nothing has been recorded yet.
  bool get isEmpty => _files.isEmpty;

  /// True if there is per-test data recorded for [file] at [line].
  bool hasTargetsFor(String file, int line) {
    return _files[file]?[line]?.isNotEmpty ?? false;
  }

  /// The recorded targets for [file] at [line] (unsorted).
  List<TestTarget> targetsFor(String file, int line) {
    return List.unmodifiable(_files[file]?[line] ?? const <TestTarget>[]);
  }

  /// Records that [testPath] executes [file] at [line], with its baseline
  /// [durationMs]. An empty [testPath] is ignored.
  void record(String file, int line, String testPath, double durationMs) {
    if (testPath.isEmpty) {
      return;
    }
    _targetsFor(file, line, testPath).durationMs = durationMs;
  }

  /// Records a kill by [testPath] for mutants on [file] at [line]. When
  /// [durationMs] - the killing test's own duration - is given, it is
  /// averaged into the target's duration; an unknown duration leaves it
  /// unchanged so the ranking is never driven by a foreign measurement.
  /// An empty [testPath] is ignored.
  void recordKill(
    String file,
    int line,
    String testPath, [
    double? durationMs,
  ]) {
    if (testPath.isEmpty) {
      return;
    }
    final target = _targetsFor(file, line, testPath);
    target.kills += 1;
    if (durationMs != null) {
      target.durationMs = target.durationMs > 0
          ? (target.durationMs + durationMs) / 2
          : durationMs;
    }
  }

  TestTarget _targetsFor(String file, int line, String testPath) {
    final byLine = _files.putIfAbsent(file, () => <int, List<TestTarget>>{});
    final targets = byLine.putIfAbsent(line, () => <TestTarget>[]);
    for (final t in targets) {
      if (t.path == testPath) {
        return t;
      }
    }
    final created = TestTarget(testPath);
    targets.add(created);
    return created;
  }

  /// The candidate targets for [file] at [line], ordered adaptively:
  /// past killers first (kills descending), then by ascending duration,
  /// then by path so the order is deterministic for identical inputs.
  List<String> orderedTargets(String file, int line) {
    final targets = _files[file]?[line];
    if (targets == null) {
      return const [];
    }
    final sorted = List.of(targets);
    sorted.sort((a, b) {
      if (a.kills != b.kills) {
        return b.kills.compareTo(a.kills);
      }
      if (a.durationMs != b.durationMs) {
        return a.durationMs.compareTo(b.durationMs);
      }
      return a.path.compareTo(b.path);
    });
    return [for (final t in sorted) t.path];
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    for (final entry in _files.entries)
      entry.key: {
        for (final lineEntry in entry.value.entries)
          lineEntry.key.toString(): [
            for (final t in lineEntry.value) t.toJson(),
          ],
      },
  };

  PerTestCoverageIndex();

  PerTestCoverageIndex.fromJson(Map<String, dynamic> json) {
    for (final fileEntry in json.entries) {
      final byLine = _files.putIfAbsent(
        fileEntry.key,
        () => <int, List<TestTarget>>{},
      );
      for (final lineEntry in (fileEntry.value as Map).entries) {
        final line = int.parse(lineEntry.key as String);
        byLine[line] = [
          for (final t in (lineEntry.value as List))
            TestTarget.fromJson(Map<String, dynamic>.from(t as Map)),
        ];
      }
    }
  }
}
