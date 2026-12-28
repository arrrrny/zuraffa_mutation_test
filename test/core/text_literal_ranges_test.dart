// Copyright 2026, domohuhn.
// License: BSD-3-Clause.
// See LICENSE for the full text.

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';
import 'package:zuraffa_mutation_test/src/core/text_literal_ranges.dart';

bool covered(List<Range> ranges, String source, int position) =>
    ranges.any((r) => r.isInRange(source, position));

void main() {
  group('dartNonCodeRanges', () {
    test('covers operators inside plain string literals', () {
      const source = "const dash = '-';\nconst slash = '/';\n";
      final ranges = dartNonCodeRanges(source);
      final dash = source.indexOf('-', source.indexOf("'-'"));
      final slash = source.indexOf('/', source.indexOf("'/'"));
      expect(
        covered(ranges, source, dash),
        isTrue,
        reason: 'the `-` inside the string \'-\' must be excluded',
      );
      expect(
        covered(ranges, source, slash),
        isTrue,
        reason: 'the `/` inside the string \'/\' must be excluded',
      );
    });

    test('covers raw strings (the RegExp(r"...") case from the issue)', () {
      // The issue's regex mutants are RegExp(r'^\/+') — a raw string.
      const source = r"final re = r'a+b';";
      final ranges = dartNonCodeRanges(source);
      final plus = source.indexOf('+', source.indexOf('r\''));
      expect(
        covered(ranges, source, plus),
        isTrue,
        reason: 'the `+` inside the raw string must be excluded',
      );
    });

    test('excludes interpolation literal text but not the expression', () {
      const source = "String f() => 'x\${1 + 2}/y';\n";
      final ranges = dartNonCodeRanges(source);
      final exprPlus = source.indexOf('+', source.indexOf('1 + 2'));
      final slash = source.indexOf('/', source.indexOf('/y'));
      expect(
        covered(ranges, source, exprPlus),
        isFalse,
        reason: 'arithmetic inside a string interpolation must stay mutable',
      );
      expect(
        covered(ranges, source, slash),
        isTrue,
        reason: 'literal text after the interpolation must be excluded',
      );
    });

    test('does not exclude real arithmetic', () {
      const source = 'int add(int a, int b) => a + b;\n';
      final ranges = dartNonCodeRanges(source);
      final plus = source.indexOf('+', source.indexOf('a + b'));
      expect(
        covered(ranges, source, plus),
        isFalse,
        reason: 'real arithmetic must remain mutable',
      );
    });

    test('handles a file with no string literals', () {
      const source =
          'int add(int a, int b) => a + b;\nint mul(int a, int b) => a * b;\n';
      final ranges = dartNonCodeRanges(source);
      expect(ranges, isEmpty);
    });
  });
}
