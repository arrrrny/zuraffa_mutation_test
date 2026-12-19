// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/system_interactions.dart';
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
    expect(list.length, 12);
  });

  test('list directory with pattern', () {
    final sys = SystemInteractions(true, false);
    final list = sys.listDirectoryContents(dir, false, [RegExp(r'.*\.dart$')]);
    expect(list.length, 3);
  });

  test('list directory recursive with pattern', () {
    final sys = SystemInteractions(true, false);
    final list = sys.listDirectoryContents(dir, true, [RegExp(r'.*\.dart$')]);
    expect(list.length, 4);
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
      final list = sys
          .listDirectoryContents(dedupeDir.path, false, [RegExp(r'\.dart$')]);
      final names = list.map((f) => f.split('/').last).toList();
      expect(names, ['a.dart', 'b.dart', 'c.dart']);
    });
  });
}
