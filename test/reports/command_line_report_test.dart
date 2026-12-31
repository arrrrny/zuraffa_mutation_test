// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/reports/command_line_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';

import '../core/mock_system_interactions.dart';
import 'create_test_data.dart';

void main() {
  group('writeCommandLineReport', () {
    test('prints the summary block for the standard test data', () {
      final data = createTestData();
      writeCommandLineReport(data, data.system);

      final mock = data.system as MockSystemInteractions;
      expect(mock.argLine, contains('  --- Results ---'));
      expect(mock.argLine, contains('Test group statistics:'));
      // Totals and undetected share one writeLine, prefixed by a blank line.
      // "Undetected" here is totalRuns - found, so a timed out mutant counts
      // as undetected too: 3 runs, 1 detected -> 2 undetected (66.67%).
      expect(
        mock.argLine[2],
        '\nTotal tests: 3\nUndetected Mutations: 2 (66.67%)',
      );
      expect(mock.argLine, contains('Timeouts: 1'));
      expect(mock.argLine, contains('Not covered by tests: 0'));
      expect(mock.argLine.last, startsWith('Success: '));
      expect(mock.argLine.last, contains('Quality rating: '));
    });

    test(
      'a detected mutation with a group is listed under group statistics',
      () {
        final data = ReportData(true, MockSystemInteractions());
        data.startFileTest('p.dart', 'a\n');
        data.addTestReport(
          'p.dart',
          MutatedLine(1, 0, 1, 'a', 'b', Mutation(0, 'a')),
          TestReport(TestResult.Detected, command: _groupedCommand('unit')),
        );
        writeCommandLineReport(data, data.system);

        final mock = data.system as MockSystemInteractions;
        expect(mock.argLine, contains('  Group : unit, Found mutations: 1'));
      },
    );

    test('cache and resume lines appear only when the flags are set', () {
      final data = createTestData();
      writeCommandLineReport(data, data.system);
      final mock = data.system as MockSystemInteractions;
      expect(mock.argLine.where((l) => l.startsWith('Cache: ')), isEmpty);
      expect(mock.argLine.where((l) => l.startsWith('Resume: ')), isEmpty);

      mock.clear();
      data.cacheEnabled = true;
      data.cacheHits = 3;
      data.cacheMisses = 7;
      data.resumeEnabled = true;
      data.resumeSkips = 2;
      writeCommandLineReport(data, data.system);
      expect(mock.argLine, contains('Cache: 3 hits, 7 misses'));
      expect(mock.argLine, contains('Resume: 2 mutants skipped'));
    });

    test('line order is results, groups, totals, timeouts, coverage, cache, resume, elapsed, rating', () {
      final data = createTestData();
      data.cacheEnabled = true;
      data.resumeEnabled = true;
      writeCommandLineReport(data, data.system);
      final lines = (data.system as MockSystemInteractions).argLine;
      expect(lines[0], '  --- Results ---');
      expect(lines[1], 'Test group statistics:');
      expect(lines[2], startsWith('\nTotal tests: 3'));
      expect(lines[3], 'Timeouts: 1');
      expect(lines[4], 'Not covered by tests: 0');
      expect(lines[5], startsWith('Cache: '));
      expect(lines[6], startsWith('Resume: '));
      expect(lines[7], startsWith('Elapsed: '));
      expect(lines[8], startsWith('Success: '));
      expect(lines, hasLength(9));
    });

    test('an empty report prints zero totals', () {
      final data = ReportData(true, MockSystemInteractions());
      writeCommandLineReport(data, data.system);
      final lines = (data.system as MockSystemInteractions).argLine;
      expect(lines[2], '\nTotal tests: 0\nUndetected Mutations: 0 (0.00%)');
      expect(lines[3], 'Timeouts: 0');
      expect(lines[4], 'Not covered by tests: 0');
    });
  });
}

Command _groupedCommand(String group) {
  final command = Command('dart test', 'dart', ['test']);
  command.group = group;
  return command;
}
