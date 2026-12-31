// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/reports/create_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';

import '../core/mock_system_interactions.dart';
import 'create_test_data.dart';

void main() {
  group('ReportFormat', () {
    test('exposes exactly the eight documented formats', () {
      expect(ReportFormat.values, [
        ReportFormat.XML,
        ReportFormat.MARKDOWN,
        ReportFormat.HTML,
        ReportFormat.JUNIT,
        ReportFormat.XUNIT,
        ReportFormat.JSON,
        ReportFormat.ALL,
        ReportFormat.NONE,
      ]);
    });

    test('formats round-trip through their names', () {
      for (final format in ReportFormat.values) {
        expect(ReportFormat.values.byName(format.name), format);
      }
    });

    test('the deprecated pair is XML and MARKDOWN', () {
      expect(ReportFormat.XML.name, 'XML');
      expect(ReportFormat.MARKDOWN.name, 'MARKDOWN');
    });
  });

  group('ReportFormat routing', () {
    test('NONE writes nothing', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.NONE);
      expect((data.system as MockSystemInteractions).argPaths, isEmpty);
    });

    test('MARKDOWN writes only the md file', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.MARKDOWN);
      expect((data.system as MockSystemInteractions).argPaths, [
        'fake_dir/mutation-test-report.md',
      ]);
    });

    test('XML writes only the xml file', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.XML);
      expect((data.system as MockSystemInteractions).argPaths, [
        'fake_dir/mutation-test-report.xml',
      ]);
    });

    test('JUNIT and XUNIT write their own file extensions', () {
      final junit = createTestData();
      createReport(junit, 'fake_dir', ReportFormat.JUNIT);
      expect((junit.system as MockSystemInteractions).argPaths, [
        'fake_dir/mutation-test.junit.xml',
      ]);

      final xunit = createTestData();
      createReport(xunit, 'fake_dir', ReportFormat.XUNIT);
      expect((xunit.system as MockSystemInteractions).argPaths, [
        'fake_dir/mutation-test.xunit.xml',
      ]);
    });

    test('HTML writes an index file plus one file per tested source', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.HTML);
      expect((data.system as MockSystemInteractions).argPaths, [
        'fake_dir/mutation-test-report.html',
        'fake_dir/path.dart.html',
      ]);
    });

    test('JSON writes only the json file', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.JSON);
      expect((data.system as MockSystemInteractions).argPaths, [
        'fake_dir/mutation-test-report.json',
      ]);
    });

    test('ALL writes every report file', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.ALL);
      final paths = (data.system as MockSystemInteractions).argPaths;
      expect(
        paths,
        containsAll(<String>[
          'fake_dir/mutation-test-report.md',
          'fake_dir/mutation-test-report.xml',
          'fake_dir/mutation-test-report.html',
          'fake_dir/path.dart.html',
          'fake_dir/mutation-test.junit.xml',
          'fake_dir/mutation-test.xunit.xml',
          'fake_dir/mutation-test-report.json',
        ]),
      );
    });
  });
}
