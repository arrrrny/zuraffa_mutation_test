// Copyright 2026, domohuhn.
// License: BSD-3-Clause.
// See LICENSE for the full text.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/mutant_plan.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';
import 'package:zuraffa_mutation_test/src/core/text_literal_ranges.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

/// Plans [source] with the default text engine and returns the mutants.
Future<MutantPlan> _plan(String source) async {
  final dir = Directory.systemTemp.createTempSync('lit-excl-');
  addTearDown(() => dir.deleteSync(recursive: true));
  final sourceFile = File('${dir.path}/source.dart')..writeAsStringSync(source);
  final config = File('${dir.path}/config.xml')
    ..writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>${sourceFile.path}</file>
  </files>
  <commands>
    <command group="test" expected-return="0">true</command>
  </commands>
</mutations>''');
  final mt = MutationTest(
    [config.path],
    '${dir.path}/out',
    true,
    true,
    ReportFormat.NONE,
    allowLocalFull: true,
    quiet: true,
  );
  return mt.plan();
}

bool inNonCode(List<Range> ranges, String source, MutantDescriptor m) =>
    ranges.any(
      (r) =>
          r.isInRange(source, m.matchStart) || r.isInRange(source, m.matchEnd),
    );

void main() {
  test('text engine plans no mutants inside string/regex literals', () async {
    // The issue's mutants: plain strings and RegExp(r"...") raw strings.
    const source = '''
const dash = '-';
const slash = '/';
final raw = r'^\\/+';
''';
    final plan = await _plan(source);
    // Before the fix the arithmetic text rules mutate the operators inside the
    // literals; after the fix every one of them is excluded.
    expect(
      plan.mutants,
      isEmpty,
      reason:
          'expected no mutant inside string/regex literals, got: '
          '${plan.mutants.map((m) => 'line ${m.line} [${m.matchStart},${m.matchEnd})').join(', ')}',
    );
  });

  test(
    'text engine still mutates real code and skips literals (mixed file)',
    () async {
      const source = '''
const dash = '-';
final raw = r'^\\/+';
int add(int a, int b) => a + b;
int sub(int a, int b) => a - b;
''';
      final plan = await _plan(source);
      expect(
        plan.mutants,
        isNotEmpty,
        reason: 'real arithmetic must still be mutated',
      );
      final nonCode = dartNonCodeRanges(source);
      for (final m in plan.mutants) {
        expect(
          inNonCode(nonCode, source, m),
          isFalse,
          reason:
              'mutant at [${m.matchStart},${m.matchEnd}) (line ${m.line}) '
              'falls inside a string/regex literal',
        );
      }
    },
  );
}
