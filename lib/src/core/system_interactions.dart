// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';
import 'package:mutation_test/src/reports/string_helpers.dart';

/// SystemInteractions serves as abstraction of the interaction with the system. It can
/// be injected to other functions to e.g. write to the file system, while
/// a different class inheriting from this can be used for the unit tests.
class SystemInteractions {
  SystemInteractions(this.verbose, this.quiet);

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
      stdout.writeln(text);
    } else {
      stdout.write(text);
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
      String path, bool recurse, List<RegExp> patterns) {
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

  /// Synchronously writes the entire [text] to a file called [path]
  void writeFile(String path, String text) {
    File(path).writeAsStringSync(text);
  }

  /// Kills the process [pid] together with all of its descendant processes.
  ///
  /// On POSIX the descendant tree is captured before any signal is sent,
  /// because descendants are reparented once their parent dies. Every
  /// process in the tree receives SIGTERM; any process still alive after
  /// [grace] receives SIGKILL. On Windows the tree is killed with
  /// `taskkill /T /F`.
  Future<void> killProcessTree(int pid,
      {Duration grace = const Duration(seconds: 3)}) async {
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', ['/PID', '$pid', '/T', '/F']);
      } on ProcessException {
        // the process tree is already gone
      }
      return;
    }
    final targets = <int>[..._descendantsOf(pid), pid];
    for (final target in targets) {
      _sendSignal(target, ProcessSignal.sigterm);
    }
    await Future<void>.delayed(grace);
    final alive = _runningPids();
    for (final target in targets) {
      if (alive.contains(target)) {
        _sendSignal(target, ProcessSignal.sigkill);
      }
    }
  }
}

/// Sends [signal] to [pid], ignoring an already terminated process.
void _sendSignal(int pid, ProcessSignal signal) {
  try {
    Process.killPid(pid, signal);
  } on ProcessException {
    // the process is already gone
  }
}

/// Returns the pids of all descendants of [pid], empty when [pid] has none
/// or the process table cannot be read.
List<int> _descendantsOf(int pid) {
  final lines = _runPs(['-ax', '-o', 'pid=,ppid=']);
  final children = <int, List<int>>{};
  for (final line in lines) {
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length != 2) {
      continue;
    }
    final child = int.tryParse(parts[0]);
    final parent = int.tryParse(parts[1]);
    if (child == null || parent == null) {
      continue;
    }
    children.putIfAbsent(parent, () => <int>[]).add(child);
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
  return descendants;
}

/// Returns the pids of all currently running processes.
Set<int> _runningPids() {
  return _runPs(['-ax', '-o', 'pid='])
      .map((line) => int.tryParse(line.trim()))
      .whereType<int>()
      .toSet();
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
