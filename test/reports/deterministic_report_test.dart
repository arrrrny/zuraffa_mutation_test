// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';

import 'package:zuraffa_mutation_test/src/core/shard.dart';
import 'package:zuraffa_mutation_test/src/reports/json_report.dart';
import 'package:zuraffa_mutation_test/src/reports/markdown_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/reports/xunit_report.dart';
import 'package:test/test.dart';

import 'create_test_data.dart';

void main() {
  group('deterministic mode', () {
    test(
      'U12: xunit/junit carry fixed epoch timestamp, localhost and zero times',
      () {
        ReportData withElapsed() {
          final reporter = createTestData();
          final results = reporter.testedFiles['path.dart']!;
          results.detectedMutations.first.elapsed = const Duration(
            milliseconds: 7,
          );
          results.undetectedMutations.first.elapsed = const Duration(
            milliseconds: 11,
          );
          results.timeoutMutations.first.elapsed = const Duration(
            milliseconds: 13,
          );
          return reporter;
        }

        final result = createXUnitReport(
          withElapsed(),
          false,
          deterministic: true,
        );
        expect(result, contains('timestamp="1970-01-01T00:00:00"'));
        expect(result, contains('hostname="localhost"'));
        expect(result, isNot(contains('time="0.007"')));
        expect(result, isNot(contains('time="0.031"')));
        expect(result, contains('time="0.0"'));
        expect(
          createXUnitReport(withElapsed(), false, deterministic: true),
          result,
        );
        final junit = createXUnitReport(
          withElapsed(),
          true,
          deterministic: true,
        );
        expect(junit, contains('timestamp="1970-01-01T00:00:00"'));
        expect(junit, contains('hostname="localhost"'));
        expect(junit, isNot(contains('time="0.007"')));
        expect(junit, isNot(contains('time="0.031"')));
        expect(junit, contains('time="0.0"'));
        expect(
          createXUnitReport(withElapsed(), true, deterministic: true),
          junit,
        );
      },
    );

    test('U13: non-deterministic xunit keeps live timestamp/hostname', () {
      final reporter = createTestData();
      final result = createXUnitReport(reporter, false);
      expect(result, isNot(contains('timestamp="1970-01-01T00:00:00"')));
      expect(result, isNot(contains('hostname="localhost"')));
    });

    test(
      'U14: deterministic JSON zeroes elapsed times and is byte-identical',
      () {
        String build() {
          final reporter = createTestData();
          return createJsonReport(reporter, deterministic: true);
        }

        final first = build();
        final second = build();
        expect(first, second);
        expect(first, isNot(contains('"elapsedMs": 1')));
      },
    );

    test('U11b: JSON carries shard metadata when a shard is set', () {
      final reporter = createTestData();
      final result = createJsonReport(
        reporter,
        shard: const Shard(1, 4),
        planTotal: 9,
      );
      expect(result, contains('"shard"'));
      expect(result, contains('"index": 1'));
      expect(result, contains('"total": 4'));
      expect(result, contains('"totalInScope": 9'));
      final withoutPlanTotal = createJsonReport(
        reporter,
        shard: const Shard(1, 4),
      );
      expect(withoutPlanTotal, contains('"totalInScope": 3'));
    });
  });

  test('U15: JSON summary carries rating/success/bailTriggered and stays '
      'deterministic', () {
    String build() => createJsonReport(createTestData(), deterministic: true);
    final first = build();
    final second = build();
    expect(first, second);
    final doc = jsonDecode(first) as Map<String, dynamic>;
    final summary = doc['summary'] as Map<String, dynamic>;
    expect(summary['success'], isA<bool>());
    expect(summary['rating'], isA<String>());
    expect(summary['bailTriggered'], isFalse);
    // createTestData: 3 mutants, 1 detected -> killRate 1/3
    expect(summary['killRate'], closeTo(1 / 3, 1e-9));
    final mutants = (doc['mutants'] as List).cast<Map<String, dynamic>>();
    expect(mutants.first.containsKey('lineEnd'), isTrue);
    expect(mutants.first.containsKey('killingTest'), isTrue);
  });

  test('U16: deterministic markdown carries a fixed epoch timestamp, a zero '
      'elapsed time and a stable length', () {
    String build() => createMarkdownReport(createTestData(), null, true);
    final first = build();
    final second = build();
    expect(first, second);
    expect(first, contains('1970-01-01 00:00:00.000'));
    expect(first, contains('| Elapsed     | 0:00:00.000000'));
    expect(
      first,
      isNot(contains(RegExp(r'\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{6}'))),
    );
  });
}
