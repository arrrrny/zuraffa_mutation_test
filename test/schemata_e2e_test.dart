// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:test/test.dart';

/// End to end test of the schemata mode against a real Dart fixture.
///
/// The fixture is a tiny package whose test command is a compiled kernel
/// snapshot: the compile command runs once per schema batch, every mutant is
/// then evaluated by switching MUTATION_TEST_ACTIVE_ID at runtime.
const calcSource = '''
int add(int a, int b) => a + b;

bool same(int a, int b) => a == b;

bool isZero(int x) => x == 0;

bool isOne(int x) => x == 1;

String describe(int x) {
  if (x > 0) {
    return 'positive';
  }
  return 'non positive';
}
''';

const checkSource = '''
import '../lib/calc.dart';

void main() {
  if (add(2, 3) != 5) throw 'add is broken';
  if (!isZero(0)) throw 'isZero(0) is broken';
  if (isZero(1)) throw 'isZero(1) is broken';
  if (describe(3) != 'positive') throw 'describe(3) is broken';
  // same and isOne are intentionally not tested
}
''';

const rulesSource = '''
<mutations version="1.1">
  <files>
    <file>CALC_PATH</file>
  </files>
  <rules>
    <regex id="eq" pattern="=="><mutation text="!="/></regex>
    <regex id="plus" pattern="\\+"><mutation text="-"/></regex>
    <regex id="string" pattern="'positive'"><mutation text="'negative'"/></regex>
  </rules>
  <commands>
    <command group="compile" working-directory="FIXTURE_PATH">sh tool/compile.sh</command>
    <command group="test" working-directory="FIXTURE_PATH">DART_PATH build/check.dill</command>
  </commands>
</mutations>''';

void main() {
  late Directory fixture;
  final dart = Platform.resolvedExecutable;
  late String calcFile;

  setUp(() {
    fixture = Directory.systemTemp.createTempSync('schemata-e2e-');
    calcFile = '${fixture.path}/lib/calc.dart';
    Directory('${fixture.path}/lib').createSync(recursive: true);
    Directory('${fixture.path}/tool').createSync(recursive: true);
    File(calcFile).writeAsStringSync(calcSource);
    File('${fixture.path}/tool/check.dart').writeAsStringSync(checkSource);
    File('${fixture.path}/tool/compile.sh').writeAsStringSync('''
#!/bin/sh
set -e
echo compile >> compile-count.txt
mkdir -p build
"$dart" compile kernel tool/check.dart -o build/check.dill > /dev/null
''');
    File('${fixture.path}/rules.xml').writeAsStringSync(
      rulesSource
          .replaceAll('CALC_PATH', calcFile)
          .replaceAll('FIXTURE_PATH', fixture.path)
          .replaceAll('DART_PATH', dart),
    );
  });

  tearDown(() {
    fixture.deleteSync(recursive: true);
  });

  int compileCount() {
    final file = File('${fixture.path}/compile-count.txt');
    if (!file.existsSync()) {
      return 0;
    }
    return file.readAsLinesSync().length;
  }

  void resetCompileCount() {
    final file = File('${fixture.path}/compile-count.txt');
    if (file.existsSync()) {
      file.deleteSync();
    }
  }

  Future<Map<String, String>> run({required bool schemata}) async {
    final mutations = MutationTest(
      ['${fixture.path}/rules.xml'],
      '${fixture.path}/out',
      false,
      false,
      ReportFormat.NONE,
      builtinRules: false,
      quiet: true,
      allowLocalFull: true,
      schemata: schemata,
    );
    await mutations.runMutationTest();
    final results = mutations.reporter.testedFiles[calcFile]!;
    final verdicts = <String, String>{};
    void add(List<MutatedLine> lines, String verdict) {
      for (final line in lines) {
        // every mutant gets a unique key: rule, replacement, line and span
        verdicts['${line.mutation.index}:${line.replacementIndex}:'
                '${line.line}:${line.start}:${line.end}:${line.mutated}'] =
            verdict;
      }
    }

    add(results.detectedMutations, 'detected');
    add(results.undetectedMutations, 'undetected');
    add(results.timeoutMutations, 'timeout');
    add(results.notCoveredByTests, 'notCovered');
    return verdicts;
  }

  // WORKAROUND(schemata-e2e-timeout): https://github.com/arrrrny/zuraffa_mutation_test/issues/273 — .workarounds/schemata-e2e-timeout/workaround.md
  test(
    'schemata matches classic verdicts and compiles once per batch',
    () async {
      final classic = await run(schemata: false);
      final classicCompiles = compileCount();
      expect(File(calcFile).readAsStringSync(), calcSource);
      resetCompileCount();

      final schema = await run(schemata: true);
      final schemaCompiles = compileCount();
      expect(File(calcFile).readAsStringSync(), calcSource);

      print('classic verdicts: $classic');
      print('schema verdicts: $schema');
      print(
        'MILESTONE: compile once - classic=$classicCompiles '
        'schemata=$schemaCompiles',
      );
      // The string-literal mutant on describe's `return 'negative'` line is no
      // longer planned: the text engine now excludes string literals (#2635),
      // so classic has 4 (add/isZero/same/isOne). schemata still matches
      // classic and compiles once per batch -- the assertions below.
      expect(classic.length, 4);
      expect(classic.values.toSet(), containsAll(['detected', 'undetected']));
      expect(schema, classic);
      expect(
        classicCompiles,
        5,
        reason:
            'one compile for the initial test check and one per mutant '
            '(4 classic mutants after the #2635 string-literal exclusion)',
      );
      expect(
        schemaCompiles,
        2,
        reason:
            'one compile for the initial test check and one for the single '
            'schema batch -- the #2635 string mutant no longer plans, so there '
            'is no classic-fallback compile',
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
