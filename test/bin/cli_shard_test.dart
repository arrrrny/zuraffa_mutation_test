// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

@Timeout(Duration(seconds: 240))
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  Future<ProcessResult> runCli(List<String> arguments) => Process.run(
    Platform.resolvedExecutable,
    ['bin/mutation_test.dart', ...arguments],
    workingDirectory: Directory.current.path,
  );

  test('malformed --shard exits with the usage error code', () async {
    final result = await runCli(['--shard', 'nope', 'example/config.xml']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('--shard expects'));
    expect(result.stderr, contains('--shard=<index/total>'));
  });
}
