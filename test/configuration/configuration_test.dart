// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/mutation_test.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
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

    test('U22: unquoted Windows paths keep their backslashes', () {
      final configuration = _parse(
        r'<command>C:\hostedtoolcache\windows\dart\3.14.5\x64\bin\dart.exe C:\Users\runner\probe.dart</command>',
      );
      final cmd = configuration.commands[0];
      expect(
        cmd.command,
        r'C:\hostedtoolcache\windows\dart\3.14.5\x64\bin\dart.exe',
      );
      expect(cmd.arguments, [r'C:\Users\runner\probe.dart']);
    });

    test('U23: a bare backslash before a normal char stays literal', () {
      final configuration = _parse(r'<command>dart test --name \d+</command>');
      final cmd = configuration.commands[0];
      expect(cmd.arguments, ['test', '--name', r'\d+']);
    });
  });

  group('runaway containment attributes', () {
    test('U24: max-memory-mb parses as megabytes', () {
      final configuration = _parse(
        '<command max-memory-mb="128">make</command>',
      );
      expect(configuration.commands[0].maxMemoryMb, 128);
    });

    test('U25: max-memory-mb defaults to no cap', () {
      final configuration = _parse('<command>make</command>');
      expect(configuration.commands[0].maxMemoryMb, isNull);
    });

    test('U26: invalid max-memory-mb throws MutationError', () {
      for (final value in ['abc', '0', '-1']) {
        expect(
          () => _parse('<command max-memory-mb="$value">make</command>'),
          throwsA(isA<MutationError>()),
          reason: 'max-memory-mb="$value"',
        );
      }
    });

    test('U27: test-stall-timeout parses as seconds', () {
      final configuration = _parse(
        '<command test-stall-timeout="5">make</command>',
      );
      expect(
        configuration.commands[0].testStallTimeout,
        const Duration(seconds: 5),
      );
    });

    test('U28: invalid test-stall-timeout throws MutationError', () {
      for (final value in ['abc', '0', '-1']) {
        expect(
          () => _parse('<command test-stall-timeout="$value">make</command>'),
          throwsA(isA<MutationError>()),
          reason: 'test-stall-timeout="$value"',
        );
      }
    });

    test('U29: copyWithArguments preserves both bounds', () {
      final configuration = _parse(
        '<command max-memory-mb="64" test-stall-timeout="7">dart test {tests}</command>',
      );
      final copy = configuration.commands[0].copyWithArguments([
        'test/a_test.dart',
      ]);
      expect(copy.maxMemoryMb, 64);
      expect(copy.testStallTimeout, const Duration(seconds: 7));
    });

    test(
      'U30: a stall limit appends the json reporter to a dart test command',
      () {
        final configuration = _parse(
          '<command test-stall-timeout="7">dart test</command>',
        );
        final args = configuration.commands[0].resolvedArguments(false);
        expect(args, containsAllInOrder(['--reporter', 'json']));
      },
    );

    test('U31: an explicit reporter wins over the stall limit', () {
      final configuration = _parse(
        '<command test-stall-timeout="7" reporter="expanded">dart test</command>',
      );
      final args = configuration.commands[0].resolvedArguments(false);
      expect(args, containsAllInOrder(['--reporter', 'expanded']));
    });
  });

  group('explicit --engine survives an <engine mode="..."> XML element (issue #157)', () {
    // Fixture: one text rule `foo -> bar` with builtinRules:false, plus a Dart
    // target `int foo = 1;`. The effective engine is observable through the dry
    // plan's mutant set:
    //   effective regex -> the text rule applies                       -> 1 mutant
    //   effective ast   -> astMutations is empty
    //                     (builtinRules:false, no <rule> in the XML)    -> 0 mutants
    // So a count of 1 proves the CLI (regex) engine won; 0 proves the XML ast
    // engine won. The resolved Configuration is library-private with no public
    // accessor, so the engine is asserted through this observable effect (the
    // same public plan() seam the core tests use).
    Future<int> plannedMutantCount({
      required String engineMode, // '' => the config has no <engine> element
      required bool engineExplicit,
      required MutationEngine cliEngine,
    }) async {
      final dir = Directory.systemTemp.createTempSync('engine157-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final source = File('${dir.path}/source.dart')
        ..writeAsStringSync('int foo = 1;\n');
      final rules = File('${dir.path}/rules.xml')
        ..writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <rules>
    <literal text="foo" id="test.foo">
      <mutation text="bar"/>
    </literal>
  </rules>
</mutations>''');
      final config = File('${dir.path}/config.xml')
        ..writeAsStringSync(
          '<?xml version="1.0" encoding="UTF-8"?>\n'
          '<mutations version="1.2">\n'
          '${engineMode.isEmpty ? '' : '  <engine mode="$engineMode"/>\n'}'
          '  <files>\n'
          '    <file>${source.path}</file>\n'
          '  </files>\n'
          '  <commands>\n'
          '    <command group="test" expected-return="0">true</command>\n'
          '  </commands>\n'
          '</mutations>\n',
        );
      final mt = MutationTest(
        [config.path],
        '${dir.path}/out',
        false,
        true,
        ReportFormat.NONE,
        ruleFiles: [rules.path],
        builtinRules: false,
        engine: cliEngine,
        engineExplicit: engineExplicit,
        allowLocalFull: true,
        quiet: true,
      );
      final plan = await mt.plan();
      return plan.mutants.length;
    }

    test('explicit --engine regex wins over <engine mode="ast"> in the XML', () async {
      // Regression: before the fix the XML <engine mode="ast"> wins -> 0 mutants.
      expect(
        await plannedMutantCount(
          engineMode: 'ast',
          engineExplicit: true,
          cliEngine: MutationEngine.regex,
        ),
        1,
        reason:
            'explicit --engine regex must override the XML <engine mode="ast">',
      );
    });

    test('negative control: engineExplicit:false lets the XML <engine mode="ast"> win (unchanged)', () async {
      expect(
        await plannedMutantCount(
          engineMode: 'ast',
          engineExplicit: false,
          cliEngine: MutationEngine.regex,
        ),
        0,
        reason: 'without an explicit --engine the XML <engine mode="ast"> must still win',
      );
    });

    test(
      'negative control: no <engine> element uses the CLI value (regex)',
      () async {
        expect(
          await plannedMutantCount(
            engineMode: '',
            engineExplicit: true,
            cliEngine: MutationEngine.regex,
          ),
          1,
          reason: 'with no <engine> element the CLI --engine regex must apply',
        );
      },
    );
  });
}
