// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/file_mutation_index.dart';
import 'package:zuraffa_mutation_test/src/core/mutated_line.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/core/replacements.dart';
import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';
import 'package:test/test.dart';

void main() {
  group('index-backed line lookup parity (#29)', () {
    final text =
        '${List.generate(5000, (i) => 'int v$i = $i; // line ${i + 1}').join('\n')}\n';

    test('createMutatedLine line numbers match findLineFromPosition', () {
      final index = LineIndex(text);
      final mut = Mutation(0, 'v');
      mut.replacements.add(LiteralReplacement('w'));
      for (var offset = 0; offset < text.length; offset += 97) {
        final mutated = text.replaceRange(offset, offset + 1, 'w');
        final line = createMutatedLine(
          offset,
          offset + 1,
          text,
          mutated,
          mut,
          lineIndex: index,
        );
        // replicate the original formula: the line number is bumped by one
        // when the match starts on a newline character.
        var naive = findLineFromPosition(text, offset);
        final naiveStart = findBeginOfLineFromPosition(text, offset);
        if (offset + 1 == naiveStart) {
          naive += 1;
        }
        expect(line.line, naive, reason: 'offset $offset');
      }
    });

    test('createMutatedLine endLine matches naive on multi-line mutations', () {
      final index = LineIndex(text);
      final newlineOffsets = [
        for (var i = 0; i < text.length; i++)
          if (text[i] == '\n') i,
      ];
      final mut = Mutation(0, 'v0');
      mut.replacements.add(LiteralReplacement('w'));
      for (var i = 0; i + 1 < newlineOffsets.length; i += 400) {
        final start = newlineOffsets[i] - 3;
        final end = newlineOffsets[i + 1] + 3;
        if (start < 0 || end > text.length) continue;
        final mutated = text.replaceRange(start, end, 'w');
        final line = createMutatedLine(
          start,
          end,
          text,
          mutated,
          mut,
          lineIndex: index,
        );
        final expectedEnd = end > start
            ? findLineFromPosition(text, end - 1)
            : findLineFromPosition(text, start);
        expect(line.lineEnd, expectedEnd, reason: 'span $start..$end');
      }
    });
  });
}
