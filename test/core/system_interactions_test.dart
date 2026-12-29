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
