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

    test('U37: descendant BFS handles a cycle (MT-16)', () {
      // A cycle (200 -> 300 -> 200) must not duplicate descendants and
      // must terminate.
      final snapshot = parseProcessSnapshot(100, [
        '100 1 Sun Dec 20 03:44:13 2026',
        '200 100 Sun Dec 20 03:44:13 2026',
        '300 200 Sun Dec 20 03:44:13 2026',
        '200 300 Sun Dec 20 03:44:13 2026', // closes a cycle
        '400 200 Sun Dec 20 03:44:13 2026',
        '500 300 Sun Dec 20 03:44:13 2026',
      ]);
      expect(snapshot.descendants, isNotEmpty);
      expect(
        snapshot.descendants.toSet().length,
        snapshot.descendants.length,
        reason: 'each descendant must appear exactly once',
      );
      expect(snapshot.descendants, containsAll([200, 300, 400, 500]));
      expect(snapshot.descendants, isNot(contains(100)));
    });

    test('U38: a wide descendant fanout is collected once each (MT-16)', () {
      // Root 100 -> child 200 -> 500 direct children. The query is for the
      // root so the fanout is all of 200's descendants.
      final lines = <String>['100 1 Sun Dec 20 03:44:13 2026'];
      for (var i = 0; i < 500; i++) {
        lines.add('${1000 + i} 200 Sun Dec 20 03:44:13 2026');
      }
      lines.add('200 100 Sun Dec 20 03:44:13 2026');
      final snapshot = parseProcessSnapshot(100, lines);
      expect(snapshot.descendants, hasLength(501));
      expect(snapshot.descendants.toSet().length, 501);
    });

    test('U39: a cycle back to the root excludes the root (MT-16)', () {
      // The cycle returns to the root (100 -> 200 -> 100); the root must
      // not appear in descendants, and the fix must be a no-op-free set
      // membership so the root is never re-added.
      final snapshot = parseProcessSnapshot(100, [
        '100 1 Sun Dec 20 03:44:13 2026',
        '200 100 Sun Dec 20 03:44:13 2026',
        '100 200 Sun Dec 20 03:44:13 2026', // cycle back to the root
      ]);
      expect(snapshot.descendants, isNot(contains(100)));
      expect(snapshot.descendants, contains(200));
    });
  });
}
