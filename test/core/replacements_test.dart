// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';
import 'package:zuraffa_mutation_test/src/core/replacements.dart';

Match matchOf(Pattern pattern, String text, [int from = 0]) {
  final match = pattern.allMatches(text, from).first;
  return match;
}

void main() {
  group('LiteralReplacement', () {
    test('replaces the matched range with its literal text', () {
      const text = 'int x = a + b;';
      final match = matchOf('a + b', text);
      expect(
        LiteralReplacement('a - b').replace(text, match),
        'int x = a - b;',
      );
    });

    test('removes the match when the literal is empty', () {
      const text = 'int x = a + b;';
      final match = matchOf(' + b', text);
      expect(LiteralReplacement('').replace(text, match), 'int x = a;');
    });

    test('preserves everything before and after the match', () {
      const text = 'aaa TARGET bbb';
      final match = matchOf('TARGET', text);
      expect(LiteralReplacement('X').replace(text, match), 'aaa X bbb');
    });

    test('a match at the very start and the very end', () {
      const text = 'head body tail';
      expect(
        LiteralReplacement('H').replace(text, matchOf('head', text)),
        'H body tail',
      );
      expect(
        LiteralReplacement('T').replace(text, matchOf('tail', text)),
        'head body T',
      );
    });

    test('multiple instances hold independent literal texts', () {
      const text = 'one two';
      expect(
        LiteralReplacement('1').replace(text, matchOf('one', text)),
        '1 two',
      );
      expect(
        LiteralReplacement('2').replace(text, matchOf('two', text)),
        'one 2',
      );
    });
  });

  group('RegexGroup', () {
    test('is a plain mutable triple of start, end and index', () {
      final group = RegexGroup(3, 5, 1);
      expect(group.start, 3);
      expect(group.end, 5);
      expect(group.index, 1);
      group.start = 7;
      group.end = 9;
      group.index = 2;
      expect((group.start, group.end, group.index), (7, 9, 2));
    });
  });

  group('RegexReplacement', () {
    test('substitutes \$1 with the first capture group', () {
      const text = 'value = a + b;';
      final match = matchOf(RegExp(r'(\w+)\s*\+\s*(\w+)'), text);
      expect(
        RegexReplacement(r'$1 - $2').replace(text, match),
        'value = a - b;',
      );
    });

    test('substitutes multiple groups in one pattern', () {
      const text = 'f(x, y)';
      final match = matchOf(RegExp(r'f\((\w+), (\w+)\)'), text);
      expect(RegexReplacement(r'g($2, $1)').replace(text, match), 'g(y, x)');
    });

    test('an unescaped dollar without digits is left as text', () {
      const text = 'cost = 5;';
      final match = matchOf('5', text);
      expect(
        RegexReplacement(r'$ dollars').replace(text, match),
        'cost = \$ dollars;',
      );
    });

    test('an escaped dollar (\$) stays a literal dollar sign', () {
      const text = 'price = 5;';
      final match = matchOf('5', text);
      expect(RegexReplacement(r'\$5').replace(text, match), 'price = \$5;');
    });

    test('a double backslash keeps a literal backslash and still substitutes the group', () {
      final repl = RegexReplacement(r'a\\\$1');
      expect(repl.text, r'a\\$1');
      final match = matchOf(RegExp(r'(\w+)'), 'bbb');
      // Pinned current behaviour: the token scanner still sees the \$1 after
      // the literal backslash and substitutes the group.
      expect(repl.replace('bbb', match), r'a\\bbb');
    });

    test('a multi-digit group reference is parsed greedily as one token', () {
      final pattern = RegExp(
        r'(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)',
      );
      final match = pattern.allMatches('abcdefghijkl').first;
      expect(RegexReplacement(r'$11').replace('abcdefghijkl', match), 'k');
      expect(RegexReplacement(r'$10').replace('abcdefghijkl', match), 'j');
    });

    test('adjacent group tokens are all substituted', () {
      const text = 'ab';
      final match = matchOf(RegExp(r'(a)(b)'), text);
      expect(RegexReplacement(r'$1$2').replace(text, match), 'ab');
      expect(RegexReplacement(r'$2$1').replace(text, match), 'ba');
    });

    test(
      'an adjacent token is substituted after a shorter one (shifted offsets)',
      () {
        final pattern = RegExp(
          r'(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)(\w)',
        );
        final match = pattern.allMatches('abcdefghijkl').first;
        expect(
          RegexReplacement(r'$11$10').replace('abcdefghijkl', match),
          'kj',
        );
        expect(RegexReplacement(r'$1$10').replace('abcdefghijkl', match), 'aj');
      },
    );

    test('an escaped dollar stays literal next to a substituted group', () {
      const text = 'ab';
      final match = matchOf(RegExp(r'(a)(b)'), text);
      expect(RegexReplacement(r'\$1$2').replace(text, match), r'$1b');
      expect(RegexReplacement(r'$1\$2').replace(text, match), r'a$2');
    });

    test('an inline newline escape produces a real newline', () {
      final repl = RegexReplacement(r'a\nb');
      expect(repl.text, 'a\nb');
      const text = 'Xab';
      expect(repl.replace(text, matchOf('ab', text)), 'Xa\nb');
    });

    test('tab and carriage return escapes are resolved too', () {
      expect(RegexReplacement(r'a\tb').text, 'a\tb');
      expect(RegexReplacement(r'a\rb').text, 'a\rb');
    });

    test('an even backslash run keeps the letter literal and halves the backslashes', () {
      expect(RegexReplacement('a${r'\' * 4}nb').text, r'a\\nb');
      expect(RegexReplacement(r'a\\\\nb').text, r'a\\nb');
    });

    test(
      'an odd backslash run (3) escapes the letter and keeps one backslash',
      () {
        final repl = RegexReplacement('a${r'\' * 3}nb');
        expect(repl.text, 'a\\\nb');
      },
    );

    test(
      'a reference to a group the match does not have throws MutationError',
      () {
        const text = 'abc';
        final match = matchOf('b', text);
        expect(
          () => RegexReplacement(r'$1').replace(text, match),
          throwsA(
            isA<MutationError>().having(
              (e) => e.cause,
              'cause',
              contains('requires groups'),
            ),
          ),
        );
      },
    );

    test('the group error names the pattern and its group count', () {
      const text = 'abc';
      final match = matchOf('b', text);
      try {
        RegexReplacement(r'$2').replace(text, match);
        fail('expected a MutationError');
      } on MutationError catch (e) {
        expect(e.cause, contains('Pattern only has 0 groups'));
        expect(e.cause, contains(r'"$2"'));
      }
    });

    test('text exposes the unmodified pattern', () {
      expect(RegexReplacement(r'$1 + \$2').text, r'$1 + $2');
    });

    test('replace keeps the original text around the match', () {
      final pattern = RegExp(r'(\d+)');
      const text = 'a 42 b';
      expect(
        RegexReplacement(r'<$1>').replace(text, pattern.allMatches(text).first),
        'a <42> b',
      );
    });

    test('an empty replacement text removes the match', () {
      final pattern = RegExp(r'(\d+)');
      const text = 'a 42 b';
      expect(
        RegexReplacement('').replace(text, pattern.allMatches(text).first),
        'a  b',
      );
    });

    test(
      'a replacement longer than the match shifts later groups correctly',
      () {
        final pattern = RegExp(r'(\w+) (\w+)');
        const text = 'one two';
        final match = pattern.allMatches(text).first;
        expect(
          RegexReplacement(r'[$2][$1]').replace(text, match),
          '[two][one]',
        );
      },
    );

    test(
      'a reference to a group that did not participate throws MutationError',
      () {
        final pattern = RegExp(r'(a)?b');
        const text = 'b';
        final match = pattern.allMatches(text).first;
        expect(
          () => RegexReplacement(r'$1').replace(text, match),
          throwsA(isA<MutationError>()),
        );
      },
    );

    test('RegexReplacement is a Replacement and LiteralReplacement is a Replacement', () {
      expect(LiteralReplacement('x'), isA<Replacement>());
      expect(RegexReplacement('x'), isA<Replacement>());
    });
  });
}
