// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';

/// SystemInteractions serves as abstraction of the interaction with the system. It can
/// be injected to other functions to e.g. write to the file system, while
/// a different class inheriting from this can be used for the unit tests.
class SystemInteractions {
  /// Creates the system interactions.
  ///
  /// [out] is the sink terminal output is written to, defaulting to
  /// [stdout]; tests inject a buffer here to assert what was written.
  SystemInteractions(this.verbose, this.quiet, {StringSink? out})
    : _out = out ?? stdout;

  final StringSink _out;

  /// Creates all directories in [path] that do not exist
  /// and then writes a file named [path] with [text] as its contents.
  void createPathsAndWriteFile(String path, String text) {
    final dir = getDirectory(path);
    if (dir.isNotEmpty) {
      if (!Directory(dir).existsSync()) {
        Directory(dir).createSync(recursive: true);
      }
    }
    writeFile(path, text);
  }

  bool verbose = false;
  bool quiet = false;

  /// Writes a line of [text] to the terminal if verbose is true and quiet false.
  void verboseWriteLine(String text) {
    if (verbose) {
      _write(text, true);
    }
  }

  /// Writes a line of [text] to the terminal if quiet is false.
  void writeLine(String text) {
    _write(text, true);
  }

  /// Writes [text] to the terminal (without appending a new line) if quiet is false.
  void write(String text) {
    _write(text, false);
  }

  void _write(String text, bool line) {
    if (quiet) {
      return;
    }
    if (line) {
      _out.writeln(text);
    } else {
      _out.write(text);
    }
  }

  /// Synchronously checks if a file exists in [path]
  bool fileExists(String path) {
    return File(path).existsSync();
  }

  /// Synchronously checks if a file exists in [path]
  bool directoryExists(String path) {
    return Directory(path).existsSync();
  }

  /// Synchronously lists all files in [path] whose names match the [patterns].
  /// If [recurse] is set to true, then the subdirectories will also be included.
  /// Each file is added at most once and the result is sorted.
  List<String> listDirectoryContents(
    String path,
    bool recurse,
    List<RegExp> patterns,
  ) {
    final files = <String>{};
    final tree = Directory(path).listSync(recursive: recurse);
    for (var f in tree) {
      if (f is Link || f is Directory) {
        continue;
      }
      if (patterns.isNotEmpty) {
        for (var pat in patterns) {
          if (pat.hasMatch(f.path)) {
            files.add(f.path);
            break;
          }
        }
      } else {
        files.add(f.path);
      }
    }
    final result = files.toList();
    result.sort();
    return result;
  }

  /// Synchronously reads the entire file in [path]
  String readFile(String path) {
    return File(path).readAsStringSync();
  }

  /// Synchronously reads the entire file in [path] as bytes.
  ///
  /// Unlike [readFile] this never decodes the content, so it is safe for
  /// binary assets (golden images, fonts, archives) that are not valid UTF-8.
  List<int> readFileBytes(String path) {
    return File(path).readAsBytesSync();
  }

  /// Synchronously writes the entire [text] to a file called [path]
  void writeFile(String path, String text) {
    File(path).writeAsStringSync(text);
  }

  /// Whether the POSIX process table (`ps`) can be read on this host.
  ///
  /// Windows has no POSIX `ps`; tests override this to exercise both
  /// branches on any host.
  bool get supportsPosixProcessTable => !Platform.isWindows;

  /// The combined resident set size, in kibibytes, of [pid] and all of its
  /// descendants, or null when the process table cannot be read.
  int? processTreeRssKb(int pid) {
    if (!supportsPosixProcessTable) {
      // Windows has no POSIX ps: the memory watchdog stays inert instead of
      // spawning a failing process on every poll tick.
      return null;
    }
    final lines = _runPs(['-ax', '-o', 'pid=,ppid=,rss=']);
    if (lines.isEmpty) {
      return null;
    }
    final table = parseProcessTable(lines);
    if (table.isEmpty) {
      return null;
    }
    final children = <int, List<int>>{};
    for (final entry in table.entries) {
      children.putIfAbsent(entry.value.ppid, () => <int>[]).add(entry.key);
    }
    var total = 0;
    final seen = <int>{};
    final queue = <int>[pid];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      if (!seen.add(current)) {
        continue;
      }
      total += table[current]?.rssKb ?? 0;
      queue.addAll(children[current] ?? const <int>[]);
    }
    return total;
  }

  /// Kills the process [pid] together with all of its descendant processes.
  ///
  /// On POSIX the descendant tree is captured before any signal is sent,
  /// because descendants are reparented once their parent dies. Every
  /// process in the tree receives SIGTERM and the wait is cut short as soon
  /// as the tree is gone; processes still alive after [grace] receive
  /// SIGKILL. Each target is identified by its start time, so a pid the os
  /// recycled for an unrelated process is never killed. On Windows the tree
  /// is killed with `taskkill /T /F`.
  Future<void> killProcessTree(
    int pid, {
    Duration grace = const Duration(seconds: 3),
  }) async {
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
      } on ProcessException {
        // the process tree is already gone
      }
      return;
    }
    final snapshot = _processSnapshot(pid);
    final targets = <int>[...snapshot.descendants, pid];
    // The start time identifies a process beyond its pid: once a target
    // exits its pid may be reused by an unrelated process, and only the
    // start time tells the two apart.
    final identities = snapshot.identities;
    for (final target in targets) {
      _sendSignal(target, ProcessSignal.sigterm);
    }
    final deadline = DateTime.now().add(grace);
    var survivors = _survivors(targets, identities);
    while (survivors.isNotEmpty && DateTime.now().isBefore(deadline)) {
      final remaining = deadline.difference(DateTime.now());
      await Future<void>.delayed(
        remaining < _killPollInterval ? remaining : _killPollInterval,
      );
      survivors = _survivors(targets, identities);
    }
    for (final survivor in survivors) {
      _sendSignal(survivor, ProcessSignal.sigkill);
    }
  }
}

