// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:convert';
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
    return _sumTreeRssKb(pid, lines);
  }

  /// Asynchronous counterpart of [processTreeRssKb]: never blocks the isolate
  /// and returns null when the process table cannot be read within its timeout
  /// (a hung `ps`) or when the platform has no POSIX process table.
  Future<int?> processTreeRssKbAsync(int pid) async {
    if (!supportsPosixProcessTable) {
      return null;
    }
    final lines = await _runPsAsync(['-ax', '-o', 'pid=,ppid=,rss=']);
    if (lines == null) {
      return null;
    }
    return _sumTreeRssKb(pid, lines);
  }

  /// Sums the resident set size of [pid] and all of its descendants from one
  /// `ps -ax -o pid=,ppid=,rss=` table, or null when the table is empty or
  /// unparseable. Shared by the synchronous and asynchronous reads so both
  /// compute the same total.
  int? _sumTreeRssKb(int pid, List<String> lines) {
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
  ///
  /// When [isProcessGroupLeader] is true on POSIX, [pid] is the leader of a
  /// process group (the caller spawned it with `setsid` or a
  /// `perl POSIX::setsid` shim, so pid == pgid): the whole group is
  /// terminated with one negative-pgid signal instead of a `ps` snapshot,
  /// which removes the enumeration/reparenting races of issue #142. The
  /// `ps`-based path above remains the fallback when the flag is false, when
  /// the host has no session launcher, and when the platform is Windows.
  Future<void> killProcessTree(
    int pid, {
    Duration grace = const Duration(seconds: 3),
    bool isProcessGroupLeader = false,
  }) async {
    if (Platform.isWindows) {
      try {
        await Process.run('taskkill', [
          '/PID',
          '$pid',
          '/T',
          '/F',
        ]).timeout(const Duration(seconds: 10));
      } on ProcessException {
        // the process tree is already gone
      } on TimeoutException {
        // the tree did not die within the bound: give up on the kill instead
        // of waiting on a hung taskkill
      }
      return;
    }
    if (isProcessGroupLeader) {
      // [pid] is a process-group leader: one signal to the group ends the
      // whole tree atomically. No ps read, so a hung or broken ps cannot
      // stall or blind the kill.
      await _killProcessGroup(pid, grace);
      return;
    }
    final snapshot = await _processSnapshotAsync(pid);
    if (snapshot == null) {
      // The process table could not be read in time (ps hung): we cannot
      // enumerate the tree, but the sweep must never freeze on a stuck `ps`
      // (issue #99) — kill the direct child and return.
      _sendSignal(pid, ProcessSignal.sigkill);
      return;
    }
    final targets = <int>[...snapshot.descendants, pid];
    // The start time identifies a process beyond its pid: once a target
    // exits its pid may be reused by an unrelated process, and only the
    // start time tells the two apart.
    final identities = snapshot.identities;
    for (final target in targets) {
      _sendSignal(target, ProcessSignal.sigterm);
    }
    final deadline = DateTime.now().add(grace);
    var survivors = await _survivorsAsync(targets, identities);
    if (survivors == null) {
      // The process table went unreadable on the first check: escalate what
      // we know and return instead of leaving the tree unreaped.
      for (final target in targets) {
        _sendSignal(target, ProcessSignal.sigkill);
      }
      return;
    }
    while (survivors != null &&
        survivors.isNotEmpty &&
        DateTime.now().isBefore(deadline)) {
      final remaining = deadline.difference(DateTime.now());
      await Future<void>.delayed(
        remaining < _killPollInterval ? remaining : _killPollInterval,
      );
      final next = await _survivorsAsync(targets, identities);
      if (next == null) {
        // The process table went unreadable mid-kill: escalate what we know
        // and stop polling instead of blocking on a stuck `ps`.
        for (final target in targets) {
          _sendSignal(target, ProcessSignal.sigkill);
        }
        return;
      }
      survivors = next;
    }
    if (survivors != null) {
      for (final survivor in survivors) {
        _sendSignal(survivor, ProcessSignal.sigkill);
      }
    }
  }
}

