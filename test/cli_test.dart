// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:test/test.dart';

const _source = '''
int conditions(int a, int b) {
  if (a > b && a != 0) {
    return a + b;
  }
  return a - b;
}
''';

void main() {
  test('help lists the early termination options', () async {
    final result = await Process.run(Platform.resolvedExecutable,
        ['run', 'bin/mutation_test.dart', '--help']);
    expect(result.exitCode, 0);
    expect(result.stdout, contains('--[no-]fail-fast-tests'));
    expect(result.stdout, contains('--bail'));
    expect(result.stdout, contains('--max-survivors'));
  });

  test('bail exits with a non zero status and restores the mutated file',
      () async {
    final dir = Directory.systemTemp.createTempSync('bail-cli-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/source.dart')..writeAsStringSync(_source);
    final config = File('${dir.path}/config.xml')
      ..writeAsStringSync('''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>${source.path}</file>
  </files>
  <commands>
    <command group="test" expected-return="0">dart --version</command>
  </commands>
</mutations>''');
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/mutation_test.dart',
      '-f',
      'none',
      '-o',
      '${dir.path}/out',
      '--bail',
      config.path
    ]);
    expect(result.exitCode, isNot(0));
    expect(source.readAsStringSync(), _source);
  });
}
