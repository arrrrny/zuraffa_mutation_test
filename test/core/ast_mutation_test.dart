// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

/// Every mutation text produced by [rules] for [source].
List<String> _mutated(List<Mutation> rules, String source) {
  final result = <String>[];
  for (final rule in rules) {
    for (final mutation in rule.allMutations(source, [], [])) {
      result.add(mutation.text);
    }
  }
  return result;
}

/// Every mutation text of the rule with [ruleId].
List<String> _mutatedBy(String ruleId, String source) {
  final rules = createAstMutations()
      .where((rule) => rule.id == ruleId)
      .toList();
  expect(rules, hasLength(1), reason: 'rule $ruleId must be registered once');
  return _mutated(rules, source);
}

Mutation _rule(String ruleId) =>
    createAstMutations().firstWhere((rule) => rule.id == ruleId);

/// Asserts that [source] is syntactically valid Dart.
void _expectParses(String source) {
  final result = parseString(content: source, throwIfDiagnostics: false);
  expect(
    result.errors,
    isEmpty,
    reason:
        'mutated source must parse:\n$source\n'
        'errors: ${result.errors.map((e) => '${e.offset}: ${e.message}')}',
  );
}

void main() {
  group('AST engine ignores non-code tokens', () {
    test('string and regex literals produce no mutations', () {
      const source = r'''
String session() => 'webview-session';
String cookies() => 'harvest+cookies';
String joined() => 'left' 'right';
final pattern = RegExp(r'[A-Za-z0-9+/=]');
''';
      expect(_mutated(createAstMutations(), source), isEmpty);
    });

    test(
      'string interpolation expressions are mutated, literal text is not',
      () {
        const source = r'''
final interpolated = 'value: ${a + b}';
''';
        final mutated = _mutated(createAstMutations(), source);
        expect(
          mutated,
          contains(contains(r"final interpolated = 'value: ${a - b}';")),
        );
        expect(
          mutated,
          isNot(contains(contains(r"final interpolated = 'value: ${a + b}';"))),
        );
        expect(
          mutated,
          contains(contains('value: ')),
        ); // literal text untouched
        mutated.where((m) => m.isNotEmpty).forEach(_expectParses);
      },
    );

    test(
      'adjacent strings: interpolation expressions mutate, literal text is not',
      () {
        const source = r'''
final joined = 'a=${a + b}' 'b=${c - d}';
''';
        final mutated = _mutated(createAstMutations(), source);
        expect(mutated, contains(contains(r'a=${a - b}'))); // first expression
        // second expression via the sub rule (c - d -> c + d)
        expect(mutated, contains(contains(r'b=${c + d}'))); // sub rule, second
        // the add rule must also mutate the second adjacent string; the
        // generic list above would pass via the sub rule's text instead
        final add = _mutatedBy('builtin.ast.arith.add', source);
        expect(
          add,
          contains(contains(r'b=${c - d}')),
        ); // second expression, add rule
        expect(
          mutated,
          contains(contains(r'a=${')),
        ); // literal text before ${ untouched
        expect(
          mutated,
          contains(contains(r'b=${')),
        ); // literal text before ${ untouched
        mutated.where((m) => m.isNotEmpty).forEach(_expectParses);
      },
    );

    test(
      'clearAstParseCache clears the cache and the engine recomputes correctly',
      () {
        // populate the static parse cache with a first source
        expect(
          _mutatedBy(
            'builtin.ast.arith.add',
            'int a(int x) { return x + 1; }\n',
          ),
          contains(contains('x - 1')),
        );
        // clearing must not corrupt or stale the engine: both a re-query of the
        // same source and a fresh source must still compute correct mutations
        clearAstParseCache();
        expect(
          _mutatedBy(
            'builtin.ast.arith.add',
            'int a(int x) { return x + 1; }\n',
          ),
          contains(contains('x - 1')),
        );
        expect(
          _mutatedBy(
            'builtin.ast.arith.add',
            'int c(int x) { return x + 2; }\n',
          ),
          contains(contains('x - 2')),
        );
      },
    );

    test('two AstRuleIndex instances never overwrite each other (MT-19)', () {
      const sourceA = 'int a(int x) { return x + 1; }\n';
      const sourceB = 'int b(int y) { return y + 2; }\n';
      final indexA = AstRuleIndex(sourceA);
      final indexB = AstRuleIndex(sourceB);
      final addA = AstPattern(AstRuleIds.arithAdd, index: indexA);
      final addB = AstPattern(AstRuleIds.arithAdd, index: indexB);
      final operatorsA = addA.allMatches(sourceA).map((m) => m.group(0));
      final operatorsB = addB.allMatches(sourceB).map((m) => m.group(0));
      expect(operatorsA, ['+'], reason: 'index A must serve file A');
      expect(operatorsB, ['+'], reason: 'index B must serve file B');
      final firstA = indexA.forRule(AstRuleIds.arithAdd).single;
      expect(
        sourceA.substring(firstA.start, firstA.end),
        '+',
        reason: 'index A offsets index into file A',
      );
      final firstB = indexB.forRule(AstRuleIds.arithAdd).single;
      expect(
        sourceB.substring(firstB.start, firstB.end),
        '+',
        reason: 'index B offsets index into file B',
      );
      expect(
        identical(firstA.input, sourceA) || firstA.input == sourceA,
        isTrue,
        reason: 'index A matches carry file A as input',
      );
      expect(
        firstB.input,
        sourceB,
        reason: 'building index B must not evict index A',
      );
      expect(
        indexA.forRule(AstRuleIds.arithAdd),
        hasLength(1),
        reason: 'building index B must not evict index A',
      );
      // after indexB is populated: a pattern bound to indexA must still serve
      // file A. Under an allMatches that ignores its index and reads the shared
      // parse cache this returns indexB's matches and fails (mutant check).
      expect(addA.allMatches(sourceA), isNotEmpty);
      expect(
        addA.allMatches(sourceA).every((m) => m.input == sourceA),
        isTrue,
        reason:
            'pattern bound to indexA must not read indexB via the shared cache',
      );
    });

    test('comments, annotations and doc comments produce no mutations', () {
      const source = '''
// a line comment with a - b + c == d
/* a block comment with x * y / z */

/// A doc comment with 1 - 2.
@Deprecated('use - instead')
class Annotated {
  @override
  String toString() => 'Annotated';
}
''';
      expect(_mutated(createAstMutations(), source), isEmpty);
    });

    test('imports, exports and parts produce no mutations', () {
      const source = '''
import 'dart:math' as math;
import 'src/helper.dart' show helper;
export 'src/public.dart';
part 'src/part.dart';
''';
      expect(_mutated(createAstMutations(), source), isEmpty);
    });

    test('type annotations produce no mutations', () {
      const source = '''
List<int> values = <int>[];
Map<String, int> counts = <String, int>{};
void accepts(void Function(int, int) callback) {}
''';
      expect(_mutated(createAstMutations(), source), isEmpty);
    });
  });

  group('AST engine mutates executable code', () {
    test('arithmetic operator is replaced exactly', () {
      const source = 'int f(int a, int b) {\n  return a + b;\n}\n';
      final mutated = _mutatedBy('builtin.ast.arith.add', source);
      expect(mutated, ['int f(int a, int b) {\n  return a - b;\n}\n']);
      mutated.forEach(_expectParses);
    });

    test('comparison operator is replaced exactly', () {
      const source = 'bool f(int a, int b) {\n  return a == b;\n}\n';
      final mutated = _mutatedBy('builtin.ast.op.eq', source);
      expect(mutated, ['bool f(int a, int b) {\n  return a != b;\n}\n']);
      mutated.forEach(_expectParses);
    });

    test('logical operator is replaced exactly', () {
      const source = 'bool f(bool a, bool b) {\n  return a && b;\n}\n';
      final mutated = _mutatedBy('builtin.ast.logical.and', source);
      expect(mutated, ['bool f(bool a, bool b) {\n  return a || b;\n}\n']);
      mutated.forEach(_expectParses);
    });

    test('compound assignment is replaced exactly', () {
      const source = 'void f(int a) {\n  a += 1;\n}\n';
      final mutated = _mutatedBy('builtin.ast.op.add_assign', source);
      expect(mutated, ['void f(int a) {\n  a = 1;\n}\n']);
      mutated.forEach(_expectParses);
    });

    test('boolean literal is flipped', () {
      const source = 'bool f() {\n  return true;\n}\n';
      final mutated = _mutatedBy('builtin.ast.bool.literal', source);
      expect(mutated, ['bool f() {\n  return false;\n}\n']);
      mutated.forEach(_expectParses);
    });

    test('if condition is negated, forced true and forced false', () {
      const source = 'void f(bool x) {\n  if (x) {\n    print(1);\n  }\n}\n';
      final mutated = _mutatedBy('builtin.ast.if.condition', source);
      expect(mutated, hasLength(3));
      expect(mutated, contains(contains('if (!(x))')));
      expect(mutated, contains(contains('if (true)')));
      expect(mutated, contains(contains('if (false)')));
      mutated.forEach(_expectParses);
    });

    test('non empty collection literal is cleared', () {
      const source = 'List<int> f() {\n  return [1, 2, 3];\n}\n';
      final mutated = _mutatedBy('builtin.ast.list.clear', source);
      expect(mutated, ['List<int> f() {\n  return [];\n}\n']);
      mutated.forEach(_expectParses);
    });

    test('map literal is cleared', () {
      const source = "Map<String, int> f() {\n  return {'a': 1};\n}\n";
      final mutated = _mutatedBy('builtin.ast.list.clear', source);
      expect(mutated, ['Map<String, int> f() {\n  return {};\n}\n']);
      mutated.forEach(_expectParses);
    });

    test('void call statement is removed', () {
      const source = 'void f() {\n  print(1);\n  print(2);\n}\n';
      final mutated = _mutatedBy('builtin.ast.function.removeVoidCall', source);
      expect(mutated, hasLength(2));
      expect(mutated[0], 'void f() {\n  \n  print(2);\n}\n');
      expect(mutated[1], 'void f() {\n  print(1);\n  \n}\n');
      mutated.forEach(_expectParses);
    });

    test('awaited void call statement is removed', () {
      const source = 'void f() async {\n  await foo();\n}\n';
      final mutated = _mutatedBy('builtin.ast.function.removeVoidCall', source);
      expect(mutated, hasLength(1));
      expect(mutated[0], 'void f() async {\n  \n}\n');
      mutated.forEach(_expectParses);
    });

    test('awaited initialization is not a void call', () {
      const source =
          'Future<int> f() async {\n  final x = await foo();\n  return x;\n}\n';
      expect(
        _mutatedBy('builtin.ast.function.removeVoidCall', source),
        isEmpty,
      );
    });

    test('positional arguments are swapped', () {
      const source = 'int f(int a, int b) {\n  return add(a, b);\n}\n';
      final mutated = _mutatedBy('builtin.ast.function.arg2', source);
      expect(mutated, ['int f(int a, int b) {\n  return add(b, a);\n}\n']);
      mutated.forEach(_expectParses);
    });

    test('named arguments are not swapped', () {
      const source = 'int f(int a, int b) {\n  return add(a, named: b);\n}\n';
      expect(_mutatedBy('builtin.ast.function.arg2', source), isEmpty);
    });

    test('swap keeps a named argument between the swapped positionals', () {
      const source = 'void wrapper() {\n  f(a, x: 1, b);\n}\n';
      final mutated = _mutatedBy('builtin.ast.function.arg2', source);
      expect(mutated, hasLength(1));
      expect(mutated.single, contains('x: 1'));
      expect(mutated.single, contains('f(b, x: 1, a)'));
    });

    test('swap skips identical adjacent arguments', () {
      const source = 'void wrapper() {\n  f(a, a);\n}\n';
      expect(_mutatedBy('builtin.ast.function.arg2', source), isEmpty);
    });

    test('swap of two adjacent distinct positionals is exactly one mutant', () {
      const source = 'void wrapper() {\n  f(a, b);\n}\n';
      final mutated = _mutatedBy('builtin.ast.function.arg2', source);
      expect(mutated, hasLength(1));
      expect(mutated.single, contains('f(b, a)'));
    });

    test('every mutation of real code parses', () {
      const source = '''
int compute(int a, int b) {
  if (a > b) {
    return a + b;
  }
  final values = [a, b];
  print(values);
  return a - b;
}
''';
      final all = _mutated(createAstMutations(), source);
      expect(all, isNotEmpty);
      all.forEach(_expectParses);
    });
  });

  group('AST engine guards uncompilable Set and flow-promotion mutants', () {
    test('untyped set literal is not cleared', () {
      const source = 'void f() {\n  final s = {1, 2};\n  s.add(3);\n}\n';
      expect(_mutatedBy('builtin.ast.list.clear', source), isEmpty);
    });

    test('typed set literal is still cleared', () {
      const source = 'void f() {\n  final s = <int>{1, 2};\n  s.add(3);\n}\n';
      expect(_mutatedBy('builtin.ast.list.clear', source), [
        'void f() {\n  final s = <int>{};\n  s.add(3);\n}\n',
      ]);
    });

    test('map literal in a typed return is still cleared', () {
      const source = "Map<String, int> f() {\n  return {'a': 1};\n}\n";
      expect(_mutatedBy('builtin.ast.list.clear', source), [
        'Map<String, int> f() {\n  return {};\n}\n',
      ]);
    });

    test('null check if does not emit condition mutants', () {
      const source =
          'int f(int? x) {\n  if (x != null) {\n    return x.abs();\n  }\n'
          '  return 0;\n}\n';
      expect(_mutatedBy('builtin.ast.if.condition', source), isEmpty);
    });

    test('type test if does not emit condition mutants', () {
      const source =
          'int f(Object x) {\n  if (x is String) {\n    return x.length;\n  }\n'
          '  return 0;\n}\n';
      expect(_mutatedBy('builtin.ast.if.condition', source), isEmpty);
    });

    test(
      'compound null check with logical and does not emit condition mutants',
      () {
        const source =
            'int f(int? x) {\n  if (x != null && x.isEven) {\n'
            '    return x.abs();\n  }\n  return 0;\n}\n';
        expect(_mutatedBy('builtin.ast.if.condition', source), isEmpty);
      },
    );

    test('plain bool if still emits all three condition mutants', () {
      const source = 'void f(bool x) {\n  if (x) {\n    print(1);\n  }\n}\n';
      final mutated = _mutatedBy('builtin.ast.if.condition', source);
      expect(mutated, hasLength(3));
      expect(mutated, contains(contains('if (!(x))')));
      expect(mutated, contains(contains('if (true)')));
      expect(mutated, contains(contains('if (false)')));
      mutated.forEach(_expectParses);
    });

    test('plain comparison if still emits all three condition mutants', () {
      const source =
          'bool f(int a, int b) {\n  if (a > b) {\n    return true;\n  }\n'
          '  return false;\n}\n';
      final mutated = _mutatedBy('builtin.ast.if.condition', source);
      expect(mutated, hasLength(3));
      mutated.forEach(_expectParses);
    });
  });

  group('AST engine works with the existing filters', () {
    test('exclusions filter AST mutations', () {
      const source = 'int f(int a, int b) {\n  return a + b;\n}\n';
      final rule = _rule('builtin.ast.arith.add');
      expect(rule.allMutations(source, [], [LineRange(2, 2)]), isEmpty);
    });

    test('line whitelists filter AST mutations', () {
      const source = 'int f(int a, int b) {\n  return a + b;\n}\n';
      final rule = _rule('builtin.ast.arith.add');
      expect(rule.allMutations(source, [LineRange(1, 1)], []), isEmpty);
      expect(rule.allMutations(source, [LineRange(2, 2)], []), hasLength(1));
    });

    test('token and regex exclusions filter AST mutations', () {
      const source = 'int f(int a, int b) {\n  return a + b;\n}\n';
      final rule = _rule('builtin.ast.arith.add');
      expect(
        rule.allMutations(source, [], [TokenRange('return', ';')]),
        isEmpty,
      );
      expect(
        rule.allMutations(source, [], [RegexRange(RegExp(r'a \+ b'))]),
        isEmpty,
      );
      expect(
        rule.allMutations(source, [], [RegexRange(RegExp(r'a - b'))]),
        hasLength(1),
      );
    });
  });

  group('AST engine rule registry', () {
    test('every rule id is unique and stable', () {
      final ids = astRuleDefinitions.map((rule) => rule.id).toList();
      expect(ids.toSet().length, ids.length);
      expect(
        ids,
        containsAll([
          'builtin.ast.arith.add',
          'builtin.ast.op.eq',
          'builtin.ast.logical.and',
          'builtin.ast.op.add_assign',
          'builtin.ast.bool.literal',
          'builtin.ast.if.condition',
          'builtin.ast.list.clear',
          'builtin.ast.function.removeVoidCall',
          'builtin.ast.function.arg2',
        ]),
      );
    });

    test('rules can be individually disabled', () {
      final filtered = createAstMutations(
        disabledRules: {'builtin.ast.arith.add'},
      );
      final ids = filtered.map((rule) => rule.id);
      expect(ids, isNot(contains('builtin.ast.arith.add')));
      expect(ids, contains('builtin.ast.arith.sub'));
    });
  });

  group('AST engine fails closed', () {
    test('invalid dart is rejected with diagnostics', () {
      expect(
        () => validateDartSource('lib/broken.dart', 'int f( {\n'),
        throwsA(
          isA<MutationError>().having(
            (error) => error.cause,
            'cause',
            allOf(contains('lib/broken.dart'), contains('Expected')),
          ),
        ),
      );
    });

    test('patterns refuse to run on invalid dart', () {
      expect(
        () =>
            _rule('builtin.ast.arith.add')
                .allMutations('int f( {', [], [])
                .toList(),
        throwsA(isA<MutationError>()),
      );
    });
  });

  group('AST engine string-operand guard is operator-aware (issue 153)', () {
    test('equality with a string operand still mutates', () {
      const source = "bool f(String a) {\n  return a == 'x';\n}\n";
      final mutated = _mutatedBy('builtin.ast.op.eq', source);
      expect(
        mutated,
        isNotEmpty,
        reason: '== must mutate even when one operand is a string literal',
      );
      expect(
        mutated.any((m) => m.contains('!=')),
        isTrue,
        reason: '== must flip to !=',
      );
      mutated.forEach(_expectParses);
    });

    test('arithmetic with a string operand is still suppressed', () {
      const source = "String f() {\n  return 'a' + 'b';\n}\n";
      expect(
        _mutatedBy('builtin.ast.arith.add', source),
        isEmpty,
        reason: '+ must stay suppressed with a String operand (uncompilable)',
      );
    });

    test('relational comparison with a string operand still mutates', () {
      const source = "bool f(dynamic count) {\n  return count >= '5';\n}\n";
      final mutated = _mutatedBy('builtin.ast.op.geq', source);
      expect(
        mutated,
        isNotEmpty,
        reason: '>= must mutate even when one operand is a string literal',
      );
      expect(
        mutated,
        contains(contains("count > '5'")),
        reason: '>= must flip to >',
      );
      expect(
        mutated,
        isNot(contains("count >= '5'")),
        reason: 'the original >= must be replaced, not left intact',
      );
      mutated.forEach(_expectParses);
    });
  });
}
