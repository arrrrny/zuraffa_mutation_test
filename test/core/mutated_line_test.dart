// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

void main() {
  group('MutatedLine.toHTML', () {
    test('escapes HTML special characters in source code', () {
      const line = 'if (a < b && c > d) List<int> x;';
      final mutated = MutatedLine(
        1,
        4,
        6,
        line,
        line.replaceRange(4, 6, '>='),
        Mutation(0, ''),
      );
      final html = mutated.toHTML();
      expect(
        html,
        isNot(contains('<int>')),
        reason: 'a raw generic must never reach the HTML DOM',
      );
      expect(html, contains('&lt;int&gt;'));
      expect(html, contains('&amp;&amp;'));
    });

    test('escapes the mutated text too', () {
      const line = 'var x = <String, int>{};';
      final mutated = MutatedLine(
        1,
        8,
        24,
        line,
        line.replaceRange(8, 24, '5;'),
        Mutation(0, ''),
      );
      final html = mutated.toHTML();
      expect(html, isNot(contains('<String')));
      expect(html, isNot(contains('<int>')));
    });

    test('escapes double quotes in source code', () {
      const line = 'print("hello");';
      final mutated = MutatedLine(
        1,
        0,
        1,
        line,
        line.replaceRange(0, 1, 'P'),
        Mutation(0, ''),
      );
      final html = mutated.toHTML();
      expect(
        html,
        contains('&quot;hello&quot;'),
        reason: 'quotes must be escaped as HTML entities',
      );
      expect(html, isNot(contains('"hello"')));
    });
  });

  group('MutatedLine.toMarkdown', () {
    test('escapes * from the per-span markdown escape (MT-15)', () {
      // A `*` in the mutated line must reach the markdown report as `\*`.
      // The escaping happens in convertToMarkdown per span; the trailing
      // replaceAll('*', '\*') on the joined string was a no-op because '\*'
      // is literally '*' in Dart. (toMarkdown intentionally differs from
      // toHTML here: the HTML report keeps the raw '*', the markdown report
      // escapes it.)
      const line = 'var x = a * b;';
      final mutated = MutatedLine(
        1,
        0,
        13,
        line,
        line.replaceRange(10, 11, '/'),
        Mutation(0, ''),
      );
      final markdown = mutated.toMarkdown();
      expect(markdown, contains(r'a \* b'));
      expect(markdown, isNot(contains('a * b')));
      expect(mutated.toHTML(), contains('a * b'));
    });
  });
}