/// How often [SystemInteractions.killProcessTree] re-checks the tree while
/// waiting for SIGTERM to take effect.
const _killPollInterval = Duration(milliseconds: 100);

/// The pids of [targets] that are still the same process as when [captured]
/// was read, using an already-read [alive] map: a pid with a different start
/// time was recycled and is skipped.
List<int> _survivors(
  List<int> targets,
  Map<int, String> captured,
  Map<int, String> alive,
) {
  return targets.where((target) {
    final identity = captured[target];
    if (identity == null) {
      // No identity could be captured for this pid; fall back to liveness.
      return alive.containsKey(target);
    }
    return alive[target] == identity;
  }).toList();
}

/// Reads the process table and returns the targets still alive, or null when
/// `ps` could not be read in time — the caller must not block on that, or a
/// hung `ps` would freeze the sweep (issue #99).
Future<List<int>?> _survivorsAsync(
  List<int> targets,
  Map<int, String> captured,
) async {
  final alive = await _processIdentitiesAsync();
  if (alive == null) {
    return null;
  }
  return _survivors(targets, captured, alive);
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
  final visited = <int>{pid};
  final queue = <int>[pid];
  while (queue.isNotEmpty) {
    final current = queue.removeLast();
    for (final child in children[current] ?? const <int>[]) {
      if (visited.add(child)) {
        descendants.add(child);
        queue.add(child);
      }
    }
  }
  return (descendants: descendants, identities: identities);
}

/// Reads every process identity, or null when `ps` could not be read in time
/// (the caller must not block on that, or a hung `ps` would freeze the sweep).
Future<Map<int, String>?> _processIdentitiesAsync() async {
  final lines = await _runPsAsync(['-ax', '-o', 'pid=,lstart=']);
  if (lines == null) {
    return null;
  }
  return parseProcessIdentities(lines);
}

/// Captures the descendants of [pid] and every process identity from one
/// `ps` snapshot, or null when the table could not be read in time.
Future<({List<int> descendants, Map<int, String> identities})?>
_processSnapshotAsync(int pid) async {
  final lines = await _runPsAsync(['-ax', '-o', 'pid=,ppid=,lstart=']);
  if (lines == null) {
    return null;
  }
  return parseProcessSnapshot(pid, lines);
}

/// Sends [signal] to [pid], ignoring an already terminated process.
void _sendSignal(int pid, ProcessSignal signal) {
  try {
    Process.killPid(pid, signal);
  } on ProcessException {
    // the process is already gone
  }
}

/// How long [_killProcessGroup] waits between probes while a freshly spawned
/// leader has not called setsid() yet (a kill racing the spawn, issue #128).
const _groupProbeInterval = Duration(milliseconds: 10);

/// Terminates the process group [pgid] (the group led by [pid], so pid == pgid
/// for a leader spawned with `setsid`/`perl POSIX::setsid`).
///
/// One negative-pgid signal ends the whole tree atomically: no process-table
/// snapshot, no enumeration, and no window where a reparented grandchild
/// escapes (issue #142). SIGTERM goes to the group, the wait polls the group
/// with `kill -0` until it is gone or [grace] expires, then SIGKILL escalates
/// anything that ignored SIGTERM. Returns once the group is gone or escalated.
///
/// A kill racing the spawn (issue #128) can land before the session launcher
/// has called setsid(): the group then does not exist yet although the leader
/// pid is alive. That window is polled until the group appears, the leader is
/// gone, or [grace] expires; only a group with neither a living leader nor a
/// member is treated as already terminated.
Future<void> _killProcessGroup(int pgid, Duration grace) async {
  final deadline = DateTime.now().add(grace);
  var signaled = _signalProcessGroup(pgid, ProcessSignal.sigterm);
  while (!signaled) {
    if (!_processAlive(pgid)) {
      // The leader has exited; a group it created can still hold its children
      // (a reparented grandchild stays in the group — U15), so retry once
      // before treating the tree as already reaped.
      await Future<void>.delayed(_groupProbeInterval);
      if (!_signalProcessGroup(pgid, ProcessSignal.sigterm)) {
        return;
      }
      break;
    }
    if (!DateTime.now().isBefore(deadline)) {
      // No group materialized within the grace: kill the leader directly so
      // the abort can never leave it running.
      _sendSignal(pgid, ProcessSignal.sigkill);
      return;
    }
    await Future<void>.delayed(_groupProbeInterval);
    signaled = _signalProcessGroup(pgid, ProcessSignal.sigterm);
  }
  while (DateTime.now().isBefore(deadline)) {
    if (!await _groupAlive(pgid)) {
      return;
    }
    final remaining = deadline.difference(DateTime.now());
    await Future<void>.delayed(
      remaining < _killPollInterval ? remaining : _killPollInterval,
    );
  }
  _signalProcessGroup(pgid, ProcessSignal.sigkill);
}

