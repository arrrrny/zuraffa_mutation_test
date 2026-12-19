// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/system_interactions.dart';
import 'package:test/test.dart';
import 'dart:io';

void main() {
  test('Create and read a file', () {
    var writer = SystemInteractions(true, true);
    const path = 'build/moo/out.html';
    const data = 'Somedata';
    writer.createPathsAndWriteFile(path, data);
    expect(File(path).existsSync(), true);
    expect(writer.readFile(path), data);
  });

  test('print to terminal - normal', () {
    // more or less a manual test to check if output is visible and no exception is thrown ...
    var writer = SystemInteractions(false, false);
    writer.write('write normal -');
    writer.writeLine('writeLine');
    writer.verboseWriteLine('verboseWriteLine');
  });

  test('print to terminal - quiet', () {
    // more or less a manual test to check if output is visible and no exception is thrown ...
    var writer = SystemInteractions(true, true);
    writer.write('write normal -');
    writer.writeLine('writeLine');
    writer.verboseWriteLine('verboseWriteLine');
  });

  test('print to terminal - verbose', () {
    // more or less a manual test to check if output is visible and no exception is thrown ...
    var writer = SystemInteractions(true, false);
    writer.write('write normal -');
    writer.writeLine('writeLine');
    writer.verboseWriteLine('verboseWriteLine');
  });

  const dir = 'example';
  const dir1 = 'example/data';
  const dir2 = 'example/doesnotexist';

  test('directory exists', () {
    var sys = SystemInteractions(true, false);
    expect(sys.directoryExists(dir1), true);
    expect(sys.directoryExists(dir2), false);
  });

  test('file exists', () {
    var sys = SystemInteractions(true, false);
    expect(sys.fileExists('$dir1/source4.dart'), true);
    expect(sys.fileExists('$dir2/source4.dart'), false);
  });

  test('list directory', () {
    var sys = SystemInteractions(true, false);
    final list = sys.listDirectoryContents(dir, false, []);
    expect(list.length, 12);
  });

  test('list directory with pattern', () {
    var sys = SystemInteractions(true, false);
    final list = sys.listDirectoryContents(dir, false, [RegExp(r'.*\.dart$')]);
    expect(list.length, 3);
  });

  test('list directory recursive with pattern', () {
    var sys = SystemInteractions(true, false);
    final list = sys.listDirectoryContents(dir, true, [RegExp(r'.*\.dart$')]);
    expect(list.length, 4);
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
      final process = await Process.start('sh', ['-c', script],
          workingDirectory: dir.path);
      // Give the script time to write the grandchild pid file.
      await _waitFor(() => _readPidFile('${dir.path}/gc.pid') != null,
          timeout: const Duration(seconds: 5));
      final shellPid = process.pid;
      final grandchildPid = _readPidFile('${dir.path}/gc.pid')!;
      expect(_isAlive(shellPid), isTrue);
      expect(_isAlive(grandchildPid), isTrue);

      final system = SystemInteractions(false, true);
      await system.killProcessTree(shellPid, grace: const Duration(seconds: 1));

      final gone = await _waitFor(
          () => !_isAlive(shellPid) && !_isAlive(grandchildPid),
          timeout: const Duration(seconds: 5));
      expect(gone, isTrue,
          reason: 'the whole tree must die even when SIGTERM is ignored');
    }, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 60)));

    test('U12b: terminates a cooperative tree with plain SIGTERM', () async {
      final dir = Directory.systemTemp.createTempSync('zmt-killtree-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final process = await Process.start('sh', ['-c', 'sleep 600 & wait'],
          workingDirectory: dir.path);
      final system = SystemInteractions(false, true);
      await system.killProcessTree(process.pid);
      final gone = await _waitFor(() => !_isAlive(process.pid));
      expect(gone, isTrue);
    }, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 60)));
  });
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

Future<bool> _waitFor(bool Function() condition,
    {Duration timeout = const Duration(seconds: 10)}) async {
  final watch = Stopwatch()..start();
  while (watch.elapsed < timeout) {
    if (condition()) {
      return true;
    }
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return condition();
}
