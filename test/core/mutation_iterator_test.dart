// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:mutation_test/src/core/core.dart';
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
  });
}