/// Sends [signal] to the process group [pgid], returning false when the group
/// does not exist (ESRCH).
bool _signalProcessGroup(int pgid, ProcessSignal signal) {
  try {
    return Process.killPid(-pgid, signal);
  } on ProcessException {
    return false;
  }
}

/// Whether [pid] still exists, probed with `kill -0` (no process-table read).
bool _processAlive(int pid) {
  try {
    return Process.runSync('kill', ['-0', '--', '$pid']).exitCode == 0;
  } on ProcessException {
    // A missing kill probe cannot prove the pid gone; keep the bounded wait.
    return true;
  }
}

/// Whether the process group [pgid] still has a member, probed with
/// `kill -0 -- -pgid`: no `ps`, no enumeration, and the group id outlives any
/// single member, so a reparented grandchild still counts (issue #142).
///
/// A missing or wedged `kill` probe reports the group as alive so the caller
/// escalates to SIGKILL within the grace rather than polling forever — the
/// kill stays bounded either way.
Future<bool> _groupAlive(int pgid) async {
  try {
    final result = await Process.run('kill', [
      '-0',
      '--',
      '-$pgid',
    ]).timeout(const Duration(seconds: 2));
    return result.exitCode == 0;
  } on ProcessException {
    return true;
  } on TimeoutException {
    return true;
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

/// How long a single `ps` read may take before the kill gives up on reading
/// the process table and falls back to killing what it already knows (issue
/// #99): a hung `ps` must never block the isolate and freeze the sweep.
const _psReadTimeout = Duration(seconds: 3);

/// Runs `ps` with [arguments] asynchronously and returns its output lines, or
/// null when the process table could not be read within [timeout] (ps hung or
/// failed).
///
/// The synchronous [Process.runSync] used by [_runPs] blocks the isolate; if
/// `ps` hung, that froze the whole sweep at 0 CPU (issue #99). This variant
/// never blocks and always returns within [timeout], killing a stuck `ps`.
Future<List<String>?> _runPsAsync(
  List<String> arguments, {
  Duration timeout = _psReadTimeout,
}) async {
  final Process process;
  try {
    process = await Process.start('ps', arguments);
  } on ProcessException {
    return null;
  }
  // Drain stderr immediately: a ps that writes a lot to stderr must not fill
  // the pipe and block while the stdout read is pending.
  unawaited(process.stderr.drain<void>().catchError((Object _) {}));
  final output = process.stdout
      .transform(Utf8Decoder(allowMalformed: true))
      .toList()
      .then((parts) => parts.join());
  final both = Future.wait<Object?>([output, process.exitCode])
      .catchError((Object _) => <Object?>[null, -1]);
  try {
    final values = await both.timeout(timeout);
    final text = values[0];
    final code = values[1];
    if (text is String && code is int && code == 0) {
      return text.split('\n');
    }
    return null;
  } catch (_) {
    _killQuietly(process);
    return null;
  }
}

void _killQuietly(Process process) {
  try {
    process.kill(ProcessSignal.sigkill);
  } on Exception {
    // already gone
  }
}
