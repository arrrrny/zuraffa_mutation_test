import 'package:zuraffa_mutation_test/src/configuration/builtin_rules.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

import '../core/mock_system_interactions.dart';

void main() {
  final mock = MockSystemInteractions();
  test('Switch 2 function arguments 1', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(builtinMutationRules());
    final testSource = '''
double testfunc(double x) {
  double y = other(x);
  return add(x,y);
}
''';
    for (final mut in configuration.mutations) {
      for (final moo in mut.allMutations(testSource, [], [])) {
        expect(moo.line.start, 8);
        expect(moo.line.end, 18);
        expect(moo.line.mutated, '  return add(y,x);');
        expect(moo.line.original, '  return add(x,y);');
      }
    }
  });

  test('Switch 2 function arguments 2', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(builtinMutationRules());
    final testSource = '''
// somestuff

super(name, false) {
  throw Err('bla name');
}
''';
    for (final mut in configuration.mutations) {
      for (final moo in mut.allMutations(
        testSource,
        [],
        configuration.exclusions,
      )) {
        print(moo);
        fail('There should be no matches!');
      }
    }
  });

  test('Switch 3 function arguments', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(builtinMutationRules());
    final testSource = '''
double testfunc(double x) {
  double y = other(x);
  return add(x,y,x);
}
''';
    for (final mut in configuration.mutations) {
      for (final moo in mut.allMutations(testSource, [], [])) {
        expect(moo.line.start, 8);
        expect(moo.line.end, 20);
      }
    }
  });

  test('Switch 3 function arguments 2', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(builtinMutationRules());
    final testSource = '''
// somestuff

super(name, false) {
  throw Err('bla name',two);
}
''';
    for (final mut in configuration.mutations) {
      for (final moo in mut.allMutations(
        testSource,
        [],
        configuration.exclusions,
      )) {
        expect(moo.line.line, 4);
      }
    }
  });

  test('Switch 4 function arguments', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(builtinMutationRules());
    final testSource = '''
double testfunc(double x) {
  double y = other(x);
  return add(x,y,z,a);
}
''';
    for (final mut in configuration.mutations) {
      for (final moo in mut.allMutations(testSource, [], [])) {
        expect(moo.line.start, 8);
        expect(moo.line.end, 22);
      }
    }
  });

  test('Switch 4 function arguments 2', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(builtinMutationRules());
    final testSource = '''
// somestuff

super(name, false) {
  throw Err('bla name',two,three);
}
''';
    for (final mut in configuration.mutations) {
      for (final moo in mut.allMutations(
        testSource,
        [],
        configuration.exclusions,
      )) {
        expect(moo.line.line, 4);
      }
    }
  });

  test('string exclusion', () {
    final configuration = Configuration(mock, true);
    configuration.parseXMLString(dartExcludeStringsConfiguration());
    expect(configuration.exclusions.length, 4);
  });

  test('RegexReplacement preserves escaped backslash pairs (MT-17)', () {
    // `r'a\\nb'` is the text a, backslash, backslash, n, b. The doubled
    // backslash must survive as a literal backslash followed by 'n', not be
    // split into a backslash + newline.
    final repl = RegexReplacement(r'a\\nb');
    expect(repl.text, r'a\nb');
  });

  test(
    'RegexReplacement keeps group index when a \\\\ pair precedes it (MT-17)',
    () {
      // A doubled backslash before $1 must not shift or swallow the group.
      final repl = RegexReplacement(r'a\\n$1');
      expect(repl.text, startsWith('a\\n'));
    },
  );

  test(
    'RegexReplacement collapses 3-backslash runs before an escape (MT-17)',
    () {
      // 3 backslashes + n: the first pair is a literal backslash, the last
      // backslash escapes n -> newline. Result: 1 backslash + LF, not 2 + 'n'.
      final repl = RegexReplacement(r'a\\\nb');
      expect(repl.text, 'a${_bs(1)}\nb');
    },
  );

  test(
    'RegexReplacement collapses 4-backslash runs before an escape (MT-17)',
    () {
      // 4 backslashes + n: two pairs -> 2 literal backslashes, n stays literal.
      final repl = RegexReplacement(r'a\\\\nb');
      expect(repl.text, 'a${_bs(2)}nb');
    },
  );

  test(
    'RegexReplacement collapses 5-backslash runs before an escape (MT-17)',
    () {
      // 5 backslashes + n: (5-1)/2 = 2 literal backslashes + LF.
      final repl = RegexReplacement('a${_bs(5)}nb');
      expect(repl.text, 'a${_bs(2)}\nb');
    },
  );

  test(
    'RegexReplacement 3-backslash run before group 2 keeps index (MT-17)',
    () {
      // The run shrinks by 2, so the trailing $2 must shift by 2 and still
      // resolve to group 2 (not group 1).
      final repl = RegexReplacement(r'a\\\n$2');
      expect(repl.text, 'a${_bs(1)}\n\$2');
      final match = RegExp(r'(x)(Z)').firstMatch('xZ')!;
      expect(repl.replace('xZ', match), 'a${_bs(1)}\nZ');
    },
  );
}

String _bs(int n) => List.filled(n, r'\').join();
