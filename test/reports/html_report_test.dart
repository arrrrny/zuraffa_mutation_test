// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/reports/html_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';

import '../core/mock_system_interactions.dart';
import 'create_test_data.dart';

void main() {
  group('writeHTMLReport', () {
    test('writes the index file and one source file per tested file', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeHTMLReport('fake_dir', data, system);

      expect(system.argPaths, hasLength(2));
      expect(system.argPaths[0], 'fake_dir/mutation-test-report.html');
      expect(system.argPaths[1], 'fake_dir/path.dart.html');
      expect(system.argTexts[0], contains('>top level<'));
      expect(system.argTexts[1], contains('Source code'));
    });

    test('one source file is written per tested file, keyed by file path', () {
      final data = createTestData();
      data.startFileTest('lib/other.dart', 'var y = 1;\n');
      data.addTestReport(
        'lib/other.dart',
        MutatedLine(1, 0, 4, 'aaaa', 'bbbb', Mutation(0, 'aaaa')),
        TestReport(TestResult.Undetected),
      );
      final system = MockSystemInteractions();
      writeHTMLReport('out', data, system);

      expect(system.argPaths, hasLength(3));
      expect(system.argPaths[1], 'out/path.dart.html');
      expect(system.argPaths[2], 'out/lib/other.dart.html');
    });

    test('the index links to each source report', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeHTMLReport('out', data, system);
      expect(
        system.argTexts[0],
        contains('<a href="path.dart.html">path.dart</a>'),
      );
    });

    test('a source file with a mutation renders a collapsible entry', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeHTMLReport('out', data, system);
      final html = system.argTexts[1];
      expect(html, contains('class="collapsible problem"'));
      expect(html, contains('Undetected mutations:'));
      expect(html, contains('Detected mutations:'));
      expect(html, contains('Mutations that caused a time out:'));
    });

    test('a source file without any mutation renders plain line anchors', () {
      final system = MockSystemInteractions();
      final data = ReportData(true, system);
      data.startFileTest('lib/clean.dart', 'a\nb\n');
      writeHTMLReport('out', data, system);
      final html = system.argTexts[1];
      // The header embeds the collapsible CSS/JS in every file; a clean file
      // simply has no collapsible *button* and only plain line anchors.
      expect(html, isNot(contains('<button class="collapsible')));
      expect(RegExp(r'<a name="\d+">').allMatches(html), hasLength(3));
    });

    test('coverage adds covered and instrumented classes to line numbers', () {
      final system = MockSystemInteractions();
      final data = ReportData(true, system);
      data.startFileTest('path.dart', 'a\nb\nc\n');
      final coverage = createCodeCoverage();
      writeHTMLReport('out', data, system, coverage);
      final html = system.argTexts[1];
      expect(html, contains('<span class="covered">'));
      expect(html, contains('<span class="instrumented">'));
      expect(html, isNot(contains('<span class="covered"></span>')));
    });

    test('the index carries the detection bar and counts', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeHTMLReport('out', data, system);
      final html = system.argTexts[0];
      // 1 of 3 detected = 33.3 %: the detection bar takes the low class and the
      // blocked column shares the same percentage class.
      // From the probe: file row cells are ItemReportLow=33.3 %,
      // ItemReportLow=1 / 3, ItemReportMedium=1 / 3 and the bar class is barLo.
      expect(html, contains('33.3 %'));
      expect(html, contains('1 / 3'));
      expect(html, contains('class="barLo"'));
      expect(html, isNot(contains('class="barMed"')));
      expect(html, contains('barLo'));
      expect(html, isNot(contains('class="barMed"')));
    });

    test('removeNewline strips exactly one trailing newline variant', () {
      expect(removeNewline('a\r\n'), 'a');
      expect(removeNewline('a\n'), 'a');
      expect(removeNewline('a\r'), 'a');
      expect(removeNewline('a'), 'a');
      expect(removeNewline('a\n\n'), 'a\n');
    });
  });
}
