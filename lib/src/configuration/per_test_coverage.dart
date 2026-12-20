// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

/// A single test target recorded in the per-test coverage index.
class TestTarget {
  /// The path of the test file.
  final String path;

  /// The baseline execution duration in milliseconds.
  double durationMs;

  /// How many mutants this target has killed so far (for this file/region).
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
/// Loadable from an artifact (JSON) or collectable during a baseline pass.
/// When a line has no recorded targets, callers must fail closed and run
/// the file-level suite instead (never falsely skip).
class PerTestCoverageIndex {
  final Map<String, Map<int, List<TestTarget>>> _files = {};

  /// True if there is per-test data recorded for [file] at [line].
  bool hasTargetsFor(String file, int line) {
    return _files[file]?[line]?.isNotEmpty ?? false;
  }

  /// The recorded targets for [file] at [line] (unsorted).
  List<TestTarget> targetsFor(String file, int line) {
    return List.unmodifiable(_files[file]?[line] ?? const <TestTarget>[]);
  }

  /// Records that [testPath] executes [file] at [line], with its baseline
  /// [durationMs].
  void record(String file, int line, String testPath, double durationMs) {
    final byLine = _files.putIfAbsent(file, () => <int, List<TestTarget>>{});
    final targets = byLine.putIfAbsent(line, () => <TestTarget>[]);
    for (final t in targets) {
      if (t.path == testPath) {
        t.durationMs = durationMs;
        return;
      }
    }
    targets.add(TestTarget(testPath, durationMs: durationMs));
  }

  /// Records a kill by [testPath] for mutants on [file] at [line] and
  /// updates its rolling average duration.
  void recordKill(String file, int line, String testPath, double durationMs) {
    final byLine = _files.putIfAbsent(file, () => <int, List<TestTarget>>{});
    final targets = byLine.putIfAbsent(line, () => <TestTarget>[]);
    for (final t in targets) {
      if (t.path == testPath) {
        t.kills += 1;
        if (t.durationMs > 0) {
          t.durationMs = (t.durationMs + durationMs) / 2;
        } else {
          t.durationMs = durationMs;
        }
        return;
      }
    }
    targets.add(TestTarget(testPath, durationMs: durationMs, kills: 1));
  }

  /// The candidate targets for [file] at [line], ordered adaptively:
  /// past killers first (kills descending), then non-killers by ascending
  /// baseline duration.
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
      return a.durationMs.compareTo(b.durationMs);
    });
    return [for (final t in sorted) t.path];
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        for (final entry in _files.entries)
          entry.key: {
            for (final lineEntry in entry.value.entries)
              lineEntry.key.toString(): [
                for (final t in lineEntry.value) t.toJson()
              ]
          }
      };

  PerTestCoverageIndex();

  PerTestCoverageIndex.fromJson(Map<String, dynamic> json) {
    for (final fileEntry in json.entries) {
      final byLine =
          _files.putIfAbsent(fileEntry.key, () => <int, List<TestTarget>>{});
      for (final lineEntry in (fileEntry.value as Map).entries) {
        final line = int.parse(lineEntry.key as String);
        byLine[line] = [
          for (final t in (lineEntry.value as List))
            TestTarget.fromJson(Map<String, dynamic>.from(t as Map))
        ];
      }
    }
  }
}
