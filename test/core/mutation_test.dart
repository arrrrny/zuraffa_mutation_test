// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutated_line.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/core/replacements.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';
import 'package:zuraffa_mutation_test/src/mutation_test.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
import 'mock_system_interactions.dart';
import 'mock_test_runner.dart';

void main() {
  final mut = Mutation(0, 'aaa');
  mut.replacements.addAll([
    LiteralReplacement('bbb'),
    LiteralReplacement('ccc'),
    LiteralReplacement('ddd'),
  ]);
  final text = 'moo aaa xxx aaa';

  test('Mutation Iteration with literal replacement', () {
    var index = 0;
    final expected = [
      'moo bbb xxx aaa',
      'moo ccc xxx aaa',
      'moo ddd xxx aaa',
      'moo aaa xxx bbb',
      'moo aaa xxx ccc',
      'moo aaa xxx ddd',
    ];
    for (final modified in mut.allMutations(text, [], [])) {
      expect(modified.text, expected[index]);
      index += 1;
    }
  });

  final exclusion = RegexRange(RegExp(r'/[*].*?[*]/', dotAll: true));
  test('Mutation Iteration with literal replacement in exclusion', () {
    var index = 0;
    final text2 = 'moo /* aaa */ xxx /* aaa */';
    for (final modified in mut.allMutations(text2, [], [exclusion])) {
      index += 1;
      print(modified);
    }
    expect(index, 0);
  });

  test('Mutation with whitelist', () {
    final whitelist = LineRange(3, 10);
    var index = 0;
    final text2 = 'aaa \n aaa \n aaa \n aaa \n';
    final expected = [
      'aaa \n aaa \n bbb \n aaa \n',
      'aaa \n aaa \n ccc \n aaa \n',
      'aaa \n aaa \n ddd \n aaa \n',
      'aaa \n aaa \n aaa \n bbb \n',
      'aaa \n aaa \n aaa \n ccc \n',
      'aaa \n aaa \n aaa \n ddd \n',
    ];
    for (final modified in mut.allMutations(text2, [whitelist], [])) {
      expect(modified.text, expected[index]);
      index += 1;
      if (index == 1) {
        expect(modified.line.toMarkdown(), '''Line 3:<br>
&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(255, 200, 200);">-  <span style="background-color: rgb(255, 50, 50);">aaa</span> </span><br>
&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(200, 255, 200);">+  <span style="background-color: rgb(50, 255, 50);">bbb</span> </span><br>
''');
        expect(modified.line.toHTML(), '''Line 3:<br>
&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(255, 200, 200);">-  <span style="background-color: rgb(255, 50, 50);">aaa</span> </span><br>
&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(200, 255, 200);">+  <span style="background-color: rgb(50, 255, 50);">bbb</span> </span><br>
''');
        expect(modified.line.toString(), '3: "bbb"');
        expect(
          modified.line.formatMutatedCodeToHTML(),
          '<span class="addedLine">+  <span class="changedTokens">bbb</span> </span>',
        );
      }
    }
    expect(index, 6);
  });
  group('regex', () {
    final reg = RegexReplacement(
      r'$2 masd o\r\n $3 asdas \\\\$4\t\$123a $e $1',
    );
    test('Regex string without escape sequences', () {
      final expected = '\$2 masd o\r\n \$3 asdas \\\\\\\$4\t\$123a \$e \$1';
      expect(reg.text, expected);
    });
    final mutation2 = Mutation(0, RegExp(r'([a]+) ([b]+) ([c]+) ([d]+)'));

    final reg2 = RegexReplacement(r'($4 $3 $2 $1)');
    mutation2.replacements.add(reg2);
    mutation2.replacements.add(reg);
    test('Mutation Iteration with regex replacement', () {
      final input = 'xxx aa bbbb ccc ddd xxx';
      var index = 0;
      final expected = [
        'xxx (ddd ccc bbbb aa) xxx',
        'xxx bbbb masd o\r\n ccc asdas \\\\\\ddd\t\$123a \$e aa xxx',
      ];
      for (final modified in mutation2.allMutations(input, [], [])) {
        expect(modified.text, expected[index]);
        index += 1;
      }
    });

    test('Mutation Iteration with regex but wrong group count', () {
      final mutation3 = Mutation(0, RegExp(r'([a]+) ([b]+)'));
      mutation3.replacements.add(reg2);
      expect(() {
        final input = 'xxx aa bbbb ccc ddd xxx';
        for (final modified in mutation3.allMutations(input, [], [])) {
          print(modified.text);
        }
      }, throwsException);
    });
  });

  group('mutated line', () {
    test('mutation on linebreak', () {
      final mut = createMutatedLine(
        4,
        8,
        'smoe\n.collapsible {\nsdfsfsf\n',
        'smoe\n-.collapsible {\nsdfsfsf\n',
        Mutation(0, '.'),
      );
      expect(mut.start, 0);
      expect(
        mut.toHTML(),
        'Line 2:<br>\n'
        '&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(255, 200, 200);">- <span style="background-color: rgb(255, 50, 50);">.co</span>llapsible {</span><br>\n'
        '&nbsp;&nbsp;&nbsp;&nbsp;<span style="background-color: rgb(200, 255, 200);">+ <span style="background-color: rgb(50, 255, 50);">-.co</span>llapsible {</span><br>\n'
        '',
      );
      expect(mut.toMarkdown(), mut.toHTML());
      expect(mut.toString(), '2: "-.collapsible {"');
      expect(
        mut.formatMutatedCodeToHTML(),
        '<span class="addedLine">+ <span class="changedTokens">-.co</span>llapsible {</span>',
      );
    });

    test('single line mutation ends on its start line', () {
      final mut = createMutatedLine(
        5,
        9,
        'smoe\n.collapsible {\nsdfsfsf\n',
        'smoe\n-.collapsible {\nsdfsfsf\n',
        Mutation(0, '.'),
      );
      expect(mut.line, 2);
      expect(mut.lineEnd, 2);
    });

    test('mutation spanning lines reports the last touched line', () {
      final mut = createMutatedLine(
        5,
        25,
        'smoe\n.collapsible {\nsdfsfsf\n',
        'smoe\n-.collapsible\nsdfsfsf\n',
        Mutation(0, '.'),
      );
      expect(mut.line, 2);
      expect(mut.lineEnd, 3);
    });

    test('range inverted', () {
      final mut = createMutatedLine(
        8,
        4,
        'smoe\n.collapsible {\nsdfsfsf\n',
        'smoe\n-.collapsible {\nsdfsfsf\n',
        Mutation(0, '.'),
      );
      try {
        var str = 'a${mut.toHTML()}';
        str += mut.toMarkdown();
        str += mut.toString();
        str += mut.formatMutatedCodeToHTML();
        expect(str.isNotEmpty, true);
      } catch (e) {
        fail('This code should not throw an exception!\nGot: $e');
      }
    });

    test('out of range 1', () {
      final mut = createMutatedLine(
        -10,
        -5,
        'smoe\n.collapsible {\nsdfsfsf\n',
        'smoe\n-.collapsible {\nsdfsfsf\n',
        Mutation(0, '.'),
      );
      try {
        var str = 'a${mut.toHTML()}';
        str += mut.toMarkdown();
        str += mut.toString();
        str += mut.formatMutatedCodeToHTML();
        expect(str.isNotEmpty, true);
      } catch (e) {
        fail('This code should not throw an exception!\nGot: $e');
      }
    });

    test('out of range 2', () {
      final mut = createMutatedLine(
        -10,
        4,
        'smoe\n.collapsible {\nsdfsfsf\n',
        'smoe\n-.collapsible {\nsdfsfsf\n',
        Mutation(0, '.'),
      );
      try {
        var str = 'a${mut.toHTML()}';
        str += mut.toMarkdown();
        str += mut.toString();
        str += mut.formatMutatedCodeToHTML();
        expect(str.isNotEmpty, true);
      } catch (e) {
        fail('This code should not throw an exception!\nGot: $e');
      }
    });

    test('out of range 3', () {
      final mut = createMutatedLine(
        4,
        500,
        'smoe\n.collapsible {\nsdfsfsf\n',
        'smoe\n-.collapsible {\nsdfsfsf\n',
        Mutation(0, '.'),
      );
      try {
        var str = 'a${mut.toHTML()}';
        str += mut.toMarkdown();
        str += mut.toString();
        str += mut.formatMutatedCodeToHTML();
        expect(str.isNotEmpty, true);
      } catch (e) {
        fail('This code should not throw an exception!\nGot: $e');
      }
    });

    test('out of range 4', () {
      final mut = createMutatedLine(
        400,
        500,
        'smoe\n.collapsible {\nsdfsfsf\n',
        'smoe\n-.collapsible {\nsdfsfsf\n',
        Mutation(0, '.'),
      );
      try {
        var str = 'a${mut.toHTML()}';
        str += mut.toMarkdown();
        str += mut.toString();
        str += mut.formatMutatedCodeToHTML();
        expect(str.isNotEmpty, true);
      } catch (e) {
        fail('This code should not throw an exception!\nGot: $e');
      }
    });
  });

  group('coverage of the mutated range', () {
    test(
      'a multi-line mutation runs when any line in its range is covered',
      () async {
        final factory = MockPlatformFactory();
        final system = MockSystemInteractions()..useRealFileSystem = false;
        factory.system = system;
        system.rvFiles = [sourcePath];
        system.rvFileContents[sourcePath] = source;
        system.rvFileContents['pubspec.yaml'] = 'name: fixture';
        system.rvFileContents[coveragePath] =
            'SF:$sourcePath\nDA:2,0\nDA:3,3\nDA:4,0\nend_of_record\n';
        factory.runner = MockTestRunner()
          ..rvReport = TestReport(TestResult.Undetected);
        final mutations = MutationTest(
          [sourcePath],
          'out',
          false,
          false,
          ReportFormat.NONE,
          ruleFiles: [],
          builtinRules: true,
          quiet: true,
          platform: factory,
          allowLocalFull: true,
          coverage: coveragePath,
        );
        await mutations.runMutationTest();

        final notCovered =
            mutations.reporter.testedFiles[sourcePath]!.notCoveredByTests;
        // the multi-line `if` starts on the 0-hit line 2 but reaches the
        // covered line 3 - it must run, not be reported NotCovered.
        expect(notCovered.where((m) => m.line == 2 && m.lineEnd > 2), isEmpty);
        // a single line mutation on a 0-hit line is still skipped.
        expect(notCovered.where((m) => m.line == 4), isNotEmpty);
      },
    );
  });

  group('zero-width regex matches (#21)', _zeroWidthTests);
}

