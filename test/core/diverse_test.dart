// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

void main() {
  test('Command - toString', () {
    final cmd = Command('original', 'make', []);
    expect(cmd.toString(), 'Command: "original"');
  });

  test('Command - arguments are unmodifiable', () {
    final cmd = Command('original', 'make', []);
    expect(() => cmd.arguments.add('x'), throwsUnsupportedError);
  });

  test('MutationError - toString', () {
    final err = MutationError('moo');
    expect(err.toString(), 'Error: moo');
  });
}
