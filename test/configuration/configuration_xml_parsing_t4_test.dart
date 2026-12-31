import 'package:test/test.dart';
import 'package:xml/xml.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';

import '../core/mock_system_interactions.dart';

void main() {
  late MockSystemInteractions mock;

  setUp(() {
    mock = MockSystemInteractions()..useRealFileSystem = false;
    // Seed a sentinel directory so MockSystemInteractions.directoryExists
    // never falls back to the real filesystem when testing missing paths.
    mock.rvDirectories.add('__sentinel__');
  });

  Configuration parseXml(String body) {
    final config = Configuration(mock, false);
    config.parseXMLString(body);
    return config;
  }

  group('Top-level <mutations>', () {
    test('throws an xml-package exception on malformed XML', () {
      expect(
        () => parseXml('<mutations version="1.0"><unclosed>'),
        // package:xml surfaces malformed tags as XmlTagException (an
        // XmlException); the configuration passes it through untouched.
        throwsA(isA<XmlException>()),
      );
    });

    test('throws MutationError when <mutations> element is absent', () {
      expect(
        () => parseXml('<other version="1.0"/>'),
        throwsA(
          isA<MutationError>().having(
            (e) => e.toString(),
            'message',
            contains('Could not find xml element <mutations>'),
          ),
        ),
      );
    });

    test('rejects missing, non-numeric, and unsupported versions', () {
      expect(() => parseXml('<mutations/>'), throwsA(isA<MutationError>()));
      expect(
        () => parseXml('<mutations version="abc"/>'),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml('<mutations version="2.0"/>'),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml('<mutations version="0.9"/>'),
        throwsA(isA<MutationError>()),
      );
    });

    test('accepts versions 1.0, 1.1, and 1.2', () {
      for (final version in ['1.0', '1.1', '1.2']) {
        final config = parseXml('<mutations version="$version"/>');
        expect(config.topLevelFound, isTrue);
      }
    });

    test('parses default-timeout-seconds and rejects non-positive values', () {
      final config = parseXml(
        '<mutations version="1.2" default-timeout-seconds="45">'
        '<commands><command>dart test</command></commands>'
        '</mutations>',
      );
      expect(config.defaultCommandTimeout, const Duration(seconds: 45));
      expect(config.commands.single.timeout, const Duration(seconds: 45));

      for (final bad in ['0', '-10', 'fast']) {
        expect(
          () => parseXml(
            '<mutations version="1.2" default-timeout-seconds="$bad"/>',
          ),
          throwsA(isA<MutationError>()),
        );
      }
    });
  });

  group('<engine> and AST <rule> toggles', () {
    test('parses regex, ast, and ast-resolved modes', () {
      expect(
        parseXml('<mutations version="1.2"><engine mode="regex"/></mutations>')
            .engine,
        MutationEngine.regex,
      );
      expect(
        parseXml('<mutations version="1.2"><engine mode="ast"/></mutations>')
            .engine,
        MutationEngine.ast,
      );
      expect(
        parseXml(
          '<mutations version="1.2"><engine mode="ast-resolved"/></mutations>',
        ).engine,
        MutationEngine.astResolved,
      );
    });

    test('rejects missing or unknown engine mode', () {
      expect(
        () => parseXml('<mutations version="1.2"><engine/></mutations>'),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml(
          '<mutations version="1.2"><engine mode="bytecode"/></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
    });

    test('toggles known AST rules off then back on, and rejects bad rules', () {
      final firstId = astRuleDefinitions.first.id;
      final secondId = astRuleDefinitions[1].id;

      final disabled = parseXml(
        '<mutations version="1.2"><engine mode="ast">'
        '<rule id="$firstId" enabled="false"/>'
        '<rule id="$secondId" enabled="false"/>'
        '<rule id="$secondId" enabled="true"/>'
        '</engine></mutations>',
      );
      expect(disabled.disabledAstRules, {firstId});

      final reEnabledByOmission = parseXml(
        '<mutations version="1.2"><engine mode="ast">'
        '<rule id="$firstId" enabled="false"/>'
        '<rule id="$firstId"/>'
        '</engine></mutations>',
      );
      expect(reEnabledByOmission.disabledAstRules, isEmpty);

      expect(
        () => parseXml(
          '<mutations version="1.2"><engine mode="ast"><rule/></engine></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml(
          '<mutations version="1.2"><engine mode="ast">'
          '<rule id="nonexistent.rule.id" enabled="false"/>'
          '</engine></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml(
          '<mutations version="1.2"><engine mode="ast">'
          '<rule id="$firstId" enabled="maybe"/>'
          '</engine></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
    });
  });

  group('<files> and <directories>', () {
    test(
      'parses exact file with <lines> whitelist and rejects missing file',
      () {
        mock.rvFileContents['lib/a.dart'] = 'void main() {}';
        final config = parseXml(
          '<mutations version="1.2"><files>'
          '<file>lib/a.dart<lines begin="2" end="5"/></file>'
          '</files></mutations>',
        );

        expect(config.files, hasLength(1));
        expect(config.files.single.path, 'lib/a.dart');
        expect(config.files.single.whitelist, hasLength(1));
        final range = config.files.single.whitelist.single as LineRange;
        expect(range.start, 2);
        expect(range.end, 5);

        expect(
          () => parseXml(
            '<mutations version="1.2"><files><file>lib/missing.dart</file></files></mutations>',
          ),
          throwsA(isA<MutationError>()),
        );
      },
    );

    test(
      'expands wildcard <file> patterns and rejects missing base directory',
      () {
        expect(
          () => parseXml(
            '<mutations version="1.2"><files><file>lib/*.dart</file></files></mutations>',
          ),
          throwsA(isA<MutationError>()),
        );

        mock.rvDirectories.add('lib');
        mock.rvDirectoryContents['lib'] = [
          'lib/a.dart',
          'lib/b.txt',
          'lib/c.dart',
        ];
        final config = parseXml(
          '<mutations version="1.2"><files><file>lib/*.dart</file></files></mutations>',
        );

        expect(config.files.map((f) => f.path).toList(), [
          'lib/a.dart',
          'lib/c.dart',
        ]);
      },
    );

    test(
      'parses <directory> with <matching> and rejects missing dir/pattern',
      () {
        expect(
          () => parseXml(
            '<mutations version="1.2"><directories><directory>lib/missing</directory></directories></mutations>',
          ),
          throwsA(isA<MutationError>()),
        );

        mock.rvDirectories.add('lib');
        mock.rvDirectoryContents['lib'] = ['lib/x.dart'];

        expect(
          () => parseXml(
            '<mutations version="1.2"><directories>'
            '<directory>lib<matching/></directory>'
            '</directories></mutations>',
          ),
          throwsA(isA<MutationError>()),
        );

        final config = parseXml(
          '<mutations version="1.2"><directories>'
          '<directory recursive="true">lib<matching pattern=".*\\.dart\$"/></directory>'
          '</directories></mutations>',
        );
        expect(config.files.map((f) => f.path).toList(), ['lib/x.dart']);
      },
    );

    test('wraps malformed <matching> patterns in MutationError (MT-10)', () {
      mock.rvDirectories.add('lib');
      mock.rvDirectoryContents['lib'] = ['lib/x.dart'];
      expect(
        () => parseXml(
          '<mutations version="1.2"><directories>'
          '<directory>lib<matching pattern="[unclosed"/></directory>'
          '</directories></mutations>',
        ),
        throwsA(
          isA<MutationError>()
              .having(
                (e) => e.toString(),
                'message',
                contains('Invalid <matching> pattern'),
              )
              .having((e) => e.toString(), 'message', contains('[unclosed')),
        ),
      );
    });
  });

  group('<threshold> and <rating>', () {
    test('parses failure threshold and ratings', () {
      final config = parseXml(
        '<mutations version="1.2">'
        '<threshold failure="75.5">'
        '<rating over="90" name="A"/>'
        '<rating over="75.5" name="B"/>'
        '</threshold>'
        '</mutations>',
      );

      expect(config.ratings.initialized, isTrue);
      expect(config.ratings.failure, 75.5);
      expect(config.ratings.rating(95), 'A');
      expect(config.ratings.rating(80), 'B');
    });

    test('rejects duplicate <threshold> and missing/invalid attributes', () {
      expect(
        () => parseXml(
          '<mutations version="1.2">'
          '<threshold failure="70"/><threshold failure="80"/>'
          '</mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml('<mutations version="1.2"><threshold/></mutations>'),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml(
          '<mutations version="1.2"><threshold failure="high"/></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml(
          '<mutations version="1.2"><threshold failure="70">'
          '<rating over="90"/>'
          '</threshold></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml(
          '<mutations version="1.2"><threshold failure="70">'
          '<rating name="A"/>'
          '</threshold></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml(
          '<mutations version="1.2"><threshold failure="70">'
          '<rating over="nan" name="A"/>'
          '</threshold></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
    });
  });

  group('<exclude> tokens, lines, and regex', () {
    test('unescapes \\n and \\t in <token> and validates attributes', () {
      final config = parseXml(
        '<mutations version="1.2"><exclude>'
        '<token begin="\\n" end="\\t"/>'
        '<token begin="\\t" end="\\n"/>'
        '</exclude></mutations>',
      );

      expect(config.exclusions, hasLength(2));
      final first = config.exclusions[0] as TokenRange;
      final second = config.exclusions[1] as TokenRange;
      expect(first.startToken, '\n');
      expect(first.endToken, '\t');
      expect(second.startToken, '\t');
      expect(second.endToken, '\n');

      expect(
        () => parseXml(
          '<mutations version="1.2"><exclude><token begin="/*"/></exclude></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
      expect(
        () => parseXml(
          '<mutations version="1.2"><exclude><token end="*/"/></exclude></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
    });

    test('validates <lines> bounds including equal begin/end', () {
      final config = parseXml(
        '<mutations version="1.2"><exclude>'
        '<lines begin="5" end="5"/>'
        '</exclude></mutations>',
      );
      final lineRange = config.exclusions.single as LineRange;
      expect(lineRange.start, 5);
      expect(lineRange.end, 5);

      for (final tag in [
        '<lines begin="1"/>',
        '<lines end="5"/>',
        '<lines begin="a" end="5"/>',
        '<lines begin="1" end="b"/>',
        '<lines begin="10" end="5"/>',
      ]) {
        expect(
          () => parseXml(
            '<mutations version="1.2"><exclude>$tag</exclude></mutations>',
          ),
          throwsA(isA<MutationError>()),
        );
      }
    });

    test('rejects non-positive <lines> bounds (MT-10)', () {
      // Line numbers are 1-based: begin=0 and negative bounds silently
      // produce a range that can never match a real line.
      for (final tag in [
        '<lines begin="0" end="5"/>',
        '<lines begin="-1" end="5"/>',
        '<lines begin="1" end="0"/>',
        '<lines begin="1" end="-5"/>',
        '<lines begin="0" end="0"/>',
      ]) {
        expect(
          () => parseXml(
            '<mutations version="1.2"><exclude>$tag</exclude></mutations>',
          ),
          throwsA(
            isA<MutationError>().having(
              (e) => e.toString(),
              'message',
              contains('must be positive'),
            ),
          ),
          reason: 'Expected MutationError for $tag',
        );
      }
    });

    test('rejects non-positive <lines> whitelist bounds on <file> (MT-10)', () {
      mock.rvFileContents['lib/a.dart'] = 'void main() {}';
      for (final tag in [
        '<lines begin="0" end="5"/>',
        '<lines begin="-1" end="5"/>',
        '<lines begin="1" end="0"/>',
      ]) {
        expect(
          () => parseXml(
            '<mutations version="1.2"><files>'
            '<file>lib/a.dart$tag</file>'
            '</files></mutations>',
          ),
          throwsA(
            isA<MutationError>().having(
              (e) => e.toString(),
              'message',
              contains('must be positive'),
            ),
          ),
          reason: 'Expected MutationError for $tag',
        );
      }
    });

    test('parses <regex> dotAll flag and rejects missing pattern', () {
      final config = parseXml(
        '<mutations version="1.2"><exclude>'
        '<regex pattern="foo.*bar" dotAll="true"/>'
        '<regex pattern="baz"/>'
        '</exclude></mutations>',
      );

      final dotAllRx = (config.exclusions[0] as RegexRange).pattern;
      final plainRx = (config.exclusions[1] as RegexRange).pattern;
      expect(dotAllRx.isMultiLine, isTrue);
      expect(dotAllRx.isDotAll, isTrue);
      expect(plainRx.isMultiLine, isTrue);
      expect(plainRx.isDotAll, isFalse);

      expect(
        () => parseXml(
          '<mutations version="1.2"><exclude><regex/></exclude></mutations>',
        ),
        throwsA(isA<MutationError>()),
      );
    });

    test(
      'wraps malformed <regex> exclusion patterns in MutationError (MT-10)',
      () {
        for (final pattern in ['[unclosed', '(', 'a{2,1}', '*']) {
          expect(
            () => parseXml(
              '<mutations version="1.2"><exclude>'
              '<regex pattern="$pattern"/>'
              '</exclude></mutations>',
            ),
            throwsA(
              isA<MutationError>()
                  .having(
                    (e) => e.toString(),
                    'message',
                    contains('Invalid <regex> pattern'),
                  )
                  .having((e) => e.toString(), 'message', contains(pattern)),
            ),
            reason: 'Expected MutationError for pattern "$pattern"',
          );
        }
      },
    );
  });

  group('<command> parsing and attribute validation', () {
    test(
      'parses all valid attributes including retry=0 and trimmed reporter',
      () {
        final config = parseXml(
          '<mutations version="1.2"><commands>'
          '<command group="unit" expected="1" expected-return="1" '
          'timeout="30" max-memory-mb="512" test-stall-timeout="15" '
          'select-tests="imports" fail-fast="true" reporter=" json " '
          'retry="0" working-directory="packages/a">dart test -r expanded</command>'
          '<command select-tests="none" fail-fast="false" retry="2">dart test</command>'
          '</commands></mutations>',
        );

        expect(config.commands, hasLength(2));

        final first = config.commands[0];
        expect(first.command, 'dart');
        expect(first.arguments, ['test', '-r', 'expanded']);
        expect(first.group, 'unit');
        expect(first.expectedReturnValue, 1);
        expect(first.timeout, const Duration(seconds: 30));
        expect(first.maxMemoryMb, 512);
        expect(first.testStallTimeout, const Duration(seconds: 15));
        expect(first.selectTests, TestSelection.imports);
        expect(first.failFast, isTrue);
        expect(first.reporter, 'json');
        expect(first.retry, 0);
        expect(first.directory, 'packages/a');

        final second = config.commands[1];
        expect(second.selectTests, TestSelection.none);
        expect(second.failFast, isFalse);
        expect(second.retry, 2);
        expect(second.timeout, const Duration(seconds: 600));
      },
    );

    test('rejects empty command and invalid/conflicting attributes', () {
      const invalidCommands = [
        '<command>   </command>',
        '<command expected="abc">dart test</command>',
        '<command expected-return="abc">dart test</command>',
        '<command expected="0" expected-return="1">dart test</command>',
        '<command timeout="0">dart test</command>',
        '<command timeout="-5">dart test</command>',
        '<command timeout="slow">dart test</command>',
        '<command max-memory-mb="0">dart test</command>',
        '<command max-memory-mb="-1">dart test</command>',
        '<command max-memory-mb="lots">dart test</command>',
        '<command test-stall-timeout="0">dart test</command>',
        '<command test-stall-timeout="-2">dart test</command>',
        '<command test-stall-timeout="abc">dart test</command>',
        '<command select-tests="graph">dart test</command>',
        '<command fail-fast="yes">dart test</command>',
        '<command reporter="   ">dart test</command>',
        '<command retry="-1">dart test</command>',
        '<command retry="twice">dart test</command>',
      ];

      for (final cmdXml in invalidCommands) {
        expect(
          () => parseXml(
            '<mutations version="1.2"><commands>$cmdXml</commands></mutations>',
          ),
          throwsA(isA<MutationError>()),
          reason: 'Expected MutationError for $cmdXml',
        );
      }
    });
  });

  group('<rules> <literal> and <regex>', () {
    test('parses valid literal and regex rules with ids and replacements', () {
      final config = parseXml(
        '<mutations version="1.2"><rules>'
        '<literal text="==" id="eq-rule"><mutation text="!="/></literal>'
        '<regex pattern="a+" dotAll="true" id="rx-rule"><mutation text="b"/></regex>'
        '</rules></mutations>',
      );

      expect(config.mutations, hasLength(2));

      final lit = config.mutations[0];
      expect(lit.index, 0);
      expect(lit.id, 'eq-rule');
      expect(lit.pattern, '==');
      expect(lit.replacements.single, isA<LiteralReplacement>());

      final rx = config.mutations[1];
      expect(rx.index, 1);
      expect(rx.id, 'rx-rule');
      expect((rx.pattern as RegExp).isDotAll, isTrue);
      expect(rx.replacements.single, isA<RegexReplacement>());
    });

    test('rejects malformed literal and regex rules', () {
      const invalidRules = [
        '<literal><mutation text="x"/></literal>',
        '<literal text="=="><mutation/></literal>',
        '<literal text="=="/>',
        '<regex><mutation text="x"/></regex>',
        '<regex pattern="a+"><mutation/></regex>',
        '<regex pattern="a+"/>',
      ];

      for (final ruleXml in invalidRules) {
        expect(
          () => parseXml(
            '<mutations version="1.2"><rules>$ruleXml</rules></mutations>',
          ),
          throwsA(isA<MutationError>()),
          reason: 'Expected MutationError for $ruleXml',
        );
      }
    });

    test('wraps malformed <regex> rule patterns in MutationError (MT-10)', () {
      expect(
        () => parseXml(
          '<mutations version="1.2"><rules>'
          '<regex pattern="[unclosed"><mutation text="x"/></regex>'
          '</rules></mutations>',
        ),
        throwsA(
          isA<MutationError>()
              .having(
                (e) => e.toString(),
                'message',
                contains('Invalid <regex> pattern'),
              )
              .having((e) => e.toString(), 'message', contains('[unclosed')),
        ),
      );
    });
  });
}
