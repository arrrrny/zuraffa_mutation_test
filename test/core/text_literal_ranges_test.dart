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

    test('covers operators inside adjacent plain strings', () {
      const source = "final s = 'a+b' 'c-d';\n";
      final ranges = dartNonCodeRanges(source);
      final plus = source.indexOf('+', source.indexOf("'a+b'"));
      final minus = source.indexOf('-', source.indexOf("'c-d'"));
      expect(
        covered(ranges, source, plus),
        isTrue,
        reason: 'the + inside an adjacent plain string must be excluded',
      );
      expect(
        covered(ranges, source, minus),
        isTrue,
        reason: 'the - inside an adjacent plain string must be excluded',
      );
    });

    test('keeps interpolation expressions mutable inside adjacent strings', () {
      const source = "final s = 'a=\${a + b}' ' b=\${c - d}';\n";
      final ranges = dartNonCodeRanges(source);
      final plus = source.indexOf('+', source.indexOf('a + b'));
      final minus = source.indexOf('-', source.indexOf('c - d'));
      expect(
        covered(ranges, source, plus),
        isFalse,
        reason: 'arithmetic inside an interpolation of an adjacent string must stay mutable',
      );
      expect(
        covered(ranges, source, minus),
        isFalse,
        reason: 'arithmetic inside an interpolation of an adjacent string must stay mutable',
      );
    });

    test('covers literal text around interpolations in adjacent strings', () {
      const source = "final s = 'x+y=\${a + b}' ' z-w=\${c - d}';\n";
      final ranges = dartNonCodeRanges(source);
      final litPlus = source.indexOf('+', source.indexOf('x+y'));
      final litMinus = source.indexOf('-', source.indexOf('z-w'));
      expect(
        covered(ranges, source, litPlus),
        isTrue,
        reason: 'literal text around an interpolation in an adjacent string must be excluded',
      );
      expect(
        covered(ranges, source, litMinus),
        isTrue,
        reason: 'literal text around an interpolation in an adjacent string must be excluded',
      );
    });
  });
}
