// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:test/test.dart';

import '../core/mock_system_interactions.dart';

void main() {
  final mock = MockSystemInteractions();
  mock.useRealFileSystem = false;
  test('Infer rules - no pubspec', () {
    expect(mock.rvFileContents.length, 0);
    final configuration = Configuration(mock, true);
    configuration.inferCommandsIfEmpty();
    expect(configuration.commands.length, 0);
  });

  test('Infer rules - dart', () {
    mock.rvFileContents['pubspec.yaml'] = 'environment:\n    sdk: "^3.0.0"';
    expect(mock.rvFileContents.length, 1);
    final configuration = Configuration(mock, true);
    configuration.inferCommandsIfEmpty();
    expect(configuration.commands.length, 1);
    expect(configuration.commands[0].original, 'dart test');
  });

  test('Infer rules - flutter', () {
    mock.rvFileContents['pubspec.yaml'] =
        'dependencies:\n    flutter:\n      sdk: flutter';
    expect(mock.rvFileContents.length, 1);
    final configuration = Configuration(mock, true);
    configuration.inferCommandsIfEmpty();
    expect(configuration.commands.length, 1);
    expect(configuration.commands[0].original, 'flutter test');
  });

  test('Infer rules - do nothing', () {
    mock.rvFileContents['pubspec.yaml'] =
        'dependencies:\n    flutter:\n      sdk: flutter';
    expect(mock.rvFileContents.length, 1);
    final configuration = Configuration(mock, true);
    configuration.commands.add(Command('bla', 'bla', []));
    configuration.inferCommandsIfEmpty();
    expect(configuration.commands.length, 1);
    expect(configuration.commands[0].original, 'bla');
  });

  test('Infer rules - commented-out flutter block is still dart (MT-11)', () {
    mock.rvFileContents['pubspec.yaml'] = '''
# flutter:
#   sdk: flutter
environment:
  sdk: "^3.0.0"
''';
    final configuration = Configuration(mock, true);
    configuration.inferCommandsIfEmpty();
    expect(configuration.commands.length, 1);
    expect(configuration.commands[0].original, 'dart test');
  });

  test(
    'Infer rules - flutter mention outside a flutter block is dart (MT-11)',
    () {
      mock.rvFileContents['pubspec.yaml'] = '''
name: my_app
description: >-
  Uses the flutter: prefix in docs and sdk: flutter in a comment.
# sdk: flutter
environment:
  sdk: "^3.0.0"
''';
      final configuration = Configuration(mock, true);
      configuration.inferCommandsIfEmpty();
      expect(configuration.commands.length, 1);
      expect(configuration.commands[0].original, 'dart test');
    },
  );

  test('Infer rules - real flutter block still wins over comments (MT-11)', () {
    mock.rvFileContents['pubspec.yaml'] = '''
# flutter:
#   sdk: flutter
dependencies:
  flutter:
    sdk: flutter
''';
    final configuration = Configuration(mock, true);
    configuration.inferCommandsIfEmpty();
    expect(configuration.commands.length, 1);
    expect(configuration.commands[0].original, 'flutter test');
  });
}
