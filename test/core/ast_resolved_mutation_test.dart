// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/ast_resolved_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/errors.dart';
import 'package:zuraffa_mutation_test/src/core/replacements.dart';

import 'mock_system_interactions.dart';

const _pubspec = '''
name: ast_resolved_fixture
environment:
  sdk: ">=3.0.0 <4.0.0"
''';

/// The result of generating the mutants of one fixture with the resolved
/// engine and analyzing the project (original + every mutant) with
/// `dart analyze`.
typedef _Case = ({
  Map<String, List<String>> mutantsByRule,
  List<String> errors,
});

/// Generates every mutant of [source] with the resolved engine, writes each
/// mutant next to the original into a throwaway package, and analyzes the
/// whole package with `dart analyze`. Returns the mutants per rule id and the
/// ERROR diagnostics (empty means every mutant compiles).
Future<_Case> _runResolvedCase(String source, String name) async {
  final project = await Directory.systemTemp.createTemp('ast_resolved_proj_');
  await File('${project.path}/pubspec.yaml').writeAsString(_pubspec);
  final fixture = File('${project.path}/$name.dart');
  await fixture.writeAsString(source);

  final engine = ResolvedAstEngine(project.path);
  final mutantsByRule = <String, List<String>>{};
  final mutantFiles = <File>[];
  var mutantIndex = 0;
  try {
    final mutations = await engine.mutationsForFile(fixture.path);
    for (final mutation in mutations) {
      final texts = [
        for (final mutant in mutation.allMutations(source, [], [])) mutant.text,
      ];
      if (texts.isEmpty) continue;
      (mutantsByRule[mutation.id!] ??= []).addAll(texts);
      for (final text in texts) {
        final file = File('${project.path}/mut_$mutantIndex.dart');
        await file.writeAsString(text);
        mutantFiles.add(file);
        mutantIndex += 1;
      }
    }
  } finally {
    await engine.dispose();
  }

  final result = await Process.run(Platform.resolvedExecutable, [
    'analyze',
    '--format=json',
    project.path,
  ]);
  await project.delete(recursive: true);
  return (
    mutantsByRule: mutantsByRule,
    errors: _errorsFromJson(result.stdout as String, result.stderr as String),
  );
}

/// The ERROR diagnostics of a `dart analyze --format=json` run. Falls back to
/// the raw output when the analyzer did not emit JSON (a crash), so a broken
/// run fails loudly instead of reading as "clean".
List<String> _errorsFromJson(String stdout, String stderr) {
  Object? decoded;
  try {
    decoded = jsonDecode(stdout);
  } catch (_) {
    return [
      'dart analyze produced no JSON: ${stderr.isEmpty ? stdout : stderr}',
    ];
  }
  final diagnostics = (decoded as Map)['diagnostics'] as List;
  return diagnostics
      .where((diagnostic) => diagnostic['severity'] == 'ERROR')
      .map(
        (diagnostic) =>
            '${diagnostic['location']['file']}: ${diagnostic['problemMessage']}',
      )
      .toList();
}

