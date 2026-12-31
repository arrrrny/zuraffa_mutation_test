// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/text_helpers.dart';

/// The definition home of the ten pure helpers core/ uses (MT-21). They moved
/// here from reports/string_helpers.dart, which re-exports them; these pins
/// hold the behaviour at the new home so the move is a pure relocation.
void main() {
  const text = 'int a = 1;\nint b = 2;\nint c = 3;';

  test('core/text_helpers (MT-21) line helpers agree on a 3-line text', () {
    expect(findLineFromPosition(text, text.length), 3);
    expect(findBeginOfLineFromPosition(text, 10), 11);
    expect(findEndOfLineFromPosition(text, 0), 10);
    expect(findFirstTokenBeforePosition(text, text.length, 'int'), 22);
    expect(findFirstTokenAfterPosition(text, 0, 'b ='), 15);
  });

  test('core/text_helpers (MT-21) formatting helpers', () {
    expect(asPercentString(1, 4), '25.00%');
    expect(formatDuration(const Duration(minutes: 1, seconds: 30)), '1m 30s');
    expect(formatDuration(const Duration(hours: 101)), '100+h');
    expect(escapeCharsForHtml('<&>'), '&lt;&amp;&gt;');
    expect(convertToMarkdown('a*b'), r'a\*b');
  });

  test('core/text_helpers (MT-21) getDirectory handles both separators', () {
    expect(getDirectory('/a/b/c.dart'), '/a/b/');
    expect(getDirectory(r'C:\x\y.dart'), r'C:\x\');
    expect(getDirectory('c.dart'), '');
  });
}
