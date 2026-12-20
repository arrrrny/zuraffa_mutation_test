// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/src/configuration/builtin_rules.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/mutation_test.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

String _config(String sourcePath, int exclusionCount) {
  final exclusions = StringBuffer();
  for (var i = 0; i < exclusionCount; i++) {
    exclusions.writeln('<regex pattern="v$i .*?line"/>');
  }
  return '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>$sourcePath</file>
  </files>
  <exclude>
    $exclusions
  </exclude>
  <commands>
    <command group="test" expected-return="0">dart --version</command>
  </commands>
</mutations>
''';
}

String _source(int lines) =>
    List.generate(lines, (i) => 'int v$i = $i; // line ${i + 1}').join('\n');

void main() {
  late Directory dir;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('count-bench-');
  });
  tearDown(() {
    dir.deleteSync(recursive: true);
  });

  test('count() on a 5,000+ line file with 25 regex exclusions finishes well under 5s', () async {
    final source = File('${dir.path}/source.dart')
      ..writeAsStringSync(_source(5000));
    final config = File('${dir.path}/config.xml')
      ..writeAsStringSync(_config(source.path, 25));
    final mt = MutationTest(
      [config.path],
      '${dir.path}/out',
      false,
      true,
      ReportFormat.NONE,
    );
    // one warmup pass so the measurement reflects steady state, not JIT
    await mt.count();
    final stopwatch = Stopwatch()..start();
    final count = await mt.count();
    stopwatch.stop();
    expect(count, greaterThan(0));
    expect(
      stopwatch.elapsedMilliseconds,
      lessThan(5000),
      reason: 'count() took ${stopwatch.elapsed}',
    );
  });

  test(
    'count() discovers exactly the mutants naive matching discovers',
    () async {
      final source = File('${dir.path}/source.dart')
        ..writeAsStringSync(_source(100));
      final config = File('${dir.path}/config.xml')
        ..writeAsStringSync(_config(source.path, 25));
      final mt = MutationTest(
        [config.path],
        '${dir.path}/out',
        false,
        true,
        ReportFormat.NONE,
      );
      final count = await mt.count();

      // Naive reference: the same configuration walked with the per-position
      // range scans (allMutations without a precomputed index).
      final system = SystemInteractions(false, false);
      final configuration = Configuration(system, true);
      configuration.parseXMLString(builtinMutationRules());
      configuration.addRulesFromFile(config.path);
      configuration.inferCommandsIfEmpty();
      configuration.validate();
      var naive = 0;
      for (final target in configuration.files) {
        final text = system.readFile(target.path);
        for (final mutation in configuration.mutations) {
          naive += mutation
              .allMutations(text, target.whitelist, configuration.exclusions)
              .length;
        }
      }
      expect(count, naive);
    },
  );
}
