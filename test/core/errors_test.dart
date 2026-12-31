// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';

void main() {
  group('MutationError', () {
    test('carries its cause and prints it with a prefix', () {
      final error = MutationError('something went wrong');
      expect(error.cause, 'something went wrong');
      expect(error.toString(), 'Error: something went wrong');
    });

    test('is an Exception, so it is caught by generic exception handlers', () {
      Object? caught;
      try {
        throw MutationError('boom');
      } on Exception catch (e) {
        caught = e;
      }
      expect(caught, isA<MutationError>());
      expect((caught as MutationError).cause, 'boom');
    });

    test('cause is mutable and toString follows a later change', () {
      final error = MutationError('first');
      error.cause = 'second';
      expect(error.cause, 'second');
      expect(error.toString(), 'Error: second');
    });

    test('toString keeps an empty cause readable', () {
      expect(MutationError('').toString(), 'Error: ');
    });

    test('two instances with the same cause are not identical', () {
      expect(MutationError('x'), isNot(same(MutationError('x'))));
      expect(MutationError('x').cause, MutationError('x').cause);
    });
  });
}
