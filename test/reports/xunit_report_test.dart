// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/reports/xunit_report.dart';
import 'package:xml/xml.dart' as xml;

import '../core/mock_system_interactions.dart';
import 'create_test_data.dart';

void main() {
  group('writeXUnitReport / writeJUnitReport', () {
    test('xunit writes a single file with the xunit.xml extension', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeXUnitReport('fake_dir', data, system);
      expect(system.argPaths, ['fake_dir/mutation-test.xunit.xml']);
      expect(system.argTexts, hasLength(1));
    });

    test('junit writes a single file with the junit.xml extension', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeJUnitReport('fake_dir', data, system);
      expect(system.argPaths, ['fake_dir/mutation-test.junit.xml']);
      expect(system.argTexts, hasLength(1));
    });

    test('the written xunit contents equal createXUnitReport(data, false)', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeXUnitReport('fake_dir', data, system, deterministic: true);
      expect(
        system.argTexts[0],
        createXUnitReport(data, false, deterministic: true),
      );
    });

    test('the written junit contents equal createXUnitReport(data, true)', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeJUnitReport('fake_dir', data, system, deterministic: true);
      expect(
        system.argTexts[0],
        createXUnitReport(data, true, deterministic: true),
      );
    });
  });

  group('createXUnitReport', () {
    test('conformToJUnit=false omits the junit-only elements', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(createTestData(), false),
      );
      final suite = document.rootElement.findElements('testsuite').single;
      expect(suite.findElements('properties'), isEmpty);
      expect(suite.findElements('system-out'), isEmpty);
      expect(suite.findElements('system-err'), isEmpty);
    });

    test('conformToJUnit=true adds properties, system-out and system-err', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(createTestData(), true),
      );
      final suite = document.rootElement.findElements('testsuite').single;
      final properties = suite.findElements('properties').single;
      expect(
        properties.findElements('property').map((p) => p.getAttribute('name')),
        ['test_runner', 'version'],
      );
      expect(
        properties.findElements('property').first.getAttribute('value'),
        'mutation_test',
      );
      expect(suite.findElements('system-out'), hasLength(1));
      expect(suite.findElements('system-err'), hasLength(1));
    });

    test('the suite attributes count tests, failures and errors', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(createTestData(), false),
      );
      final suite = document.rootElement.findElements('testsuite').single;
      expect(suite.getAttribute('tests'), '3');
      expect(suite.getAttribute('failures'), '1');
      expect(suite.getAttribute('errors'), '1');
      expect(suite.getAttribute('id'), '0');
      expect(suite.getAttribute('name'), 'NamelessMutationRule-0');
      expect(suite.getAttribute('package'), 'NamelessMutationRule-0');
    });

    test('deterministic output normalizes timestamp, hostname and times', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(createTestData(), false, deterministic: true),
      );
      final suite = document.rootElement.findElements('testsuite').single;
      expect(suite.getAttribute('timestamp'), '1970-01-01T00:00:00');
      expect(suite.getAttribute('hostname'), 'localhost');
      expect(suite.getAttribute('time'), '0.0');
      final testcase = suite.findElements('testcase').first;
      expect(testcase.getAttribute('time'), '0.0');
    });

    test('non-deterministic output keeps a live timestamp', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(createTestData(), false),
      );
      final suite = document.rootElement.findElements('testsuite').single;
      expect(
        suite.getAttribute('timestamp'),
        matches(RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}')),
      );
    });

    test('each verdict maps to its own child element', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(createTestDataWithNotCovered(), false),
      );
      final cases = document.rootElement.findAllElements('testcase');
      expect(
        cases.where((c) => c.findElements('failure').isNotEmpty),
        hasLength(1),
      );
      expect(
        cases.where((c) => c.findElements('error').isNotEmpty),
        hasLength(3),
      );
      expect(
        cases.where(
          (c) => c
              .findElements('error')
              .any((e) => e.getAttribute('type') == 'timeout'),
        ),
        hasLength(1),
      );
      expect(
        cases.where(
          (c) => c
              .findElements('error')
              .any((e) => e.getAttribute('type') == 'not covered by tests'),
        ),
        hasLength(2),
      );
    });

    test('a detected mutant with a killing test carries system-out', () {
      final data = ReportData(true, MockSystemInteractions());
      data.startFileTest('path.dart', 'a\n');
      data.addTestReport(
        'path.dart',
        MutatedLine(1, 0, 1, 'a', 'b', Mutation(0, 'a')),
        TestReport(TestResult.Detected, killingTest: 'kills it'),
      );
      final document = xml.XmlDocument.parse(createXUnitReport(data, false));
      final output = document.rootElement.findAllElements('system-out');
      expect(output.map((e) => e.innerText), ['Killed by test: kills it']);
    });

    test('a detected mutant without a killing test has no system-out', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(createTestData(), false),
      );
      final detected = document.rootElement
          .findAllElements('testcase')
          .where(
            (c) =>
                c.findElements('failure').isEmpty &&
                c.findElements('error').isEmpty,
          );
      expect(detected, hasLength(1));
      expect(detected.first.findElements('system-out'), isEmpty);
    });

    test('testcase names encode line, rule and replacement index', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(createTestData(), false),
      );
      final names = document.rootElement
          .findAllElements('testcase')
          .map((c) => c.getAttribute('name'));
      expect(names, everyElement(startsWith('Line1_')));
      expect(names, contains('Line1_NamelessMutationRule-0_0'));
      expect(names, contains('Line1_testId_0'));
    });

    test('an empty report produces one testsuites root with no suites', () {
      final document = xml.XmlDocument.parse(
        createXUnitReport(ReportData(true, MockSystemInteractions()), false),
      );
      expect(document.rootElement.name.local, 'testsuites');
      expect(document.rootElement.findElements('testsuite'), isEmpty);
    });

    test('two different rules produce two suites', () {
      final data = ReportData(true, MockSystemInteractions());
      data.startFileTest('path.dart', 'a\n');
      data.addTestReport(
        'path.dart',
        MutatedLine(1, 0, 1, 'a', 'b', Mutation(0, 'a')),
        TestReport(TestResult.Undetected),
      );
      data.addTestReport(
        'path.dart',
        MutatedLine(1, 0, 1, 'a', 'c', Mutation(1, 'a')),
        TestReport(TestResult.Undetected),
      );
      final document = xml.XmlDocument.parse(createXUnitReport(data, false));
      expect(document.rootElement.findElements('testsuite'), hasLength(2));
    });
  });
}
