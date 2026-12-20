// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

import '../core/mock_platform_factory.dart';
import '../core/mock_system_interactions.dart';

import '../../bin/mutation_test.dart' as bin;

/// Process probe for the signal handling test: registers the same abort
/// handlers as the CLI, reports READY, and exits 0 once an abort arrived.
Future<void> main() async {
  final mock = MockSystemInteractions();
  final platform = MockPlatformFactory();
  platform.system = mock;
  final mutations = MutationTest(
    [],
    'build/reports',
    false,
    true,
    ReportFormat.NONE,
    platform: platform,
  );
  bin.registerAbortHandlers(mutations);
  stdout.writeln('READY');
  final watch = Stopwatch()..start();
  while (watch.elapsed < const Duration(seconds: 20)) {
    if (mock.argLine.any((l) => l.contains('Abort requested'))) {
      stdout.writeln('ABORTED');
      await Future<void>.delayed(const Duration(milliseconds: 200));
      exit(0);
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  exit(3);
}
