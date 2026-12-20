// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

void main() {
  group('MutationIterator', () {
    test('yields distinct MutatedCode instances per iteration', () {
      final mutation = Mutation(0, RegExp('foo'));
      mutation.replacements.add(LiteralReplacement('bar'));
      mutation.replacements.add(LiteralReplacement('baz'));
      final collected = mutation.allMutations('foo foo', [], []).toList();
      expect(collected.length, 4); // 2 matches x 2 replacements
      expect(
        collected.map((m) => m.text).toSet().length,
        4,
        reason: 'every iteration must keep its own text',
      );
      expect(collected.map((m) => m.line.line).toSet().length, 1);
      for (var i = 0; i < collected.length - 1; i++) {
        expect(
          identical(collected[i], collected[i + 1]),
          isFalse,
          reason: 'instances must not alias',
        );
      }
    });

    test('skips zero-width newline matches like countMutationsFor', () {
      // `x*` produces zero-width matches on the newline characters, which the
      // line mapping cannot represent - both discovery paths must skip them.
      final text = 'ax\nbx\ny';
      final mutation = Mutation(0, RegExp('x*'));
      mutation.replacements.add(LiteralReplacement('y'));
      final collected = mutation.allMutations(text, [], []).toList();
      expect(
        collected.length,
        countMutationsFor(mutation, text, [], []),
        reason: 'iterator and count must agree on zero-width-capable rules',
      );
      for (final m in collected) {
        final match = m.match!;
        final degenerate =
            match.start == match.end &&
            match.start < text.length &&
            text[match.start] == '\n';
        expect(degenerate, isFalse, reason: 'skipped match reached the line');
      }
    });
  });
}
