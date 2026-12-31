// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/configuration/builtin_rules.dart';

void main() {
  group('builtin sample XML', () {
    test('documents every engine mode incl. ast-resolved (MT-12)', () {
      // `fullXMLFile()` is what `-s` prints; its <engine> block must describe
      // every mode the CLI accepts so users can discover `ast-resolved` from
      // the sample alone.
      final sample = fullXMLFile();
      final engineBlock = sample.substring(
        sample.indexOf('<!-- Selects the mutation engine'),
        sample.indexOf('<engine mode="regex">'),
      );
      expect(engineBlock, contains('regex (default)'));
      expect(engineBlock, contains('ast parses Dart files'));
      expect(engineBlock, contains('ast-resolved'));
      expect(
        engineBlock,
        contains('AnalysisContextCollection'),
        reason: 'the sample must say what ast-resolved adds over ast',
      );
    });
  });
}
