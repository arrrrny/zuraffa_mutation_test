// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/reports/xml_report.dart';
import 'package:xml/xml.dart' as xml;

import '../core/mock_system_interactions.dart';
import 'create_test_data.dart';

void main() {
  group('writeXMLReport', () {
    test('writes a single xml file under the output path', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeXMLReport('fake_dir', data, system);
      expect(system.argPaths, ['fake_dir/mutation-test-report.xml']);
      expect(system.argTexts, hasLength(1));
    });

    test('the file contents are the createXMLReport output', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      writeXMLReport('fake_dir', data, system);
      final written = system.argTexts[0];
      final direct = createXMLReport(data);
      // Only the volatile <elapsed> value can differ between the two calls.
      expect(
        written.substring(written.indexOf('<result')),
        direct.substring(direct.indexOf('<result')),
      );
      expect(
        written.startsWith('<?xml version="1.0" encoding="UTF-8"?>\n'),
        true,
      );
    });
  });

  group('createXMLReport', () {
    test('with a system the deprecation notice goes through it', () {
      final data = createTestData();
      final system = MockSystemInteractions();
      createXMLReport(data, system);
      expect(system.argLine, hasLength(1));
      expect(system.argLine.single, startsWith('XML reports are deprecated'));
    });

    test('without a system the notice is suppressed', () {
      expect(createXMLReport(createTestData()), isNotEmpty);
    });

    test('starts with the xml declaration and the root element', () {
      final text = createXMLReport(createTestData());
      expect(text, startsWith('<?xml version="1.0" encoding="UTF-8"?>\n'));
      expect(text, contains('<undetected-mutations>'));
      expect(text, endsWith('</undetected-mutations>\n'));
    });

    test('carries the version, elapsed and the rating result', () {
      final text = createXMLReport(createTestData());
      expect(text, contains('<program-version>'));
      expect(text, contains('<elapsed>'));
      expect(text, contains('<result rating="'));
      expect(text, contains(' success="'));
    });

    test('lists every rule input document', () {
      final data = createTestData();
      data.addInputFile('second.xml');
      final text = createXMLReport(data);
      expect(text, contains('<ruleset document="test.xml"/>'));
      expect(text, contains('<ruleset document="second.xml"/>'));
    });

    test(
      'only undetected mutations are written, with line, original and modified',
      () {
        final data = createTestData();
        data.startFileTest('lib/other.dart', 'a\n');
        data.addTestReport(
          'lib/other.dart',
          MutatedLine(2, 0, 1, 'a', 'b', Mutation(0, 'a')),
          TestReport(TestResult.Undetected),
        );
        final text = createXMLReport(data);
        expect(text, contains('<file name="path.dart">'));
        expect(text, contains('<file name="lib/other.dart">'));
        expect(text, contains('<mutation line="1">'));
        expect(text, contains('<mutation line="2">'));
        expect(text, isNot(contains('<mutation line="3">')));
      },
    );

    test('escapes characters that are illegal in attribute values', () {
      final data = ReportData(true, MockSystemInteractions());
      data.addInputFile('a"&<>.xml');
      data.startFileTest('lib/"quoted"&<file>.dart', 'a\n');
      data.addTestReport(
        'lib/"quoted"&<file>.dart',
        MutatedLine(1, 0, 1, 'a', 'b', Mutation(0, 'a')),
        TestReport(TestResult.Undetected),
      );
      final text = createXMLReport(data);
      expect(text, contains('<ruleset document="a&quot;&amp;&lt;&gt;.xml"/>'));
      expect(
        text,
        contains('<file name="lib/&quot;quoted&quot;&amp;&lt;file&gt;.dart">'),
      );
    });

    test('escapes XML-special characters in result rating attribute', () {
      final data = ReportData(true, MockSystemInteractions());
      data.quality.failure = 0.0;
      data.quality.addRating(0.0, 'A&"\'<B>');
      final text = createXMLReport(data);
      expect(text, contains('<result rating="A&amp;&quot;&apos;&lt;B&gt;"'));
      final document = xml.XmlDocument.parse(text);
      final result = document.rootElement.findElements('result').single;
      expect(result.getAttribute('rating'), 'A&"\'<B>');
    });

    test('the document parses as well-formed XML', () {
      final document = xml.XmlDocument.parse(createXMLReport(createTestData()));
      final root = document.rootElement;
      expect(root.name.local, 'undetected-mutations');
      expect(root.findElements('program-version'), hasLength(1));
      expect(
        root.findElements('rules').first.findElements('ruleset'),
        hasLength(1),
      );
      expect(root.findElements('file'), hasLength(1));
      expect(
        root.findElements('file').first.findElements('mutation'),
        hasLength(1),
      );
    });

    test('an empty report still writes the header, an empty rules block and no files', () {
      final text = createXMLReport(ReportData(true, MockSystemInteractions()));
      expect(text, contains('<program-version>'));
      expect(text, contains('<rules>\n</rules>'));
      expect(text, isNot(contains('<file ')));
    });
  });
}