/// How often [SystemInteractions.killProcessTree] re-checks the tree while
/// waiting for SIGTERM to take effect.
const _killPollInterval = Duration(milliseconds: 100);

/// The pids of [targets] that are still the same process as when [captured]
/// was read: a pid with a different start time was recycled and is skipped.
List<int> _survivors(List<int> targets, Map<int, String> captured) {
  final alive = _processIdentities();
  return targets.where((target) {
    final identity = captured[target];
    if (identity == null) {
      // No identity could be captured for this pid; fall back to liveness.
      return alive.containsKey(target);
    }
    return alive[target] == identity;
  }).toList();
}

/// Parses `ps -o pid=,lstart=` output into a map from pid to start time.
///
/// The start time is a process's identity: a recycled pid belongs to a
/// different process and therefore carries a different start time.
Map<int, String> parseProcessIdentities(List<String> lines) {
  final identities = <int, String>{};
  for (final line in lines) {
    final match = _pidAndStartTime.firstMatch(line.trim());
    if (match == null) {
      continue;
    }
    final pid = int.tryParse(match.group(1)!);
    if (pid != null) {
      identities[pid] = match.group(2)!.trim();
    }
  }
  return identities;
}

final _pidAndStartTime = RegExp(r'^(\d+)\s+(.*)$');

/// One `ps -o pid=,ppid=,lstart=` line: pid, parent pid, start time.
final _pidParentAndStartTime = RegExp(r'^(\d+)\s+(\d+)\s+(.*)$');

/// The whitespace separator of `ps` columns.
final _whitespace = RegExp(r'\s+');

/// Parses `ps -o pid=,ppid=,rss=` output into pid to parent and resident
/// size (kibibytes). Malformed lines are skipped.
Map<int, ({int ppid, int rssKb})> parseProcessTable(List<String> lines) {
  final table = <int, ({int ppid, int rssKb})>{};
  for (final line in lines) {
    final parts = line.trim().split(_whitespace);
    if (parts.length != 3) {
      continue;
    }
    final pid = int.tryParse(parts[0]);
    final ppid = int.tryParse(parts[1]);
    final rssKb = int.tryParse(parts[2]);
    if (pid == null || ppid == null || rssKb == null) {
      continue;
    }
    table[pid] = (ppid: ppid, rssKb: rssKb);
  }
  return table;
}

/// The descendants of [pid] and every process identity, both parsed from the
/// SAME `ps -o pid=,ppid=,lstart=` snapshot.
///
/// Reading the tree and the identities together removes the race window of
/// two separate snapshots: a process spawned between them used to be killed
/// without an identity (or identified without being killed).
({List<int> descendants, Map<int, String> identities}) parseProcessSnapshot(
  int pid,
  List<String> lines,
) {
  final children = <int, List<int>>{};
  final identities = <int, String>{};
  for (final line in lines) {
    final match = _pidParentAndStartTime.firstMatch(line.trim());
    if (match == null) {
      continue;
    }
    final processPid = int.tryParse(match.group(1)!);
    final parentPid = int.tryParse(match.group(2)!);
    final startTime = match.group(3)!.trim();
    if (processPid == null || parentPid == null || startTime.isEmpty) {
      continue;
    }
    children.putIfAbsent(parentPid, () => <int>[]).add(processPid);
    identities[processPid] = startTime;
  }
  final descendants = <int>[];
  final queue = <int>[pid];
  while (queue.isNotEmpty) {
    final current = queue.removeLast();
    for (final child in children[current] ?? const <int>[]) {
      if (!descendants.contains(child)) {
        descendants.add(child);
        queue.add(child);
      }
    }
  }
  return (descendants: descendants, identities: identities);
}

Map<int, String> _processIdentities() =>
    parseProcessIdentities(_runPs(['-ax', '-o', 'pid=,lstart=']));

/// Captures the descendants of [pid] and every process identity from one
/// `ps` snapshot.
({List<int> descendants, Map<int, String> identities}) _processSnapshot(
  int pid,
) => parseProcessSnapshot(pid, _runPs(['-ax', '-o', 'pid=,ppid=,lstart=']));

/// Sends [signal] to [pid], ignoring an already terminated process.
void _sendSignal(int pid, ProcessSignal signal) {
  try {
    Process.killPid(pid, signal);
  } on ProcessException {
    // the process is already gone
  }
}

/// Runs `ps` with [arguments] and returns its output lines, empty when the
/// process table cannot be read.
List<String> _runPs(List<String> arguments) {
  try {
    final result = Process.runSync('ps', arguments);
    if (result.exitCode != 0) {
      return const [];
    }
    return (result.stdout as String).split('\n');
  } on ProcessException {
    return const [];
  }
}
