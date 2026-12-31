// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';
import 'package:test/test.dart';

void main() {
  final text = '''  This is a long string.
  Another line.
  More!
  MORE!
  MOOOOORE!

  Ok, this may be enough lines.
  ''';
  test('Find line number', () {
    expect(findLineFromPosition(text, 45), 3);
  });

  test('Find start of line', () {
    expect(findBeginOfLineFromPosition(text, 45), 41);
  });

  test('Find end of line', () {
    expect(findEndOfLineFromPosition(text, 45), 48);
  });

  test('report file name', () {
    final moo = createReportFileName('input.cpp', 'output', 'html');
    expect(moo, 'output/input-report.html');
  });

  test('findFirstTokenAfterPosition', () {
    expect(findFirstTokenAfterPosition(text, -1, '\n'), 24);
    expect(findFirstTokenAfterPosition(text, text.length + 100, '\n'), -1);
  });

  test('findFirstTokenBeforePosition', () {
    expect(findFirstTokenBeforePosition(text, -1, '\n'), -1);
    expect(findFirstTokenBeforePosition(text, text.length + 100, '\n'), 101);
  });

  test('report file name forward slash', () {
    final moo = createReportFileName('before/input.cpp', 'output', 'html');
    expect(moo, 'output/input-report.html');
  });

  test('report file name backslash', () {
    final moo = createReportFileName('before\\input.cpp', 'output', 'html');
    expect(moo, 'output/input-report.html');
  });

  test('percent string', () {
    final moo = asPercentString(25, 100);
    expect(moo, '25.00%');
  });

  test('convert to xml', () {
    final moo = convertToXML('<&"\'>');
    expect(moo, '&lt;&amp;&quot;&apos;&gt;');
  });

  test('formatDuration', () {
    final moo = formatDuration(Duration(hours: 1));
    expect(moo, '1h 0m 0s');
  });

  test('convertToMarkdown', () {
    final moo = convertToMarkdown('*');
    expect(moo, '\\*');
  });

  test('get directory forward slash', () {
    expect(getDirectory('somefile.cpp'), '');
    expect(getDirectory('path/somefile.cpp'), 'path/');
    expect(getDirectory('more/dirs/path/somefile.cpp'), 'more/dirs/path/');
  });
  test('get directory backslash', () {
    expect(getDirectory('somefile.cpp'), '');
    expect(getDirectory('path\\somefile.cpp'), 'path\\');
    expect(
      getDirectory('more\\dirs\\path\\somefile.cpp'),
      'more\\dirs\\path\\',
    );
  });

  test('create link prefix', () {
    expect(createParentLinkPrefix('somefile.cpp'), './');
    expect(createParentLinkPrefix('path/somefile.cpp'), '../');
    expect(createParentLinkPrefix('more/dirs/path/somefile.cpp'), '../../../');
    expect(createParentLinkPrefix('path\\somefile.cpp'), '../');
    expect(
      createParentLinkPrefix('more\\dirs\\path\\somefile.cpp'),
      '../../../',
    );
  });

  test('report file name 2', () {
    final moo = createReportFileName(
      'input.cpp',
      'output',
      'html',
      removeInputExt: false,
    );
    expect(moo, 'output/input.cpp-report.html');
  });

  test('Escape html chars', () {
    expect(
      escapeCharsForHtml('aa < bb && cc > dd'),
      'aa &lt; bb &amp;&amp; cc &gt; dd',
    );
  });

  // MT-21: the ten pure helpers now live in core/text_helpers.dart; this
  // library re-exports them so every reports/ caller compiles verbatim.
  group('re-exports the core text helpers (MT-21)', () {
    test('every moved helper is reachable through string_helpers.dart', () {
      expect(findLineFromPosition('a\nb', 2), 2);
      expect(findBeginOfLineFromPosition('a\nb', 2), 2);
      expect(findFirstTokenBeforePosition('a\nb', 2, '\n'), 1);
      expect(findFirstTokenAfterPosition('a\nb', 0, '\n'), 1);
      expect(findEndOfLineFromPosition('a\nb', 0), 1);
      expect(asPercentString(1, 4), '25.00%');
      expect(getDirectory('a/b/c.txt'), 'a/b/');
      expect(convertToMarkdown('a*b'), r'a\*b');
      expect(formatDuration(const Duration(seconds: 65)), '1m 5s');
      expect(escapeCharsForHtml('<&>'), '&lt;&amp;&gt;');
    });
  });
}
