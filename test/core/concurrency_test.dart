// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/src/core/concurrency.dart';
import 'package:test/test.dart';

void main() {
  test('concurrency defaults to one', () {
    expect(parseConcurrency(null), 1);
  });

  test('concurrency accepts positive integers', () {
    expect(parseConcurrency('1'), 1);
    expect(parseConcurrency('4'), 4);
    expect(parseConcurrency('16'), 16);
  });

  test('concurrency accepts auto', () {
    expect(parseConcurrency('auto'), Platform.numberOfProcessors);
    expect(Platform.numberOfProcessors, greaterThanOrEqualTo(1));
  });

  test('concurrency rejects invalid values', () {
    for (final value in ['0', '-1', '-4', '', 'x', '2x', '1.5', 'auto1']) {
      expect(parseConcurrency(value), isNull, reason: 'value: "$value"');
    }
  });
}
