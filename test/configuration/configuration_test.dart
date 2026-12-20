// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

import '../core/mock_system_interactions.dart';

Configuration _parse(String commandsXml) {
  final configuration = Configuration(MockSystemInteractions(), true);
  configuration.parseXMLString(
    '<mutations version="1.0"><commands>$commandsXml</commands></mutations>',
  );
  return configuration;
}

void main() {
  group('expected-return attribute', () {
    test('U1: expected-return="1" parses as expectedReturnValue 1', () {
      final configuration = _parse(
        '<command expected-return="1">make</command>',
      );
      expect(configuration.commands.length, 1);
      expect(configuration.commands[0].expectedReturnValue, 1);
    });

    test('U2: expected="1" still parses (backward compatibility)', () {
      final configuration = _parse('<command expected="1">make</command>');
      expect(configuration.commands.length, 1);
      expect(configuration.commands[0].expectedReturnValue, 1);
    });

    test('U3: conflicting expected and expected-return throw', () {
      expect(
        () =>
            _parse('<command expected="1" expected-return="2">make</command>'),
        throwsA(isA<MutationError>()),
      );
    });

    test('U4: equal expected and expected-return values are accepted', () {
      final configuration = _parse(
        '<command expected="1" expected-return="1">make</command>',
      );
      expect(configuration.commands[0].expectedReturnValue, 1);
    });

    test('U18: expected="01" and expected-return="1" agree numerically', () {
      final configuration = _parse(
        '<command expected="01" expected-return="1">make</command>',
      );
      expect(configuration.commands[0].expectedReturnValue, 1);
    });

    test('U19: non-numeric return values throw MutationError', () {
      expect(
        () => _parse('<command expected-return="abc">make</command>'),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => _parse('<command expected="abc">make</command>'),
        throwsA(isA<MutationError>()),
      );
    });
  });

  group('command tokenization', () {
    test('U5: double-quoted argument stays one argv entry', () {
      final configuration = _parse(
        '<command>dart test --name "group test"</command>',
      );
      final cmd = configuration.commands[0];
      expect(cmd.command, 'dart');
      expect(cmd.arguments, ['test', '--name', 'group test']);
    });

    test('U6: single-quoted argument stays one argv entry', () {
      final configuration = _parse("<command>dart run --tags 'a b'</command>");
      final cmd = configuration.commands[0];
      expect(cmd.command, 'dart');
      expect(cmd.arguments, ['run', '--tags', 'a b']);
    });

    test('U7: backslash-escaped space stays inside one argv entry', () {
      final configuration = _parse(
        r'<command>dart run path\ with\ space.dart</command>',
      );
      final cmd = configuration.commands[0];
      expect(cmd.command, 'dart');
      expect(cmd.arguments, ['run', 'path with space.dart']);
    });

    test(
      'U8: repeated/leading/trailing whitespace collapses, no empty args',
      () {
        final configuration = _parse('''
<command>
      dart    test   --concurrency=2
</command>''');
        final cmd = configuration.commands[0];
        expect(cmd.command, 'dart');
        expect(cmd.arguments, ['test', '--concurrency=2']);
        expect(cmd.arguments.any((a) => a.isEmpty), isFalse);
      },
    );

    test('U16: backslash in double quotes is literal before a normal char', () {
      final configuration = _parse(
        r'<command>dart test --name "matches \d+"</command>',
      );
      final cmd = configuration.commands[0];
      expect(cmd.arguments, ['test', '--name', r'matches \d+']);
    });

    test(
      'U17: backslash in double quotes still escapes shell-special chars',
      () {
        final configuration = _parse(
          r'<command>dart run "say \"hi\" a\\b"</command>',
        );
        final cmd = configuration.commands[0];
        expect(cmd.arguments, ['run', 'say "hi" a\\b']);
      },
    );

    test('U20: unterminated double quote throws MutationError', () {
      expect(
        () => _parse('<command>dart test --name "foo</command>'),
        throwsA(isA<MutationError>()),
      );
    });

    test('U21: unterminated single quote throws MutationError', () {
      expect(
        () => _parse("<command>dart test --name 'foo</command>"),
        throwsA(isA<MutationError>()),
      );
    });
  });
}
