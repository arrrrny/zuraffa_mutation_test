// Copyright 2022, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/reports/command_line_report.dart';
import 'package:zuraffa_mutation_test/src/reports/html_report.dart';
import 'package:zuraffa_mutation_test/src/reports/markdown_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/reports/xml_report.dart';
import 'package:zuraffa_mutation_test/src/reports/xunit_report.dart';
import 'package:zuraffa_mutation_test/src/version.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:test/test.dart';

import 'create_test_data.dart';
import 'report_version_helper.dart';
import '../core/mock_system_interactions.dart';

void main() {
  test('keeps the killing test on detected mutations', () {
    final reporter = ReportData(true, MockSystemInteractions());
    reporter.startFileTest('path.dart', 'var x = 0;\n');
    reporter.addTestReport(
      'path.dart',
      MutatedLine(1, 0, 5, 'var x = 0;', 'var x = -0;', Mutation(0, '0')),
      TestReport(TestResult.Detected, killingTest: 'my test'),
    );
    expect(
      reporter.testedFiles['path.dart']!.detectedMutations.single.killingTest,
      'my test',
    );
  });

  group('With data', () {
    final reporter = ReportData(true, MockSystemInteractions());
    reporter.addInputFile('test.xml');
    reporter.startFileTest('path.dart', 'var x = 0;\n\n// mooo\n');
    reporter.addTestReport(
      'path.dart',
      MutatedLine(1, 0, 5, 'var x = 0;', 'var x = -0;', Mutation(0, '0')),
      TestReport(TestResult.Detected),
    );
    reporter.addTestReport(
      'path.dart',
      MutatedLine(1, 0, 5, 'var x = 0;', 'var x = a;', Mutation(0, '0')),
      TestReport(TestResult.Undetected),
    );
    reporter.addTestReport(
      'path.dart',
      MutatedLine(1, 0, 5, 'var x = 0;', 'var x = c;', Mutation(0, '0')),
      TestReport(TestResult.Timeout),
    );

    reporter.addTestReport(
      'path.dart',
      MutatedLine(1, 0, 5, 'var x = 0;', 'var x = c;', Mutation(0, '0')),
      TestReport(TestResult.NotCovered),
    );
    reporter.addTestReport(
      'path.dart',
      MutatedLine(1, 0, 5, 'var x = 0;', 'var x = c;', Mutation(0, '0')),
      TestReport(TestResult.NotCovered),
    );
    test('Usage test for the reporter', () {
      expect(reporter.builtinRulesAdded, true);
      expect(reporter.foundMutations, 1);
      expect(reporter.success, false);
      expect(reporter.rating, 'N/A');
      reporter.sort();
    });

    test('write command line report', () {
      writeCommandLineReport(reporter, reporter.system);

      final mock = reporter.system as MockSystemInteractions;
      expect(mock.argLine.length, 7);
      expect(mock.argLine[0], '  --- Results ---');
      expect(mock.argLine[1], 'Test group statistics:');
      expect(
        mock.argLine[2],
        '\nTotal tests: 5\nUndetected Mutations: 4 (80.00%)',
      );
      expect(mock.argLine[3], 'Timeouts: 1');
      expect(mock.argLine[4], 'Not covered by tests: 2');
      expect(mock.argLine[5].substring(0, 16), 'Elapsed: 0:00:00');
      expect(mock.argLine[6], 'Success: false, Quality rating: N/A');
    });

    test('detection numbers', () {
      expect(reporter.totalMutations, 5);
      expect(reporter.totalTimeouts, 1);
      expect(reporter.undetectedMutations, 4);
      expect(reporter.totalBlocked, 3);
      expect(reporter.totalNotCovered, 2);
    });

    test('detection fractions', () {
      expect(reporter.detectedFraction, closeTo(20.0, 0.0001));
      expect(reporter.undetectedFraction, closeTo(80.0, 0.0001));
      expect(reporter.timeoutFraction, closeTo(20.0, 0.0001));
    });

    test('XML report', () {
      final xml = createXMLReport(reporter);
      // exclude execution time
      expect(
        xml.substring(0, versionOffset(137)),
        xmlReportString.substring(0, versionOffset(137)),
      );
      expect(
        xml.substring(versionOffset(149)),
        '</elapsed>\n'
        '<result rating="N/A" success="false"/>\n'
        '<rules>\n'
        '<ruleset document="test.xml"/></rules>\n'
        '<file name="path.dart">\n'
        '<mutation line="1">\n'
        '<original>var x = 0;</original>\n'
        '<modified>var x = a;</modified>\n'
        '</mutation>\n'
        '</file>\n'
        '</undetected-mutations>\n'
        '',
      );
    });

    test('md report', () {
      // deterministic: the fixed 23-character timestamp keeps the table
      // offsets below stable. The live clock renders 23 or 26 characters
      // depending on whether the millisecond field is zero, and that
      // 3-character shift is what turned this slice red in the `Dart`
      // coverage run on 7010126.
      final md = createMarkdownReport(reporter, null, true);
      // The deterministic timestamp is 3 characters shorter than the
      // 26-character wall-clock string the fixture offsets were measured
      // against.
      int fixed(int measuredOnWallClock) => measuredOnWallClock - 3;
      final end1 = versionOffset(86);
      final start2 = fixed(versionOffset(113));
      final end2 = fixed(versionOffset(307));
      expect(md.substring(0, end1), mdString.substring(0, end1));
      expect(
        md.substring(start2, end2),
        '\n'
        '\n'
        '| Key           | Value                     |\n'
        '| ------------- | ------------------------- |\n'
        '| Rules         | test.xml           |\n'
        '| Mutations     | 5                        |\n'
        '| Elapsed     | ',
      );
      // the elapsed value is deterministic too, so the tail is pinned
      // from the end of the elapsed label instead of a measured offset
      expect(
        md.substring(end2),
        '0:00:00.000000                        |\n'
        '| Timeouts      | 1                        |\n'
        '| Not covered by tests | 2                        |\n'
        '| Undetected    | 4                        |\n'
        '| Undetected%   | 80.00%                        |\n'
        '| Quality Rating | N/A |\n'
        '| Success | false |\n'
        '\n'
        '\n'
        '## Undetected mutations in file : path.dart\n'
        'Line 1:<br>\n'
        '&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(255, 200, 200);">- <span style="background-color: rgb(255, 50, 50);">var x</span> = 0;</span><br>\n'
        '&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(200, 255, 200);">+ <span style="background-color: rgb(50, 255, 50);">var x</span> = a;</span><br>\n'
        '\n'
        '\n',
      );
    });
  });

  group('no data', () {
    final reporter = ReportData(false, MockSystemInteractions());
    reporter.addInputFile('test.xml');
    test('builtin rules', () {
      expect(reporter.builtinRulesAdded, false);
      expect(reporter.success, true);
      expect(reporter.rating, 'N/A');
      reporter.sort();
    });

    test('write command line report', () {
      writeCommandLineReport(reporter, reporter.system);

      final mock = reporter.system as MockSystemInteractions;
      expect(mock.argLine.length, 7);
      expect(mock.argLine[0], '  --- Results ---');
      expect(mock.argLine[1], 'Test group statistics:');
      expect(
        mock.argLine[2],
        '\nTotal tests: 0\nUndetected Mutations: 0 (0.00%)',
      );
      expect(mock.argLine[3], 'Timeouts: 0');
      expect(mock.argLine[4], 'Not covered by tests: 0');
      expect(mock.argLine[5].substring(0, 16), 'Elapsed: 0:00:00');
      expect(mock.argLine[6], 'Success: true, Quality rating: N/A');
    });

    test('detection numbers', () {
      expect(reporter.foundMutations, 0);
      expect(reporter.totalMutations, 0);
      expect(reporter.totalTimeouts, 0);
      expect(reporter.undetectedMutations, 0);
    });

    test('detection fractions', () {
      expect(reporter.detectedFraction, closeTo(100.0, 0.0001));
      expect(reporter.undetectedFraction, closeTo(0.0, 0.0001));
      expect(reporter.timeoutFraction, closeTo(0.0, 0.0001));
    });

    test('XML report', () {
      final xml = createXMLReport(reporter);
      // exclude execution time
      expect(
        xml.substring(0, versionOffset(137)),
        xmlReportString.substring(0, versionOffset(137)),
      );
      expect(
        xml.substring(versionOffset(149)),
        xmlReportString.substring(versionOffset(149)),
      );
    });

    test('md report', () {
      // deterministic: fixed timestamp and zero elapsed, so the whole
      // header is byte-stable (the live clock's length class varies).
      final md = createMarkdownReport(reporter, null, true);
      expect(
        md,
        '# Mutation report\n'
        'This is a mutation report generated by ${mutationTestVersion()}\n'
        '\n'
        '1970-01-01 00:00:00.000\n'
        '\n'
        '| Key           | Value                     |\n'
        '| ------------- | ------------------------- |\n'
        '| Rules         | test.xml           |\n'
        '| Mutations     | 0                        |\n'
        '| Elapsed     | 0:00:00.000000                        |\n'
        '| Timeouts      | 0                        |\n'
        '| Not covered by tests | 0                        |\n'
        '| Undetected    | 0                        |\n'
        '| Undetected%   | 0.00%                        |\n'
        '| Quality Rating | N/A |\n'
        '| Success | true |\n'
        '\n'
        '\n',
      );
    });
  });

  group('Write Reports', () {
    test('md', () {
      final data = createTestData();
      expect(data.foundAll, false);
      writeMarkdownReport('fake_dir', data, data.system, deterministic: true);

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
      expect(data.foundAll, false);
      writeJUnitReport('fake_dir', data, data.system);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 1);
      expect(mock.argPaths[0], 'fake_dir/mutation-test.junit.xml');
      expect(mock.argTexts.length, 1);
      expect(mock.argTexts[0].length >= 1039, true);
    });

    test('xunit', () {
      final data = createTestData();
      expect(data.foundAll, false);
      writeXUnitReport('fake_dir', data, data.system);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 1);
      expect(mock.argPaths[0], 'fake_dir/mutation-test.xunit.xml');
      expect(mock.argTexts.length, 1);
      expect(mock.argTexts[0].length >= 839, true);
    });

    test('xml', () {
      final data = createTestData();
      expect(data.foundAll, false);
      writeXMLReport('fake_dir', data, data.system);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 1);
      expect(mock.argPaths[0], 'fake_dir/mutation-test-report.xml');
      expect(mock.argTexts.length, 1);
      expect(mock.argTexts[0].length, versionOffset(398));
    });

    test('html', () {
      final data = createTestData();
      expect(data.foundAll, false);
      writeHTMLReport('fake_dir', data, data.system);

      final mock = data.system as MockSystemInteractions;

      expect(mock.argPaths.length, 2);
      expect(mock.argPaths[0], 'fake_dir/mutation-test-report.html');
      expect(mock.argPaths[1], 'fake_dir/path.dart.html');
      expect(mock.argTexts.length, 2);
      expect(mock.argTexts[0].length, versionOffset(8167));
      expect(mock.argTexts[1].length, versionOffset(9041));
    });

    group('XML escaping', () {
      test('escapes quotes and angle brackets in document and file name attributes', () {
        final reporter = ReportData(true, MockSystemInteractions());
        reporter.addInputFile('a&b<c>"d.xml');
        reporter.startFileTest('e<f>&g.dart', 'var x = 0;\n');
        reporter.addTestReport(
          'e<f>&g.dart',
          MutatedLine(1, 0, 5, 'var x = 0;', 'var x = -0;', Mutation(0, '0')),
          TestReport(TestResult.Detected),
        );
        final xml = createXMLReport(reporter);
        expect(xml.contains('document="a&amp;b&lt;c&gt;&quot;d.xml"'), true);
        expect(xml.contains('name="e&lt;f&gt;&amp;g.dart"'), true);
        expect(xml.contains('document="a&b<c>"d.xml"'), false);
        expect(xml.contains('name="e<f>&g.dart"'), false);
      });
    });
  });
}

final xmlReportString =
    '<?xml version="1.0" encoding="UTF-8"?>\n'
    '<undetected-mutations>\n'
    '<program-version>${mutationTestVersion()}</program-version>\n'
    '<elapsed>0:00:00.093959</elapsed>\n'
    '<result rating="N/A" success="true"/>\n'
    '<rules>\n'
    '<ruleset document="test.xml"/></rules>\n'
    '</undetected-mutations>\n'
    '';

final mdString =
    '# Mutation report\n'
    'This is a mutation report generated by ${mutationTestVersion()}\n'
    '\n'
    '2022-10-30 16:28:42.481740\n'
    '\n'
    '| Key           | Value                     |\n'
    '| ------------- | ------------------------- |\n'
    '| Rules         | test.xml           |\n'
    '| Mutations     | 0                        |\n'
    '| Elapsed     | 0:00:00.100068                        |\n'
    '| Timeouts      | 0                        |\n'
    '| Not covered by tests | 0                        |\n'
    '| Undetected    | 0                        |\n'
    '| Undetected%   | 0.00%                        |\n'
    '| Quality Rating | N/A |\n'
    '| Success | true |\n'
    '\n'
    '\n'
    '';
