// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/shard.dart';
import 'package:mutation_test/src/reports/json_report.dart';
import 'package:mutation_test/src/reports/report_data.dart';
import 'package:mutation_test/src/reports/xunit_report.dart';
import 'package:test/test.dart';

import 'create_test_data.dart';
import '../core/mock_system_interactions.dart';

void main() {
  group('deterministic mode', () {
    test('U12: xunit/junit carry fixed epoch timestamp and localhost', () {
      final reporter = createTestData();
      final result = createXUnitReport(reporter, false,
          deterministic: true);
      expect(result, contains('timestamp="1970-01-01T00:00:00"'));
      expect(result, contains('hostname="localhost"'));
      final junit = createXUnitReport(reporter, true, deterministic: true);
      expect(junit, contains('timestamp="1970-01-01T00:00:00"'));
      expect(junit, contains('hostname="localhost"'));
    });

    test('U13: non-deterministic xunit keeps live timestamp/hostname', () {
      final reporter = createTestData();
      final result = createXUnitReport(reporter, false);
      expect(result, isNot(contains('timestamp="1970-01-01T00:00:00"')));
      expect(result, isNot(contains('hostname="localhost"')));
    });

    test('U14: deterministic JSON zeroes elapsed times and is byte-identical',
        () {
      final build = () {
        final reporter = createTestData();
        return createJsonReport(reporter, deterministic: true);
      };
      final first = build();
      final second = build();
      expect(first, second);
      expect(first, isNot(contains('"elapsedMs": 1')));
    });

    test('U11b: JSON carries shard metadata when a shard is set', () {
      final reporter = createTestData();
      final result = createJsonReport(reporter, shard: const Shard(1, 4));
      expect(result, contains('"shard"'));
      expect(result, contains('"index": 1'));
      expect(result, contains('"total": 4'));
    });
  });
}
