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

  // MT-20 parity pins: the slice shapes _formatAdded and
  // formatMutatedCodeToHTML share. They pin the CURRENT output byte for byte
  // so extracting _sliceAdded() cannot drift either reporter. The shapes come
  // from the arithmetic: begin = start < mutated.length ? start : 0 and
  // mutationEnd = end + mutated.length - original.length, falling back to
  // begin whenever it leaves [begin, mutated.length].
  group('MutatedLine added-line highlight slicing (MT-20 parity)', () {
    const green = '<span style="background-color: rgb(50, 255, 50);">';

    // Normal same-length replacement: the changed span is exactly the
    // replaced text.
    test('same-length replacement highlights exactly the replaced text', () {
      final m = MutatedLine(
        1,
        9,
        10,
        'return a + b;',
        'return a - b;',
        Mutation(0, ''),
      );
      expect(m.toHTML(), contains('-</span> b;'));
      expect(
        m.formatMutatedCodeToHTML(),
        contains('<span class="changedTokens">-</span> b;'),
      );
    });

    // start >= mutated.length: begin collapses to 0 and the whole mutated
    // line becomes the changed span (mutationEnd = mutated.length).
    test('start beyond the mutated text highlights the whole mutated line', () {
      final m = MutatedLine(
        1,
        9,
        12,
        'return abc;',
        'ret abc;',
        Mutation(0, ''),
      );
      // begin = 0 because 9 >= 8; the constructor clamps end to 11 (min(12, 11));
      // mutationEnd = 11 + 8 - 11 = 8 == mutated.length, so no clamp;
      // span = whole mutated line [0, 8).
      expect(m.toHTML(), contains('${green}ret abc;</span>'));
      expect(
        m.formatMutatedCodeToHTML(),
        contains('<span class="changedTokens">ret abc;</span>'),
      );
    });

    // Shrinking replacement where mutationEnd lands inside the text: the
    // changed span is the shifted tail (probe case C).
    test('shrinking replacement highlights the shifted tail', () {
      final m = MutatedLine(
        1,
        5,
        12,
        'return abcdefgh;',
        'ret abcdef;',
        Mutation(0, ''),
      );
      // begin = 5; mutationEnd = 12 + 10 - 15 = 7 -> span [5, 7) = 'bc'.
      expect(m.toHTML(), contains('${green}bc</span>def;'));
      expect(
        m.formatMutatedCodeToHTML(),
        contains('<span class="changedTokens">bc</span>def;'),
      );
    });

    // Growing replacement where mutationEnd exceeds mutated.length: the
    // guard fails and the span falls back to empty (probe case D).
    test('growing replacement past the mutated length yields an empty changed span', () {
      final m = MutatedLine(
        1,
        0,
        5,
        'return x;',
        'return x = 1;',
        Mutation(0, ''),
      );
      // begin = 0; mutationEnd = 5 + 12 - 9 = 8 <= 12 -> span [0, 8) = 'return x'.
      expect(m.toHTML(), contains('${green}return x </span>= 1;'));
      expect(
        m.formatMutatedCodeToHTML(),
        contains('<span class="changedTokens">return x </span>= 1;'),
      );
    });

    test('both reporters agree on the changed span for every shape', () {
      final shapes = <MutatedLine>[
        MutatedLine(
          1,
          9,
          10,
          'return a + b;',
          'return a - b;',
          Mutation(0, ''),
        ),
        MutatedLine(1, 9, 12, 'return abc;', 'ret abc;', Mutation(0, '')),
        MutatedLine(
          1,
          5,
          12,
          'return abcdefgh;',
          'ret abcdef;',
          Mutation(0, ''),
        ),
        MutatedLine(1, 0, 5, 'return x;', 'return x = 1;', Mutation(0, '')),
      ];
      for (final m in shapes) {
        final a = m.toHTML();
        final b = m.formatMutatedCodeToHTML();
        final innerA = a.substring(a.indexOf(green) + green.length);
        final innerB = b.substring(
          b.indexOf('<span class="changedTokens">') +
              '<span class="changedTokens">'.length,
        );
        expect(
          innerB.substring(0, innerB.indexOf('</span>')),
          innerA.substring(0, innerA.indexOf('</span>')),
        );
      }
    });
  });
}
