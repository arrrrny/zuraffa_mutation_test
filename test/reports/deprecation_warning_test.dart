// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/reports/markdown_report.dart';
import 'package:zuraffa_mutation_test/src/reports/xml_report.dart';
import 'package:test/test.dart';

import '../core/mock_system_interactions.dart';
import 'create_test_data.dart';

void main() {
  group('legacy report deprecation warnings', () {
    test(
      'the markdown warning goes through the injected SystemInteractions',
      () {
        final data = createTestData();
        final mock = data.system as MockSystemInteractions;

        createMarkdownReport(data, mock);

        expect(
          mock.argLine.any(
            (line) => line.contains('Markdown reports are deprecated'),
          ),
          isTrue,
          reason:
              'the warning must be written via SystemInteractions.writeLine',
        );
      },
    );

    test('--quiet suppresses the markdown deprecation warning', () {
      final data = createTestData();
      final out = StringBuffer();

      createMarkdownReport(data, SystemInteractions(false, true, out: out));

      expect(out.toString(), isEmpty);
    });

    test('without --quiet the markdown deprecation warning is written', () {
      final data = createTestData();
      final out = StringBuffer();

      createMarkdownReport(data, SystemInteractions(false, false, out: out));

      expect(out.toString(), contains('Markdown reports are deprecated'));
    });

    test('the XML warning goes through the injected SystemInteractions', () {
      final data = createTestData();
      final mock = data.system as MockSystemInteractions;

      createXMLReport(data, mock);

      expect(
        mock.argLine.any((line) => line.contains('XML reports are deprecated')),
        isTrue,
        reason: 'the warning must be written via SystemInteractions.writeLine',
      );
    });

    test('--quiet suppresses the XML deprecation warning', () {
      final data = createTestData();
      final out = StringBuffer();

      createXMLReport(data, SystemInteractions(false, true, out: out));

      expect(out.toString(), isEmpty);
    });

    test('without --quiet the XML deprecation warning is written', () {
      final data = createTestData();
      final out = StringBuffer();

      createXMLReport(data, SystemInteractions(false, false, out: out));

      expect(out.toString(), contains('XML reports are deprecated'));
    });
  });
}
