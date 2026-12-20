// Copyright 2026, arrrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/version.dart';

void main() {
  test(
    'mutationTestVersion() reports the version declared in pubspec.yaml',
    () {
      final versionLine = File('pubspec.yaml')
          .readAsLinesSync()
          .firstWhere((line) => line.startsWith('version:'));
      final declared = versionLine.split(':')[1].trim();
      expect(mutationTestVersion(), 'mutation-test version: $declared');
    },
  );
}
