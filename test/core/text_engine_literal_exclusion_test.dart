// Copyright 2026, domohuhn.
// License: BSD-3-Clause.
// See LICENSE for the full text.

import 'dart:io';

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';
import 'package:zuraffa_mutation_test/src/core/text_literal_ranges.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

import 'mock_platform_factory.dart';
import 'mock_test_runner.dart';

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

  test('fallback runMutationTest path also excludes string literals', () async {
    // MT-04: the non-planned run built its FileMutationIndex from the RAW
    // configuration exclusions, skipping `textExclusionsFor` — the default
    // text engine mutated operators inside string literals on this path that
    // the planned path excluded.
    const source = '''
const s = 'a + b';
int add(int a, int b) => a + b;
int sub(int a, int b) => a - b;
''';
    final dir = Directory.systemTemp.createTempSync('lit-excl-fb-');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/source.dart').writeAsStringSync(source);
    final config = File('${dir.path}/config.xml')
      ..writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>${dir.path}/source.dart</file>
  </files>
  <commands>
    <command group="test" expected-return="0">true</command>
  </commands>
</mutations>''');
    final mt = MutationTest(
      [config.path],
      '${dir.path}/out',
      true,
      false,
      ReportFormat.NONE,
      allowLocalFull: true,
      quiet: true,
      platform: MockPlatformFactory(),
    );
    final factory = mt.platformFactory as MockPlatformFactory;
    final system = factory.system!;
    system.useRealFileSystem = true;
    (factory.createTestRunner() as MockTestRunner).rvReport = TestReport(
      TestResult.Undetected,
    );
    // No plan() first: runMutationTest() falls back to collecting mutants
    // through the non-planned paths under test.
    await mt.runMutationTest();

    expect(
      system.fileTexts,
      isNotEmpty,
      reason: 'the run must produce mutant writes to reason about',
    );
    for (final text in system.fileTexts) {
      expect(
        text,
        contains("const s = 'a + b';"),
        reason:
            'every mutant must keep the string literal intact; saw: '
            '${text.split('\n').where((l) => l.contains('const s')).join(' | ')}',
      );
    }
  });
}
