// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/mutant_plan.dart';

void main() {
  const descriptor = MutantDescriptor('lib/a.dart', 3, 10, 14, 1, 2);

  group('MutantDescriptor', () {
    test('exposes every positional value through its final fields', () {
      expect(descriptor.filePath, 'lib/a.dart');
      expect(descriptor.ruleIndex, 3);
      expect(descriptor.matchStart, 10);
      expect(descriptor.matchEnd, 14);
      expect(descriptor.replacementIndex, 1);
      expect(descriptor.line, 2);
    });

    test('is const-constructible and usable in a const list', () {
      const plan = MutantPlan([descriptor], 1);
      expect(plan.mutants, hasLength(1));
      expect(plan.totalCount, 1);
    });

    test('accepts zero and negative-free offsets without validation', () {
      const zero = MutantDescriptor('', 0, 0, 0, 0, 1);
      expect(zero.filePath, isEmpty);
      expect(zero.matchStart, 0);
      expect(zero.matchEnd, 0);
    });
  });

  group('MutantPlan', () {
    test('keeps the mutant order as planned', () {
      const second = MutantDescriptor('lib/a.dart', 0, 20, 24, 0, 5);
      const third = MutantDescriptor('lib/b.dart', 1, 0, 2, 0, 1);
      const plan = MutantPlan([descriptor, second, third], 3);
      expect(plan.mutants.map((m) => m.matchStart), [10, 20, 0]);
      expect(plan.mutants.map((m) => m.filePath), [
        'lib/a.dart',
        'lib/a.dart',
        'lib/b.dart',
      ]);
    });

    test('an empty plan has no mutants and a zero count', () {
      const plan = MutantPlan([], 0);
      expect(plan.mutants, isEmpty);
      expect(plan.totalCount, 0);
    });

    test('totalCount is independent of the list length', () {
      const plan = MutantPlan([descriptor], 42);
      expect(plan.mutants, hasLength(1));
      expect(plan.totalCount, 42);
    });
  });
}
