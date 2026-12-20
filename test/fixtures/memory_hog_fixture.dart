// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

// A helper process used by the runaway containment tests.
//
// It records its pid and then holds a large allocation, so a test runner with
// a memory cap has to kill it instead of waiting for the command timeout.
import 'dart:io';

Future<void> main(List<String> args) async {
  final pidFile = args.isNotEmpty ? args[0] : '';
  if (pidFile.isNotEmpty) {
    File(pidFile).writeAsStringSync('$pid');
  }
  // ~256 MiB of smis, written so the pages are really resident.
  final blob = List<int>.filled(32 * 1024 * 1024, 1);
  stdout.writeln('allocated ${blob.length}');
  while (true) {
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}
