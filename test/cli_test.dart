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
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/mutation_test.dart',
      '--help',
    ]);
    expect(result.exitCode, 0);
    expect(result.stdout, contains('--[no-]fail-fast-tests'));
    expect(result.stdout, contains('--bail'));
    expect(result.stdout, contains('--max-survivors'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test(
    'bail exits with a non zero status and restores the mutated file',
    () async {
      final dir = Directory.systemTemp.createTempSync('bail-cli-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/source.dart')
        ..writeAsStringSync(_source);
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
        '--allow-local-full',
        config.path,
      ]);
      expect(result.exitCode, isNot(0));
      expect(source.readAsStringSync(), _source);
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('help lists the engine option', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/mutation_test.dart',
      '--help',
    ]);
    expect(result.exitCode, 0);
    expect(result.stdout, contains('--engine'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('unknown engine value exits with a non zero status', () async {
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/mutation_test.dart',
      '--engine=bytecode',
    ]);
    expect(result.exitCode, isNot(0));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('ast engine skips string literals end to end', () async {
    final dir = Directory.systemTemp.createTempSync('engine-cli-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/source.dart')
      ..writeAsStringSync("String f() => 'webview-session';\n");
    final config = File('${dir.path}/config.xml')
      ..writeAsStringSync('''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>${source.path}</file>
  </files>
  <commands>
    <command group="test">dart --version</command>
  </commands>
</mutations>''');
    Future<int> run(List<String> extra) async {
      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'bin/mutation_test.dart',
        '--allow-local-full',
        '-f',
        'none',
        '-o',
        '${dir.path}/out',
        ...extra,
        config.path,
      ]);
      return result.exitCode;
    }

    // The regex engine mutates the '-' inside the string literal, the mutant
    // survives (dart --version succeeds), so the run is not successful.
    expect(await run([]), isNot(0));
    // The AST engine never enters the string literal: no mutants at all.
    expect(await run(['--engine=ast']), 0);
    expect(source.readAsStringSync(), "String f() => 'webview-session';\n");
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('invalid --concurrency exits 2 with the diagnostic on stderr and empty stdout', () async {
    for (final value in ['0', 'abc']) {
      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'bin/mutation_test.dart',
        '--concurrency',
        value,
      ]);
      expect(result.exitCode, 2, reason: '--concurrency $value');
      expect(result.stdout, isEmpty, reason: '--concurrency $value');
      expect(
        result.stderr,
        contains('Invalid value for --concurrency: "$value"'),
        reason: '--concurrency $value',
      );
      expect(
        result.stderr,
        contains('Usage : mutation-test'),
        reason: '--concurrency $value',
      );
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('dry census exits 0 when it plans more than zero mutations', () async {
    final dir = Directory.systemTemp.createTempSync('dry-census-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final source = File('${dir.path}/source.dart')..writeAsStringSync(_source);
    final config = File('${dir.path}/config.xml')
      ..writeAsStringSync('''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>${source.path}</file>
  </files>
  <commands>
    <command group="test" expected-return="0">true</command>
  </commands>
</mutations>''');
    final result = await Process.run(Platform.resolvedExecutable, [
      'run',
      'bin/mutation_test.dart',
      '--dry',
      '-f',
      'none',
      config.path,
    ]);
    final stdout = result.stdout as String;
    expect(result.exitCode, 0, reason: '$stdout${result.stderr}');
    // Self-guard: the fixture must plan more than zero mutations, otherwise
    // this would pass on a 0-mutation fixture like BE-05 (issue #91).
    final planned = RegExp(r'Planned (\d+) mutations!').firstMatch(stdout);
    expect(
      planned,
      isNotNull,
      reason: 'dry census must report a planned count',
    );
    expect(int.parse(planned!.group(1)!), greaterThan(0));
  }, timeout: const Timeout(Duration(minutes: 5)));
}
