// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/schema.dart';
import 'package:test/test.dart';

SchemaMutant mutantAt(
  String id,
  String source,
  String needle,
  String replacement, {
  int offset = 0,
}) {
  final start = source.indexOf(needle, offset);
  expect(
    start,
    greaterThanOrEqualTo(0),
    reason: 'needle "$needle" must be part of the source',
  );
  return SchemaMutant(id, start, start + needle.length, needle, replacement);
}

int lineCount(String text) => '\n'.allMatches(text).length;

void main() {
  group('expression guards', () {
    test('if condition is guarded inside the parentheses', () {
      const source =
          'void main() {\n  if (a == b) {\n    print("x");\n  }\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '==', '!='),
      ]);
      expect(plan.fallbacks, isEmpty);
      expect(plan.batches.length, 1);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(rendered, contains("if ((_mtOn('m0') ? (a != b) : (a == b))) {"));
      expect(lineCount(rendered), lineCount(source));
    });

    test('list element is guarded after splitting on commas', () {
      const source = 'var xs = [a == b, c];\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '==', '!='),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(rendered, contains("[(_mtOn('m0') ? (a != b) : (a == b)), c]"));
    });

    test('call argument is guarded after splitting on commas', () {
      const source = 'foo(a + b, c);\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '+', '-'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(rendered, contains("foo((_mtOn('m0') ? (a - b) : (a + b)), c);"));
    });

    test('for loop parts are split on semicolons', () {
      const source = 'for (var i = 0; i < n; i++) {}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '<', '>'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(
        rendered,
        contains("for (var i = 0; (_mtOn('m0') ? (i > n) : (i < n)); i++) {}"),
      );
    });

    test('expression bodied function is guarded after the arrow', () {
      const source = 'int add(int a, int b) => a + b;\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '+', '-'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(
        rendered,
        contains("int add(int a, int b) => (_mtOn('m0') ? (a - b) : (a + b));"),
      );
      expect(lineCount(rendered), lineCount(source));
    });

    test('multi-line chunks are not wrapped and keep the line count', () {
      const source = 'void main() {\n  foo(a +\n      b, c);\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '+', '-'),
      ]);
      // The statement guard cannot wrap an unbalanced line either, so the
      // mutant falls back to the classic path instead of duplicating the
      // chunk's newlines in a ternary.
      expect(plan.batches, isEmpty);
      expect(plan.fallbacks.length, 1);
    });

    test('declaration chunks are not wrapped as expressions', () {
      const source = 'void main() {\n  for (var i = 0; i < n; i++) {}\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '0', '1'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(
        rendered,
        contains(
          "if (_mtOn('m0')) { for (var i = 1; i < n; i++) {} } "
          'else { for (var i = 0; i < n; i++) {} }',
        ),
      );
      expect(lineCount(rendered), lineCount(source));
    });

    test('return expression is guarded', () {
      const source = 'int f() {\n  return a * b;\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '*', '/'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(rendered, contains("return (_mtOn('m0') ? (a / b) : (a * b));"));
    });
  });

  group('statement guards', () {
    test('whole line is guarded when there is no enclosing expression', () {
      const source = 'void main() {\n  foo();\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'foo', 'bar'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(
        rendered,
        contains("  if (_mtOn('m0')) { bar(); } else { foo(); }"),
      );
      expect(lineCount(rendered), lineCount(source));
    });

    test('trailing comment is kept outside of the guard', () {
      const source = 'void main() {\n  foo(); // keep me\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'foo', 'bar'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(
        rendered,
        contains("  if (_mtOn('m0')) { bar(); } else { foo(); } // keep me"),
      );
    });

    test('declaration initializer is guarded as an expression', () {
      const source = 'void main() {\n  final x = a == b;\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '==', '!='),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(
        rendered,
        contains("final x = (_mtOn('m0') ? (a != b) : (a == b));"),
      );
    });

    test('lines that are not statements are rejected', () {
      const source =
          'void main() {\n  switch (x) {\n    case 1:\n      break;\n  }\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '1', '2'),
      ]);
      expect(plan.batches, isEmpty);
      expect(plan.fallbacks.length, 1);
    });
  });

  group('fallbacks', () {
    test('mutation inside a string is not schema eligible', () {
      const source = 'var s = "abc";\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'abc', 'xyz'),
      ]);
      expect(plan.batches, isEmpty);
      expect(plan.fallbacks.length, 1);
    });

    test('multi line mutations are not schema eligible', () {
      const source = 'var s = "a\nb";\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'a\nb', 'ab'),
      ]);
      expect(plan.batches, isEmpty);
      expect(plan.fallbacks.length, 1);
    });

    test('part files are not schema eligible', () {
      const source = "part of 'main.dart';\n\nvoid foo() {\n  bar();\n}\n";
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'bar', 'baz'),
      ]);
      expect(plan.batches, isEmpty);
      expect(plan.fallbacks.length, 1);
      expect(plan.fallbacks.first.reason, contains('part'));
    });
  });

  group('batches', () {
    test('overlapping mutations are split into separate batches', () {
      const source = 'void main() {\n  if (a == b) {}\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '==', '!='),
        mutantAt('m1', source, 'a', 'c', offset: source.indexOf('if (')),
      ]);
      expect(plan.fallbacks, isEmpty);
      expect(plan.batches.length, 2);
      for (final batch in plan.batches) {
        expect(batch.length, 1);
      }
    });

    test('non overlapping mutations share one batch', () {
      const source = 'void main() {\n  foo();\n  bar();\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'foo', 'foo2'),
        mutantAt('m1', source, 'bar', 'bar2'),
      ]);
      expect(plan.fallbacks, isEmpty);
      expect(plan.batches.length, 1);
      expect(plan.batches.first.length, 2);
    });

    test('planning is deterministic', () {
      const source = 'void main() {\n  if (a == b) {}\n}\n';
      final mutants = [
        mutantAt('m0', source, '==', '!='),
        mutantAt('m1', source, 'a', 'c', offset: source.indexOf('if (')),
      ];
      final first = SchemaEngine.plan(source, mutants);
      final second = SchemaEngine.plan(source, mutants);
      expect(first.batches.length, second.batches.length);
      for (var i = 0; i < first.batches.length; ++i) {
        expect(
          first.batches[i].map((g) => g.guard).toList(),
          second.batches[i].map((g) => g.guard).toList(),
        );
      }
    });
  });

  group('helpers', () {
    test('are inserted after the last directive', () {
      const source = "import 'dart:math';\n\nvoid main() {\n  foo();\n}\n";
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'foo', 'bar'),
      ]);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      final import = rendered.indexOf("import 'dart:io' as _mtIo;");
      expect(import, greaterThan(rendered.indexOf("import 'dart:math';")));
      expect(import, lessThan(rendered.indexOf('void main()')));
    });

    test('do not collide with identifiers of the source', () {
      const source =
          'var _mtOn = 1;\nvar _mtIo = 2;\nvar _mtId = 3;\nvoid main() {\n  foo();\n}\n';
      final helpers = SchemaEngine.helpers(source);
      expect(helpers.guardFunction, isNot('_mtOn'));
      expect(helpers.ioPrefix, isNot('_mtIo'));
      expect(helpers.activeId, isNot('_mtId'));
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'foo', 'bar'),
      ]);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      expect(rendered, contains('${helpers.guardFunction}(\'m0\')'));
    });
  });

  group('mutant spans', () {
    test('replacement is derived from the mutated text', () {
      const source = 'foo(a);\n';
      final start = source.indexOf('a');
      final mutant = SchemaMutant.fromMutatedCode(
        'm0',
        start,
        start + 1,
        'foo(bb);\n',
        source,
      );
      expect(mutant.original, 'a');
      expect(mutant.replacement, 'bb');
    });

    test('guard keeps the line number of the mutated line', () {
      const source =
          'void main() {\n  if (a == b) {\n    print("x");\n  }\n}\n';
      final mutant = mutantAt('m0', source, '==', '!=');
      final plan = SchemaEngine.plan(source, [mutant]);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      int lineOf(String text, int position) =>
          '\n'.allMatches(text.substring(0, position)).length;
      final guardPosition = rendered.indexOf("_mtOn('m0')");
      expect(guardPosition, greaterThanOrEqualTo(0));
      expect(lineOf(rendered, guardPosition), lineOf(source, mutant.start));
    });
  });

  group('directive insertion with annotations', () {
    test('annotated library and import insert helpers after the last directive', () {
      const source =
          "@Deprecated('x')\nlibrary foo;\nimport 'dart:core';\nint f() => 1 + 2;\n";
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '1 + 2', '1 * 2'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      final ioImport = rendered.indexOf("import 'dart:io' as _mtIo;");
      expect(ioImport, greaterThan(rendered.indexOf('library foo;')));
      expect(ioImport, greaterThan(rendered.indexOf("import 'dart:core';")));
      expect(ioImport, lessThan(rendered.indexOf('int f()')));
    });

    test('annotated import inserts helpers after it', () {
      const source =
          "library foo;\n@Deprecated('x')\nimport 'dart:core';\nint f() => 1 + 2;\n";
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '1 + 2', '1 * 2'),
      ]);
      expect(plan.fallbacks, isEmpty);
      final rendered = SchemaEngine.render(source, plan.batches.first);
      final ioImport = rendered.indexOf("import 'dart:io' as _mtIo;");
      expect(ioImport, greaterThan(rendered.indexOf("import 'dart:core';")));
      expect(ioImport, lessThan(rendered.indexOf('int f()')));
    });

    test('annotated part of returns -1 from directiveInsertOffset', () {
      const source = "@Deprecated('x')\npart of 'main.dart';\nvoid f() {}\n";
      expect(SchemaEngine.directiveInsertOffset(source), -1);
    });
  });

  group('codeMask interpolation quotes', () {
    test('the mask stays string for the rest of the literal after an interpolation closes', () {
      // Wave-1 audit E2: the interpolation-close branch broke out of the
      // string walk, so everything after the first ${...} fell back to the
      // code-default mask and the string text got mutants emitted for it.
      const source = "var s = 'a \${x} b >= c';";
      final mask = codeMask(source);
      final ge = source.indexOf('>=');
      expect(
        ge,
        greaterThan(0),
        reason: 'the fixture carries >= in the literal',
      );
      expect(
        mask[ge],
        isFalse,
        reason: 'the >= after a closed interpolation is string text, not code',
      );
      expect(
        mask[source.indexOf("c';")],
        isFalse,
        reason: 'the literal tail past the interpolation stays string',
      );
    });
    test('nested quotes inside interpolation do not invert the mask', () {
      const source = "final s = '\${foo('bar')}';\nfoo(a + b);\n";
      final mask = codeMask(source);
      int range(String text) => source.indexOf(text);
      // the nested string 'bar' inside the interpolation is a string, not code
      final bar = range("'bar'");
      for (var i = bar; i < bar + 5; i++) {
        expect(
          mask[i],
          isFalse,
          reason: 'nested string char at $i should be non-code',
        );
      }
      // the interpolation's code (foo(...)) is code
      final fooCall = range('foo(');
      for (var i = fooCall; i < fooCall + 4; i++) {
        expect(
          mask[i],
          isTrue,
          reason: 'interpolation code at $i should be code',
        );
      }
      // code after the interpolation is still code (no inversion)
      final aPlusB = range('a + b');
      for (var i = aPlusB; i < aPlusB + 5; i++) {
        expect(
          mask[i],
          isTrue,
          reason: 'code after interpolation at $i should be code',
        );
      }
    });

    test('double declarations are not treated as do-statements (MT-09)', () {
      // GREEN pin (passes before and after the MT-09 fix): an initializer
      // line is intercepted by the expression guard before the statement
      // decision, so it is never statement-wrapped as a `do`. It pins the
      // expression-guard precedence contract, not the word-boundary fix
      // itself — the companion RED test below reaches the statement guard
      // and fails on the pre-fix code.
      const source = 'void main() {\n  double x = a + 1.0;\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'a + 1.0', 'a - 1.0'),
      ]);
      final rendered = plan.batches
          .map((batch) => SchemaEngine.render(source, batch))
          .join('\n');
      expect(
        rendered,
        isNot(contains("if (_mtOn('m0')) { double")),
        reason:
            '`double` starts with the `do` keyword prefix, but a '
            'declaration is not a wrappable statement: wrapping the whole '
            'line emits an uncompilable mutant (MT-09)',
      );
    });
  });

  group('MT-09 keyword word boundaries', () {
    test('a double-typed expression-bodied function with a default value is not statement-wrapped (MT-09)', () {
      // RED regression test for the MT-09 word-boundary fix. The mutant on
      // the default value lands before the `=>`, so the expression guard
      // cannot take it and the statement guard decides. The pre-fix
      // `startsWith('do')` misclassified the `double` return type as a
      // do-statement and wrapped the whole declaration line — emitting an
      // uncompilable declaration inside a block. The word boundary now
      // rejects the line via the method-declaration rule and it falls back.
      const source = 'double foo(int a = 1) => a * 2;\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, '1', '2'),
      ]);
      expect(
        plan.batches,
        isEmpty,
        reason:
            'the declaration line must not be wrapped as a statement guard '
            '(the pre-fix code wrapped it whole, uncompilable) (MT-09)',
      );
      expect(
        plan.fallbacks,
        isNotEmpty,
        reason:
            'the mutant is handled by the classic fallback path, not a '
            'broken statement wrap (MT-09)',
      );
    });

    test('initializer-less double declaration reaches the statement guard unchanged (MT-09 residual gap inert)', () {
      // Characterization (not RED): `double x;` has no initializer, so the
      // expression guard does not intercept it and it reaches the statement
      // decision. The word boundary does not change its treatment — the
      // pre-fix and post-fix planners wrap the whole line identically
      // (`if (_mtOn('m0')) { double y; } else { double x; }`), so the
      // residual gap is inert for observable output. Pins current behavior
      // only; the mutant is synthetic to force the planner's decision.
      const source = 'void main() {\n  double x;\n}\n';
      final plan = SchemaEngine.plan(source, [
        mutantAt('m0', source, 'x', 'y'),
      ]);
      expect(plan.batches, isNotEmpty);
      final rendered = plan.batches
          .map((batch) => SchemaEngine.render(source, batch))
          .join('\n');
      expect(
        rendered,
        contains("if (_mtOn('m0')) { double y; } else { double x; }"),
        reason:
            'an initializer-less double declaration is statement-wrapped '
            'before and after the MT-09 fix identically (inert gap)',
      );
    });
  });
}