const sourcePath = 'source.dart';
const coveragePath = 'coverage.info';
const source = '''
int f(int a, int b) {
  if (a > 0 &&
      b > 0) {
    return a + b;
  }
  return 0;
}
''';

void _zeroWidthTests() {
  test('zero-width regex match on a newline does not crash the sweep', () {
    // `\\*` is "zero or more backslashes", so it matches zero-width at every
    // position that is not a backslash run - including the newline at 5.
    final mut = Mutation(1, RegExp(r'\\*'));
    mut.replacements.add(LiteralReplacement('/'));
    final text = 'a \\ b\nc';
    final starts = mut.allMutations(text, [], []).map((m) => m.start).toList();
    // Every position except the newline (5) yields a match; pre-fix this
    // sweep threw RangeError on the newline match.
    expect(starts, [0, 1, 2, 3, 4, 6, 7]);
  });

  test('zero-width match at a newline position is skipped', () {
    final mut = Mutation(1, RegExp(r'a*'));
    mut.replacements.add(LiteralReplacement('X'));
    final text = 'ab\nab';
    final starts = mut.allMutations(text, [], []).map((m) => m.start).toList();
    // `a*` matches 0..1, 1..1, 2..2 (the newline), 3..4, 4..4 and 5..5.
    // The newline match at 2 is skipped; the non-degenerate matches at
    // 0 and 3 and every other zero-width match are kept.
    expect(starts, [0, 1, 3, 4, 5]);
    expect(starts, containsAll([0, 3]));
    expect(starts, isNot(contains(2)));
  });

  test('word-boundary match at a newline position is skipped', () {
    final mut = Mutation(2, RegExp(r'\b'));
    mut.replacements.add(LiteralReplacement('|'));
    final text = 'word\nsecond';
    final starts = mut.allMutations(text, [], []).map((m) => m.start).toList();
    // `\b` matches at 0, 4 (d|newline), 5 (newline|s) and 11 (end). The
    // newline match at 4 is skipped; the rest are kept.
    expect(starts, [0, 5, 11]);
    expect(starts, isNot(contains(4)));
  });
}