void main() {
  test('ast_resolved_mutation re-exports the mutation API (MT-18)', () {
    // The import that used to pull Mutation/allMutations in is now an
    // export: a caller of this library reaches Mutation.allMutations without
    // importing mutation.dart directly. This test compiles only while the
    // export exists and the extension binds.
    final rule = Mutation(0, 'x')..replacements.add(LiteralReplacement('X'));
    final mutants = rule.allMutations('abc x def', [], []).toList();
    expect(mutants, isNotEmpty);
    expect(mutants.first.text, 'abc X def');
  });

  group('ast-resolved engine: uncompilable mutants are not produced', () {
    test('String + String emits no arithmetic mutant and compiles', () async {
      final result = await _runResolvedCase(
        'String f(String a, String b) => a + b;\n',
        'string_add',
      );
      expect(
        result.mutantsByRule['builtin.ast.arith.add'] ?? const [],
        isEmpty,
        reason: 'String + String must not produce an arithmetic mutant',
      );
      expect(result.errors, isEmpty, reason: 'all mutants must compile');
    });

    test(
      'int * int in an int context emits no *->/ mutant and compiles',
      () async {
        final result = await _runResolvedCase(
          'int f(int a, int b) {\n  int c = a * b;\n  return c;\n}\n',
          'int_mul_int',
        );
        expect(
          result.mutantsByRule['builtin.ast.arith.mul'] ?? const [],
          isEmpty,
          reason: '* -> / must be skipped when the context is int',
        );
        expect(result.errors, isEmpty, reason: 'all mutants must compile');
      },
    );

    test(
      'mismatched g(int, String) arguments are not swapped and compile',
      () async {
        final result = await _runResolvedCase(
          'void g(int a, String b) {}\nvoid f() { g(1, "hi"); }\n',
          'mismatched_args',
        );
        expect(
          result.mutantsByRule['builtin.ast.function.arg2'] ?? const [],
          isEmpty,
          reason: 'g(1, "hi") must not be swapped (int/String mismatch)',
        );
        expect(result.errors, isEmpty, reason: 'all mutants must compile');
      },
    );

    test(
      'named argument between swapped positionals is not dropped and compiles',
      () async {
        final result = await _runResolvedCase(
          'void g(int a, int b, {required String key}) {}\n'
              'void f() { g(1, key: "x", 2); }\n',
          'named_arg_between_swaps',
        );
        expect(
          result.mutantsByRule['builtin.ast.function.arg2'] ?? const [],
          isEmpty,
          reason:
              'a named argument between the swapped positionals must not '
              'be dropped from the mutant (uncompilable)',
        );
        expect(result.errors, isEmpty, reason: 'all mutants must compile');
      },
    );

    test(
      'inferred Set<int> literal is cleared type-safely and compiles',
      () async {
        final result = await _runResolvedCase(
          'void f() {\n  final s = {1, 2};\n  s.add(3);\n}\n',
          'untyped_set',
        );
        expect(
          result.mutantsByRule['builtin.ast.list.clear'] ?? const [],
          isNotEmpty,
          reason:
              'the resolved engine must clear the inferred Set<int> literal',
        );
        expect(
          result.mutantsByRule['builtin.ast.list.clear']!.any(
            (mutant) => mutant.contains('<int>{}'),
          ),
          isTrue,
          reason: 'the clear must carry the resolved element type <int>{}',
        );
        expect(result.errors, isEmpty, reason: 'all mutants must compile');
      },
    );

    test('null-check if emits no condition mutants and compiles', () async {
      final result = await _runResolvedCase(
        'int f(int? x) {\n  if (x != null) {\n    return x.abs();\n  }\n  return 0;\n}\n',
        'null_check_if',
      );
      expect(
        result.mutantsByRule['builtin.ast.if.condition'] ?? const [],
        isEmpty,
        reason:
            'a null-check if must not emit condition mutants (flow promotion)',
      );
      expect(
        result.mutantsByRule['builtin.ast.op.neq'] ?? const [],
        isEmpty,
        reason:
            'the null-check comparison itself must not be mutated '
            '(flipping it would break promotion in the body)',
      );
      expect(result.errors, isEmpty, reason: 'all mutants must compile');
    });

    test('type-test if emits no condition mutants and compiles', () async {
      final result = await _runResolvedCase(
        'int f(Object x) {\n  if (x is String) {\n    return x.length;\n  }\n  return 0;\n}\n',
        'type_test_if',
      );
      expect(
        result.mutantsByRule['builtin.ast.if.condition'] ?? const [],
        isEmpty,
        reason: 'an `is` type-test if must not emit condition mutants',
      );
      expect(result.errors, isEmpty, reason: 'all mutants must compile');
    });
  });

  group('ast-resolved engine: valid mutations still emit and compile', () {
    test('>= mutates to > (single inversion), never to <', () async {
      final result = await _runResolvedCase(
        'bool f(int a, int b) {\n  return a >= b;\n}\n',
        'ge_boundary',
      );
      final mutants =
          result.mutantsByRule['builtin.ast.op.geq'] ?? const <String>[];
      expect(mutants, isNotEmpty, reason: '>= must emit its boundary mutant');
      expect(
        mutants.any((mutant) => mutant.contains('a > b')),
        isTrue,
        reason:
            '>= must mutate to > — mutating to < double-inverts the '
            'boundary and skips it',
      );
      expect(
        mutants.any((mutant) => mutant.contains('a < b')),
        isFalse,
        reason: 'the < mutant of >= skips the boundary; it must not be emitted',
      );
      expect(result.errors, isEmpty, reason: 'all mutants must compile');
    });
    test('int + int still mutates and compiles', () async {
      final result = await _runResolvedCase(
        'int f(int a, int b) {\n  return a + b;\n}\n',
        'int_add',
      );
      expect(
        result.mutantsByRule['builtin.ast.arith.add'] ?? const [],
        isNotEmpty,
        reason: 'int + int must still mutate (+ and - swaps)',
      );
      expect(result.errors, isEmpty, reason: 'all mutants must compile');
    });

    test(
      'double * double still mutates (including *->/) and compiles',
      () async {
        final result = await _runResolvedCase(
          'double f(double a, double b) {\n  return a * b;\n}\n',
          'double_mul',
        );
        expect(
          result.mutantsByRule['builtin.ast.arith.mul'] ?? const [],
          isNotEmpty,
          reason: 'double * double must still mutate, including *->/',
        );
        expect(
          result.mutantsByRule['builtin.ast.arith.mul']!.any(
            (mutant) => mutant.contains('a / b'),
          ),
          isTrue,
          reason: 'the *->/ mutant must be emitted for a double context',
        );
        expect(result.errors, isEmpty, reason: 'all mutants must compile');
      },
    );

    test('matching g(int, int) arguments are swapped and compile', () async {
      final result = await _runResolvedCase(
        'void g(int a, int b) {}\nvoid f() { g(1, 2); }\n',
        'matching_args',
      );
      expect(
        result.mutantsByRule['builtin.ast.function.arg2'] ?? const [],
        isNotEmpty,
        reason: 'g(1, 2) must still swap (both directions assignable)',
      );
      expect(result.errors, isEmpty, reason: 'all mutants must compile');
    });

    test('plain bool if still emits condition mutants and compiles', () async {
      final result = await _runResolvedCase(
        'void f(bool x) {\n  if (x) {\n    print(1);\n  }\n}\n',
        'bool_if',
      );
      expect(
        result.mutantsByRule['builtin.ast.if.condition'] ?? const [],
        hasLength(3),
        reason: 'a plain bool if must emit all three condition mutants',
      );
      expect(result.errors, isEmpty, reason: 'all mutants must compile');
    });
  });

  group('ast-resolved engine: safe and unsafe operators coexist per file', () {
    test('int + int mutates while int * int to / is skipped', () async {
      final result = await _runResolvedCase(
        'int f(int a, int b) {\n'
            '  int c = a + b;\n'
            '  int d = a * b;\n'
            '  return c + d;\n'
            '}\n',
        'mixed_arith',
      );
      expect(
        result.mutantsByRule['builtin.ast.arith.add'] ?? const [],
        isNotEmpty,
        reason: 'the int + int addition must still mutate',
      );
      expect(
        result.mutantsByRule['builtin.ast.arith.mul'] ?? const [],
        isEmpty,
        reason: 'the int * int *->/ must be skipped (int context)',
      );
      expect(result.errors, isEmpty, reason: 'all mutants must compile');
    });
  });

  group('ast-resolved engine configuration wiring', () {
    test('<engine mode="ast-resolved"/> parses to astResolved', () {
      final configuration = Configuration(MockSystemInteractions(), true);
      configuration.parseXMLString(_engine('ast-resolved'));
      expect(configuration.engine, MutationEngine.astResolved);
    });

    test('<engine mode="ast"/> still parses to ast (default untouched)', () {
      final configuration = Configuration(MockSystemInteractions(), true);
      configuration.parseXMLString(_engine('ast'));
      expect(configuration.engine, MutationEngine.ast);
    });

    test('an unknown engine mode is rejected', () {
      final configuration = Configuration(MockSystemInteractions(), true);
      expect(
        () => configuration.parseXMLString(_engine('bytecode')),
        throwsA(isA<MutationError>()),
      );
    });

    test('ast rule toggles work under ast-resolved', () {
      final configuration = Configuration(MockSystemInteractions(), true);
      configuration.parseXMLString(
        _engineWithToggle('ast-resolved', 'builtin.ast.arith.add'),
      );
      expect(configuration.engine, MutationEngine.astResolved);
      expect(configuration.disabledAstRules, contains('builtin.ast.arith.add'));
    });
  });

  group('ast-resolved engine: default ast behavior is unchanged', () {
    test('the syntactic ast engine is unchanged: int + int still mutates', () {
      // The syntactic engine is untouched by this change and still mutates
      // valid int arithmetic. (It also mutates String-typed parameters — it
      // only guards string literals — which is exactly the uncompilable
      // class the resolved engine eliminates; see the String + String case
      // above, which the resolved engine filters to zero mutants.)
      const source = 'int f(int a, int b) {\n  return a + b;\n}\n';
      final arithmetic = createAstMutations()
          .where((rule) => rule.id == 'builtin.ast.arith.add')
          .toList();
      final mutants = <String>[
        for (final rule in arithmetic)
          for (final mutant in rule.allMutations(source, [], [])) mutant.text,
      ];
      expect(mutants, hasLength(1));
      expect(mutants.single, contains('a - b'));
    });
  });

  group('wave 2: expression parity (E6)', () {
    test(
      'await statements and interpolation expressions mutate like ast mode',
      () async {
        final result = await _runResolvedCase('''
Future<String> run(Future<void> Function() task, int a, int b) async {
  await task();
  return 'sum=\${a + b}';
}
''', 'await_and_interp');
        expect(
          result.mutantsByRule['builtin.ast.function.removeVoidCall'] ??
              const [],
          isNotEmpty,
          reason: 'await task(); must yield the void-call removal',
        );
        expect(
          result.mutantsByRule['builtin.ast.arith.add'] ?? const [],
          anyElement(contains('a - b')),
          reason: 'the interpolation expression must be reached and mutated',
        );
        expect(result.errors, isEmpty, reason: 'all mutants must compile');
      },
    );
  });

  group('ResolvedAstRuleIndex', () {
    test('all rules of one file share a single-pass traversal index', () async {
      final project = await Directory.systemTemp.createTemp(
        'ast_resolved_idx_',
      );
      await File('${project.path}/pubspec.yaml').writeAsString(_pubspec);
      final fixture = File('${project.path}/idx_fixture.dart');
      await fixture.writeAsString('''
class Foo {
  int add(int a, int b) => a + b;
  bool isBig(int v) => v > 10;
  String greet(String name) => 'hi ' + name;
}
''');
      final engine = ResolvedAstEngine(project.path);
      try {
        final mutations = await engine.mutationsForFile(fixture.path);
        expect(
          mutations,
          isNotEmpty,
          reason: 'the fixture must fire AST rules',
        );
        final indexes = <Object?>[
          for (final mutation in mutations)
            (mutation.pattern as dynamic).ruleIndex as Object?,
        ];
        for (var i = 1; i < indexes.length; i++) {
          expect(
            identical(indexes[i], indexes.first),
            isTrue,
            reason:
                'every ResolvedAstPattern of one file must share one '
                'ResolvedAstRuleIndex (single collector walk per file)',
          );
        }
      } finally {
        await engine.dispose();
      }
      await project.delete(recursive: true);
    });

    test('swapArguments skips identical adjacent arguments (MT-05)', () async {
      final project = await Directory.systemTemp.createTemp(
        'ast_resolved_swap_',
      );
      await File('${project.path}/pubspec.yaml').writeAsString(_pubspec);
      final fixture = File('${project.path}/swap_fixture.dart');
      const source = '''
void f(int a, int b) {}
void g(int x) {
  f(x, x);
  f(1, 1);
}
''';
      await fixture.writeAsString(source);
      final engine = ResolvedAstEngine(project.path);
      try {
        final mutations = await engine.mutationsForFile(fixture.path);
        final swaps = <String>[];
        for (final mutation in mutations) {
          if (mutation.id != AstRuleIds.swapArguments) continue;
          for (final mutant in mutation.allMutations(source, [], [])) {
            swaps.add(mutant.text);
          }
        }
        expect(
          swaps,
          isEmpty,
          reason:
              'swapping identical arguments is a no-op mutant: it survives '
              'every sweep and only burns shard time (${swaps.join(' | ')})',
        );
      } finally {
        await engine.dispose();
      }
      await project.delete(recursive: true);
    });

    test('reuses one AstPattern handle per rule id (MT-13)', () async {
      final project = await Directory.systemTemp.createTemp(
        'ast_resolved_pattern_',
      );
      await File('${project.path}/pubspec.yaml').writeAsString(_pubspec);
      final fixture = File('${project.path}/pattern_fixture.dart');
      // Two additions: the arith.add rule yields two matches that must share
      // one AstPattern handle instead of allocating a fresh one per match.
      await fixture.writeAsString('int f(int a, int b, int c) => a + b + c;\n');
      final engine = ResolvedAstEngine(project.path);
      try {
        final mutations = await engine.mutationsForFile(fixture.path);
        final add = mutations.singleWhere((m) => m.id == AstRuleIds.arithAdd);
        final matches = add.pattern
            .allMatches(await fixture.readAsString())
            .toList();
        expect(matches, hasLength(2));
        expect(
          identical(matches[0].pattern, matches[1].pattern),
          isTrue,
          reason:
              'every match of one rule must carry the same AstPattern handle '
              '(one allocation per rule per file, not per match)',
        );
      } finally {
        await engine.dispose();
      }
      await project.delete(recursive: true);
    });

    test('adjacent strings reach the interpolated expression (MT-06)', () async {
      final project = await Directory.systemTemp.createTemp(
        'ast_resolved_adj_',
      );
      await File('${project.path}/pubspec.yaml').writeAsString(_pubspec);
      final fixture = File('${project.path}/adj_fixture.dart');
      const source = '''
String f(int a, int b) => 'sum=' '\${a + b}';
''';
      await fixture.writeAsString(source);
      final engine = ResolvedAstEngine(project.path);
      try {
        final mutations = await engine.mutationsForFile(fixture.path);
        final arith = <String>[];
        for (final mutation in mutations) {
          if (mutation.id != AstRuleIds.arithAdd) continue;
          for (final mutant in mutation.allMutations(source, [], [])) {
            arith.add(mutant.text);
          }
        }
        expect(
          arith,
          isNotEmpty,
          reason:
              'the interpolated expression inside an adjacent-string pair '
              'must be visited: adjacent strings concatenate at compile time, '
              'so the interpolation is real code the sweep must judge '
              '(got: \$arith)',
        );
      } finally {
        await engine.dispose();
      }
      await project.delete(recursive: true);
    });
  });
}

String _engine(String mode) =>
    '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <engine mode="$mode"/>
</mutations>
''';

String _engineWithToggle(String mode, String ruleId) =>
    '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2">
  <engine mode="$mode">
    <rule id="$ruleId" enabled="false"/>
  </engine>
</mutations>
''';
