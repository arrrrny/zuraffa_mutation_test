// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'dart:io';

void main() {
  test('Create and read a file', () {
    final writer = SystemInteractions(true, true);
    const path = 'build/moo/out.html';
    const data = 'Somedata';
    writer.createPathsAndWriteFile(path, data);
    expect(File(path).existsSync(), true);
    expect(writer.readFile(path), data);
  });

  test('Read a binary file as bytes', () {
    final dir = Directory.systemTemp.createTempSync('system-interactions-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = p.join(dir.path, 'golden.png');
    final bytes = <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0xFF];
    File(path).writeAsBytesSync(bytes);
    final system = SystemInteractions(false, false);
    expect(system.readFileBytes(path), bytes);
  });

  test('print to terminal - normal', () {
    // more or less a manual test to check if output is visible and no exception is thrown ...
    final writer = SystemInteractions(false, false);
    writer.write('write normal -');
    writer.writeLine('writeLine');
    writer.verboseWriteLine('verboseWriteLine');
  });

  test('print to terminal - quiet', () {
    // more or less a manual test to check if output is visible and no exception is thrown ...
    final writer = SystemInteractions(true, true);
    writer.write('write normal -');
    writer.writeLine('writeLine');
    writer.verboseWriteLine('verboseWriteLine');
  });

  test('print to terminal - verbose', () {
    // more or less a manual test to check if output is visible and no exception is thrown ...
    final writer = SystemInteractions(true, false);
    writer.write('write normal -');
    writer.writeLine('writeLine');
    writer.verboseWriteLine('verboseWriteLine');
  });

  const dir = 'example';
  const dir1 = 'example/data';
  const dir2 = 'example/doesnotexist';

  test('directory exists', () {
    final sys = SystemInteractions(true, false);
    expect(sys.directoryExists(dir1), true);
    expect(sys.directoryExists(dir2), false);
  });

  test('file exists', () {
    final sys = SystemInteractions(true, false);
    expect(sys.fileExists('$dir1/source4.dart'), true);
    expect(sys.fileExists('$dir2/source4.dart'), false);
  });

  test('list directory', () {
    final sys = SystemInteractions(true, false);
    final list = sys.listDirectoryContents(dir, false, []);
    expect(list.length, 15);
  });

  test('list directory with pattern', () {
    final sys = SystemInteractions(true, false);
    final list = sys.listDirectoryContents(dir, false, [RegExp(r'.*\.dart$')]);
    expect(list.length, 3);
  });

  test('list directory recursive with pattern', () {
    final sys = SystemInteractions(true, false);
    final list = sys.listDirectoryContents(dir, true, [RegExp(r'.*\.dart$')]);
    expect(list.length, 6);
  });

  group('killProcessTree', () {
    test(
      'U12: terminates descendants and escalates to SIGKILL when SIGTERM is ignored',
      () async {
        final dir = Directory.systemTemp.createTempSync('zmt-killtree-');
        addTearDown(() {
          final leftover = _readPidFile('${dir.path}/gc.pid');
          if (leftover != null && _isAlive(leftover)) {
            Process.killPid(leftover, ProcessSignal.sigkill);
          }
          dir.deleteSync(recursive: true);
        });
        final script = 'trap "" TERM; sleep 600 & echo \$! > gc.pid; wait';
        final process = await Process.start('sh', [
          '-c',
          script,
        ], workingDirectory: dir.path);
        // Give the script time to write the grandchild pid file.
        await _waitFor(
          () => _readPidFile('${dir.path}/gc.pid') != null,
          timeout: const Duration(seconds: 5),
        );
        final shellPid = process.pid;
        final grandchildPid = _readPidFile('${dir.path}/gc.pid')!;
        expect(_isAlive(shellPid), isTrue);
        expect(_isAlive(grandchildPid), isTrue);

        final system = SystemInteractions(false, true);
        await system.killProcessTree(
          shellPid,
          grace: const Duration(seconds: 1),
        );

        final gone = await _waitFor(
          () => !_isAlive(shellPid) && !_isAlive(grandchildPid),
          timeout: const Duration(seconds: 5),
        );
        expect(
          gone,
          isTrue,
          reason: 'the whole tree must die even when SIGTERM is ignored',
        );
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'U12b: terminates a cooperative tree with plain SIGTERM',
      () async {
        final dir = Directory.systemTemp.createTempSync('zmt-killtree-');
        addTearDown(() => dir.deleteSync(recursive: true));
        final process = await Process.start('sh', [
          '-c',
          'sleep 600 & wait',
        ], workingDirectory: dir.path);
        final system = SystemInteractions(false, true);
        await system.killProcessTree(process.pid);
        final gone = await _waitFor(() => !_isAlive(process.pid));
        expect(gone, isTrue);
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'U23: a cooperative tree does not pay the full grace period',
      () async {
        final process = await Process.start('sh', ['-c', 'sleep 600 & wait']);
        addTearDown(() {
          if (_isAlive(process.pid)) {
            Process.killPid(process.pid, ProcessSignal.sigkill);
          }
        });
        final system = SystemInteractions(false, true);
        final watch = Stopwatch()..start();
        await system.killProcessTree(
          process.pid,
          grace: const Duration(seconds: 30),
        );
        watch.stop();
        expect(
          watch.elapsed,
          lessThan(const Duration(seconds: 10)),
          reason: 'the wait must end once the tree is gone, not after grace',
        );
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 60)),
    );
  });

  group('process-group kill (issue #142)', () {
    test(
      'U13: isProcessGroupLeader false keeps the ps path — a hung ps still '
      'kills the direct child, bounded, and leaves the grandchild to the '
      'ps limitation the pgid path fixes',
      () async {
        final dir = Directory.systemTemp.createTempSync('zmt142_u13_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final script = _hangTreeScript(dir);
        final bin = _hangingPsBin();
        addTearDown(() => Directory(bin).deleteSync(recursive: true));
        final driver = _pgidKillDriver();
        final result = await _runDriver(
          driver,
          binDir: bin,
          hangScript: script,
          usePgid: false,
          timeout: const Duration(seconds: 40),
        );
        expect(
          result.code,
          0,
          reason: 'the ps fallback must not freeze: ${result.output}',
        );
        expect(
          result.output,
          contains('shAlive=false'),
          reason: 'the direct child must still be killed by the ps path',
        );
        // Negative control: with the ps path and a hung ps the grandchild
        // survives — the exact limitation the process-group path (U14) fixes.
        // Asserted so the flag cannot silently stop selecting the ps path.
        expect(
          result.output,
          contains('sleepAlive=true'),
          reason:
              'false must keep the ps path, which a hung ps cannot '
              'navigate to the grandchild (issue #142 motivation)',
        );
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'U14: the pgid kill reaps a TERM-ignoring child and grandchild even '
      'when ps hangs',
      () async {
        final dir = Directory.systemTemp.createTempSync('zmt142_u14_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final script = _hangTreeScript(dir);
        final bin = _hangingPsBin();
        addTearDown(() => Directory(bin).deleteSync(recursive: true));
        final driver = _pgidKillDriver();
        final result = await _runDriver(
          driver,
          binDir: bin,
          hangScript: script,
          usePgid: true,
          timeout: const Duration(seconds: 40),
        );
        expect(
          result.code,
          0,
          reason:
              'the pgid kill must reap the whole tree with ps hung: '
              '${result.output}',
        );
        expect(
          result.output,
          contains('shAlive=false'),
          reason: 'the direct child must be reaped',
        );
        expect(
          result.output,
          contains('sleepAlive=false'),
          reason: 'the grandchild must be reaped without needing ps',
        );
        final elapsedMatch = RegExp(r'elapsed=(\d+)').firstMatch(result.output);
        expect(
          elapsedMatch,
          isNotNull,
          reason:
              'driver must print elapsed: '
              '${result.output}',
        );
        expect(
          int.parse(elapsedMatch!.group(1)!),
          lessThan(10),
          reason:
              'the pgid kill must finish within 10s without paying the '
              'ps timeout',
        );
      },
      skip: _pgidOnly,
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'U15: an intermediate parent that exits before the kill does not '
      'orphan its grandchild — it stays in the same process group and is '
      'reaped by the pgid kill',
      () async {
        final dir = Directory.systemTemp.createTempSync('zmt142_u15_');
        // The leader forks the grandchild and exits first; the grandchild is
        // reparented to init but stays in the leader's process group.
        final leader = await _spawnNewSession('sh', [
          '-c',
          'sleep 300 & echo \$! > "\$1/sleep.pid"; exit',
          'sh',
          dir.path,
        ]);
        addTearDown(() {
          // Clean up a red run's leftover group by its pgid (the leader pid).
          if (_isAlive(leader.pid)) {
            Process.runSync('kill', ['-KILL', '--', '-${leader.pid}']);
          }
          if (dir.existsSync()) dir.deleteSync(recursive: true);
        });
        int? sleepPid;
        final spawned = await _waitFor(() {
          final pidFile = File(p.join(dir.path, 'sleep.pid'));
          if (!pidFile.existsSync()) return false;
          final pid = int.tryParse(pidFile.readAsStringSync().trim());
          if (pid != null) sleepPid = pid;
          return pid != null;
        });
        expect(spawned, isTrue, reason: 'the grandchild must be spawned');
        expect(sleepPid, isNotNull, reason: 'the grandchild pid must be read');
        final gc = sleepPid!;
        expect(
          await _waitFor(() => !_isAlive(leader.pid)),
          isTrue,
          reason: 'the leader must exit before the kill',
        );
        await leader.exitCode; // reap the exited leader
        expect(
          _isAlive(gc),
          isTrue,
          reason: 'the reparented grandchild must still be alive pre-kill',
        );
        final system = SystemInteractions(false, false);
        await system.killProcessTree(
          leader.pid,
          grace: const Duration(seconds: 3),
          isProcessGroupLeader: true,
        );
        expect(
          await _waitFor(() => !_isAlive(gc)),
          isTrue,
          reason: 'the reparented grandchild must die with its process group',
        );
        if (_isAlive(gc)) {
          Process.killPid(gc, ProcessSignal.sigkill);
        }
      },
      skip: _pgidOnly,
      timeout: const Timeout(Duration(seconds: 60)),
    );
  });

  group('parseProcessIdentities', () {
    test('U22: maps pids to start times and skips malformed lines', () {
      final identities = parseProcessIdentities([
        '  123 Sun Dec 20 03:44:13 2026',
        '456   Fri Jan  2 00:00:01 2026',
        'not a process line',
        '',
        '789',
      ]);
      expect(identities, {
        123: 'Sun Dec 20 03:44:13 2026',
        456: 'Fri Jan  2 00:00:01 2026',
      });
    });
  });

  group('listDirectoryContents deduplication', () {
    late Directory dedupeDir;
    setUp(() {
      dedupeDir = Directory.systemTemp.createTempSync('zmt-dedupe-');
    });
    tearDown(() => dedupeDir.deleteSync(recursive: true));

    test('a file matching multiple patterns is added only once', () {
      File('${dedupeDir.path}/a.dart').writeAsStringSync('x');
      final sys = SystemInteractions(true, true);
      final list = sys.listDirectoryContents(dedupeDir.path, false, [
        RegExp(r'\.dart$'),
        RegExp(r'a\.dart$'),
      ]);
      expect(list.where((f) => f.endsWith('a.dart')).length, 1);
    });

    test('results are sorted deterministically', () {
      File('${dedupeDir.path}/c.dart').writeAsStringSync('x');
      File('${dedupeDir.path}/a.dart').writeAsStringSync('x');
      File('${dedupeDir.path}/b.dart').writeAsStringSync('x');
      final sys = SystemInteractions(true, true);
      final list = sys.listDirectoryContents(dedupeDir.path, false, [
        RegExp(r'\.dart$'),
      ]);
      final names = list.map((f) => p.basename(f)).toList();
      expect(names, ['a.dart', 'b.dart', 'c.dart']);
    });
  });

  group('process tree memory', () {
    test('U32: parseProcessTable maps parent and rss, skipping bad lines', () {
      final table = parseProcessTable([
        '  123     1  4096',
        '456   123  2048',
        'not a process line',
        '',
        '789',
      ]);
      expect(table[123], (ppid: 1, rssKb: 4096));
      expect(table[456], (ppid: 123, rssKb: 2048));
      expect(table.length, 2);
    });

    test(
      'U33: measures the resident memory of a live process tree',
      () async {
        final process = await Process.start('sh', ['-c', 'sleep 60 & wait']);
        addTearDown(() {
          if (_isAlive(process.pid)) {
            Process.killPid(process.pid, ProcessSignal.sigkill);
          }
        });
        final rss = SystemInteractions(
          false,
          true,
        ).processTreeRssKb(process.pid);
        expect(rss, isNotNull);
        expect(rss! > 0, isTrue);
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test('U34: the Windows guard returns null without invoking ps', () {
      // pid exists on every host: without the guard the POSIX ps call would
      // answer a non-null resident size even under the Windows override.
      final rss = _WindowsSystemInteractions().processTreeRssKb(pid);
      expect(rss, isNull);
    });

    test(
      'U33b: processTreeRssKbAsync measures a live process tree',
      () async {
        final process = await Process.start('sh', ['-c', 'sleep 60 & wait']);
        addTearDown(() {
          if (_isAlive(process.pid)) {
            Process.killPid(process.pid, ProcessSignal.sigkill);
          }
        });
        final rss = await SystemInteractions(
          false,
          true,
        ).processTreeRssKbAsync(process.pid);
        expect(rss, isNotNull);
        expect(rss! > 0, isTrue);
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test('U34b: the async Windows guard returns null without invoking ps', () async {
      // pid exists on every host: without the guard the async POSIX ps call
      // would answer a non-null resident size even under the Windows override.
      final rss = await _WindowsSystemInteractions().processTreeRssKbAsync(pid);
      expect(rss, isNull);
    });
  });

  group('process snapshot', () {
    test('U35: tree and identities come from the same snapshot', () {
      final snapshot = parseProcessSnapshot(100, [
        '100 1 Sun Dec 20 03:44:13 2026',
        '200 100 Sun Dec 20 03:44:13 2026',
        '300 200 Sun Dec 20 03:44:13 2026',
        '400 1 Sun Dec 20 03:44:13 2026',
      ]);
      expect(snapshot.descendants, [200, 300]);
      expect(snapshot.identities, {
        100: 'Sun Dec 20 03:44:13 2026',
        200: 'Sun Dec 20 03:44:13 2026',
        300: 'Sun Dec 20 03:44:13 2026',
        400: 'Sun Dec 20 03:44:13 2026',
      });
    });

    test('U36: malformed snapshot lines are skipped', () {
      final snapshot = parseProcessSnapshot(100, [
        '100 1 Sun Dec 20 03:44:13 2026',
        'not a process line',
        '',
        '200',
        '300 x Sun Dec 20 03:44:13 2026',
      ]);
      expect(snapshot.descendants, isEmpty);
      expect(snapshot.identities.keys, [100]);
    });
  });
}

/// A host that reports Windows: the POSIX process table is unavailable.
class _WindowsSystemInteractions extends SystemInteractions {
  _WindowsSystemInteractions() : super(false, true);

  @override
  bool get supportsPosixProcessTable => false;
}

final _posixOnly = Platform.isWindows ? 'POSIX-only process test' : null;

/// The process-group tests need the host to be able to create a POSIX
/// session leader; without any launcher they cannot run.
final _pgidOnly =
    _posixOnly ??
    (_sessionLauncher() == null
        ? 'POSIX session launcher (setsid/perl) unavailable'
        : null);

bool _onPath(String name) {
  final path = Platform.environment['PATH'] ?? '';
  for (final directory in path.split(':')) {
    if (directory.isEmpty) {
      continue;
    }
    final file = File('$directory/$name');
    try {
      if (file.existsSync() && (file.statSync().mode & 0x111) != 0) {
        return true;
      }
    } on FileSystemException {
      // not present or not executable here
    }
  }
  return false;
}

/// The POSIX session launcher this host can spawn a process-group leader
/// with: `setsid` when installed, else the perl `POSIX::setsid` shim (macOS
/// has no `setsid` binary), matching the production probe in TestRunner.
({String executable, List<String> prefix})? _sessionLauncher() {
  if (_onPath('setsid')) {
    return (executable: 'setsid', prefix: const ['--']);
  }
  if (_onPath('perl')) {
    return (
      executable: 'perl',
      prefix: const [
        '-MPOSIX',
        '-e',
        'POSIX::setsid() or die; exec @ARGV',
        '--',
      ],
    );
  }
  return null;
}

bool _isAlive(int pid) {
  final result = Process.runSync('ps', ['-p', '$pid']);
  return result.exitCode == 0;
}

int? _readPidFile(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    return null;
  }
  return int.tryParse(file.readAsStringSync().trim());
}

Future<bool> _waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < timeout) {
    if (condition()) {
      return true;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return condition();
}

/// Writes a hang script that forks a `sleep 300` grandchild and ignores
/// SIGTERM, and returns its path (the caller owns cleanup).
String _hangTreeScript(Directory dir) {
  final script = p.join(dir.path, 'hang.sh');
  File(script).writeAsStringSync(r'''#!/bin/sh
trap "" TERM
D=$(dirname "$0")
echo $$ > "$D/sh.pid"
sleep 300 &
echo $! > "$D/sleep.pid"
wait
''');
  Process.runSync('chmod', ['+x', script]);
  return script;
}

/// A directory whose `ps` hangs, so any path that enumerates the tree through
/// `ps` stalls — the issue #142 condition the pgid path must survive.
String _hangingPsBin() {
  final bin = Directory.systemTemp.createTempSync('zmt142_bin_');
  File(p.join(bin.path, 'ps')).writeAsStringSync('#!/bin/sh\nsleep 300\n');
  Process.runSync('chmod', ['+x', p.join(bin.path, 'ps')]);
  return bin.path;
}

/// A driver that spawns the hang tree from `HANG_SCRIPT`, kills it through
/// [SystemInteractions.killProcessTree] with the pgid flag taken from
/// `USE_PGID`, and prints whether each pid survived and how long the kill
/// took. It reaps any leftovers itself, so it is safe to run on the red
/// (pre-fix) build where the kill does not land.
/// Spawns [executable] in a new session (pid == pgid) the way the test
/// runner does: `setsid` when present, else the perl POSIX::setsid shim —
/// macOS ships no `setsid` binary, so the pgid path needs the shim (issue
/// #142 portability).
Future<Process> _spawnNewSession(
  String executable,
  List<String> arguments,
) async {
  try {
    return await Process.start('setsid', ['--', executable, ...arguments]);
  } on ProcessException {
    return Process.start('perl', [
      '-MPOSIX',
      '-e',
      'POSIX::setsid() or die; exec @ARGV',
      '--',
      executable,
      ...arguments,
    ]);
  }
}

String _pgidKillDriver() {
  return r'''
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';

void main() async {
  final script = Platform.environment['HANG_SCRIPT']!;
  final dir = p.dirname(script);
  final usePgid = Platform.environment['USE_PGID'] == '1';
  // Spawn via setsid ONLY for the pgid path (U14) so the target is a genuine
  // process-group leader (pid == pgid); the ps-path control (U13, false) uses
  // a plain child, which is what the ps branch expects.
  Process target;
  if (usePgid) {
    try {
      target = await Process.start('setsid', ['--', 'sh', script]);
    } on ProcessException {
      // macOS has no setsid; the perl shim gives the same pid == pgid.
      target = await Process.start('perl', [
        '-MPOSIX',
        '-e',
        'POSIX::setsid() or die; exec @ARGV',
        '--',
        'sh',
        script,
      ]);
    }
  } else {
    target = await Process.start('sh', [script]);
  }
  await Future<void>.delayed(const Duration(milliseconds: 400));
  final system = SystemInteractions(false, false);
  final watch = Stopwatch()..start();
  await system.killProcessTree(
    target.pid,
    grace: const Duration(seconds: 3),
    isProcessGroupLeader: usePgid,
  );
  watch.stop();
  bool alive(String f) {
    final pid = int.tryParse(File(f).readAsStringSync().trim()) ?? -1;
    return pid > 0 && Process.runSync('kill', ['-0', '$pid']).exitCode == 0;
  }

  final shAlive = alive(p.join(dir, 'sh.pid'));
  final sleepAlive = alive(p.join(dir, 'sleep.pid'));
  print('elapsed=${watch.elapsed.inSeconds}s '
      'shAlive=$shAlive sleepAlive=$sleepAlive');
  if (shAlive) {
    Process.runSync('kill', ['-KILL', File(p.join(dir, 'sh.pid')).readAsStringSync().trim()]);
  }
  if (sleepAlive) {
    Process.runSync('kill', ['-KILL', File(p.join(dir, 'sleep.pid')).readAsStringSync().trim()]);
  }
  exit(0);
}
''';
}

/// Runs [driver] as a subprocess with [binDir] first on PATH (its hanging
/// `ps` is what a ps-based kill would hit), `HANG_SCRIPT` pointing at
/// [hangScript], and `USE_PGID` set to [usePgid], returning the exit code and
/// combined output. The temp driver dir is cleaned up; the caller owns
/// [binDir] and the hang script's directory.
Future<({int code, String output})> _runDriver(
  String driver, {
  required String binDir,
  required String hangScript,
  required bool usePgid,
  required Duration timeout,
}) async {
  final dir = Directory.systemTemp.createTempSync('zmt142_run_');
  final driverPath = p.join(dir.path, 'driver.dart');
  File(driverPath).writeAsStringSync(driver);
  final pkgConfig = p.join(
    Directory.current.path,
    '.dart_tool',
    'package_config.json',
  );
  final pgidFlag = usePgid ? '1' : '0';
  final proc = await Process.start('bash', [
    '-c',
    'PATH=$binDir:\$PATH HANG_SCRIPT=$hangScript USE_PGID=$pgidFlag '
        'dart --packages=$pkgConfig run "$driverPath"',
  ]);
  final out = <int>[];
  proc.stdout.listen((d) => out.addAll(d));
  proc.stderr.listen((d) => out.addAll(d));
  final code = await proc.exitCode.timeout(
    timeout,
    onTimeout: () {
      proc.kill();
      return -1;
    },
  );
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  return (code: code, output: String.fromCharCodes(out));
}
