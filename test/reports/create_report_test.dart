// Copyright 2022, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';

import 'package:zuraffa_mutation_test/src/reports/create_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

import 'create_test_data.dart';
import 'report_version_helper.dart';
import '../core/mock_system_interactions.dart';

void main() {
  group('Write Reports', () {
    test('md', () {
      final data = createTestData();
      createReport(
        data,
        'fake_dir',
        ReportFormat.MARKDOWN,
        deterministic: true,
      );

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 1);
      expect(mock.argPaths[0], 'fake_dir/mutation-test-report.md');
      expect(mock.argTexts.length, 1);
      // deterministic: fixed epoch timestamp + zero elapsed, so the length
      // no longer depends on the wall clock's sub-millisecond resolution.
      expect(mock.argTexts[0].length, versionOffset(955));
    });

    test('junit', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.JUNIT);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 1);
      expect(mock.argPaths[0], 'fake_dir/mutation-test.junit.xml');
      expect(mock.argTexts.length, 1);
      expect(mock.argTexts[0].length >= 1039, true);
    });

    test('xunit', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.XUNIT);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 1);
      expect(mock.argPaths[0], 'fake_dir/mutation-test.xunit.xml');
      expect(mock.argTexts.length, 1);
      expect(mock.argTexts[0].length >= 839, true);
    });

    test('xml', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.XML);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 1);
      expect(mock.argPaths[0], 'fake_dir/mutation-test-report.xml');
      expect(mock.argTexts.length, 1);
      expect(mock.argTexts[0].length, versionOffset(398));
    });

    test('html', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.HTML);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 2);
      expect(mock.argPaths[0], 'fake_dir/mutation-test-report.html');
      expect(mock.argPaths[1], 'fake_dir/path.dart.html');
      expect(mock.argTexts.length, 2);
      expect(mock.argTexts[0].length, versionOffset(8167));
      expect(mock.argTexts[1].length, versionOffset(9041));
    });

    test('none', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.NONE);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 0);
    });

    test('all', () {
      final data = createTestData();
      createReport(data, 'fake_dir', ReportFormat.ALL);
      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 7);
      expect(mock.argPaths[0], 'fake_dir/mutation-test-report.xml');
      expect(mock.argPaths[1], 'fake_dir/mutation-test-report.md');
      expect(mock.argPaths[2], 'fake_dir/mutation-test-report.html');
      expect(mock.argPaths[3], 'fake_dir/path.dart.html');
      expect(mock.argPaths[4], 'fake_dir/mutation-test.xunit.xml');
      expect(mock.argPaths[5], 'fake_dir/mutation-test.junit.xml');
      expect(mock.argPaths[6], 'fake_dir/mutation-test-report.json');
    });
  });

  test('json forwards scopedFiles for JSON and ALL', () {
    final data = createTestData();
    final mock = data.system as MockSystemInteractions;

    createReport(
      data,
      'fake_dir',
      ReportFormat.JSON,
      scopedFiles: const ['path.dart', 'unvisited.dart'],
    );
    final doc = jsonDecode(mock.argTexts.last) as Map<String, dynamic>;
    final files = (doc['files'] as List).cast<Map<String, dynamic>>();
    final unvisited = files.firstWhere((f) => f['path'] == 'unvisited.dart');
    expect(unvisited['total'], 0);
    expect(unvisited['detected'], 0);

    createReport(
      data,
      'fake_dir2',
      ReportFormat.ALL,
      scopedFiles: const ['path.dart', 'unvisited.dart'],
    );
    final allDoc = jsonDecode(mock.argTexts.last) as Map<String, dynamic>;
    final allFiles = (allDoc['files'] as List).cast<Map<String, dynamic>>();
    expect(
      allFiles.firstWhere((f) => f['path'] == 'unvisited.dart')['total'],
      0,
    );
  });
}
