// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';
import 'package:test/test.dart';

import '../core/mock_system_interactions.dart';

void main() {
  final mock = MockSystemInteractions();

  // --- Issue #131: numeric XML attributes must throw typed MutationError
  // instead of a raw FormatException / PathNotFoundException, and inferred
  // commands must follow defaultCommandTimeout (600s default, or
  // default-timeout-seconds). See issue #131.

  test('Input error - non-numeric version throws MutationError', () {
    final configuration = Configuration(mock, true);
    expect(
      () => configuration.parseXMLString('<mutations version="abc"/>'),
      throwsA(isA<MutationError>()),
    );
  });

  test('Input error - non-numeric command timeout throws MutationError', () {
    final configuration = Configuration(mock, true);
    expect(
      () => configuration.parseXMLString('''
<mutations version="1.2">
  <commands><command timeout="abc">dart test</command></commands>
</mutations>'''),
      throwsA(isA<MutationError>()),
    );
  });

  test('Input error - zero command timeout throws MutationError', () {
    final configuration = Configuration(mock, true);
    expect(
      () => configuration.parseXMLString('''
<mutations version="1.2">
  <commands><command timeout="0">dart test</command></commands>
</mutations>'''),
      throwsA(isA<MutationError>()),
    );
  });

  test('Input error - negative command timeout throws MutationError', () {
    final configuration = Configuration(mock, true);
    expect(
      () => configuration.parseXMLString('''
<mutations version="1.2">
  <commands><command timeout="-1">dart test</command></commands>
</mutations>'''),
      throwsA(isA<MutationError>()),
    );
  });

  test('Input error - non-numeric line range throws MutationError', () {
    final configuration = Configuration(mock, true);
    expect(
      () => configuration.parseXMLString('''
<mutations version="1.2">
  <exclude><lines begin="x" end="5"/></exclude>
</mutations>'''),
      throwsA(isA<MutationError>()),
    );
  });

  test('Input error - line range end before begin throws MutationError', () {
    final configuration = Configuration(mock, true);
    expect(
      () => configuration.parseXMLString('''
<mutations version="1.2">
  <exclude><lines begin="10" end="5"/></exclude>
</mutations>'''),
      throwsA(isA<MutationError>()),
    );
  });

  test('Input error - non-numeric threshold failure throws MutationError', () {
    final configuration = Configuration(mock, true);
    expect(
      () => configuration.parseXMLString('''
<mutations version="1.2">
  <threshold failure="nope"/>
</mutations>'''),
      throwsA(isA<MutationError>()),
    );
  });

  test('Input error - non-numeric rating over throws MutationError', () {
    final configuration = Configuration(mock, true);
    expect(
      () => configuration.parseXMLString('''
<mutations version="1.2">
  <threshold failure="0.5">
    <rating over="nope" name="low"/>
  </threshold>
</mutations>'''),
      throwsA(isA<MutationError>()),
    );
  });

  test(
    'Input error - missing wildcard base directory throws MutationError',
    () {
      // Real filesystem: the directory does not exist, so the unfixed code
      // leaks a raw PathNotFoundException from listDirectoryContents, and the
      // fixed code throws a typed MutationError (issue #131).
      final wildMock = MockSystemInteractions();
      final configuration = Configuration(wildMock, true);
      expect(
        () => configuration.parseXMLString('''
<mutations version="1.2">
  <files><file>nonexistent-dir-131/*.dart</file></files>
</mutations>'''),
        throwsA(isA<MutationError>()),
      );
    },
  );

  test('inferred command timeout uses the 600s default', () {
    final inferredMock = MockSystemInteractions();
    inferredMock.useRealFileSystem = false;
    inferredMock.rvFileContents['pubspec.yaml'] =
        'environment:\n    sdk: "^3.0.0"';
    inferredMock.rvFileContents['example/source.dart'] = 'void main() {}';
    final configuration = Configuration(inferredMock, true);
    configuration.parseXMLString('''
<mutations version="1.2">
  <files><file>example/source.dart</file></files>
  <rules><literal text="one"><mutation text="uno"/></literal></rules>
</mutations>''');
    configuration.inferCommandsIfEmpty();
    expect(configuration.commands.single.timeout, const Duration(seconds: 600));
  });

  test('inferred command follows default-timeout-seconds', () {
    final inferredMock = MockSystemInteractions();
    inferredMock.useRealFileSystem = false;
    inferredMock.rvFileContents['pubspec.yaml'] =
        'environment:\n    sdk: "^3.0.0"';
    inferredMock.rvFileContents['example/source.dart'] = 'void main() {}';
    final configuration = Configuration(inferredMock, true);
    configuration.parseXMLString('''
<mutations version="1.2" default-timeout-seconds="7">
  <files><file>example/source.dart</file></files>
  <rules><literal text="one"><mutation text="uno"/></literal></rules>
</mutations>''');
    configuration.inferCommandsIfEmpty();
    expect(configuration.commands.single.timeout, const Duration(seconds: 7));
  });

  test('expected/expected-return still accept any integer (guardrail)', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString('''
<mutations version="1.2">
  <commands>
    <command expected="-1">make</command>
    <command expected-return="-2">make</command>
  </commands>
</mutations>''');
    expect(configuration.commands[0].expectedReturnValue, -1);
    expect(configuration.commands[1].expectedReturnValue, -2);
  });
}
