// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:test/test.dart';

import '../../bin/zuraffa_mutation_test.dart' as cli;

void main() {
  test('bin/zuraffa_mutation_test.dart declares Future<void> main (MT-14)', () {
    // `void main(...) async { return cli.main(arguments); }` is the classic
    // Dart anti-pattern: the tear-off is typed `void Function(...)`, so a
    // caller cannot await the CLI's real completion or observe its exit code.
    expect(
      cli.main,
      isA<Future<void> Function(List<String>)>(),
      reason: 'the executable entry point must return the CLI future',
    );
  });

  test(
    'the installed executable awaits the CLI and forwards exit codes',
    () async {
      final result = await Process.run(Platform.resolvedExecutable, [
        'run',
        'bin/zuraffa_mutation_test.dart',
        '--version',
      ]);
      expect(result.exitCode, 0);
      expect((result.stdout as String).trim(), isNotEmpty);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
