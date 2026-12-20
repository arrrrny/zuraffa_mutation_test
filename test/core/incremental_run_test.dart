// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/reports/command_line_report.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
import 'mock_system_interactions.dart';
import 'mock_test_runner.dart';

const file1Path = 'source1.dart';
const file1 = '''

int conditions(int a, int b, int c) {
  if (a == b && (a < c || b > c || b == c)) {
    return a + c;
  } else if (b <= 0 && c > 0) {
    return a - b;
  }
  for (var i = 0; i < 10; ++i) {}
  var i = 0;
  while (i < 10) {
    ++i;
  }
  return a * b + c;
}
''';

const file2Path = 'source2.dart';
const file2 = r'''

class TestData {
  String text = 'default';

  String format(double y) {
    if (y <= 0.0 && text != '') {
      return '$text $y';
    }
    return 'default $y';
  }
}
''';

const testFilePath = 'test/source_test.dart';
const configPath = 'input.xml';
const config =
    '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>$file1Path</file>
    <file>$file2Path</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">dart test</command>
  </commands>
</mutations>''';

/// A runner that simulates a system interrupt after [abortAfter] mutants.
class AbortingTestRunner extends MockTestRunner {
  AbortingTestRunner(this.abortAfter, this.onAbort);

  final int abortAfter;
  final void Function() onAbort;
  int mutantRuns = 0;

  @override
  Future<TestReport> run(
    Configuration config,
    SystemInteractions system, {
    bool outputOnFailure = false,
    Map<String, String>? environment,
    bool Function(Command)? include,
    bool allowEarlyKill = true,
    String? targetFile,
    List<String>? testTargets,
  }) async {
    final report = await super.run(
      config,
      system,
      outputOnFailure: outputOnFailure,
      environment: environment,
      include: include,
      allowEarlyKill: allowEarlyKill,
      targetFile: targetFile,
    );
    if (allowEarlyKill) {
      mutantRuns += 1;
      if (mutantRuns == abortAfter) {
        onAbort();
      }
    }
    return report;
  }
}

MutationTest createIncrementalTest({
  String? cacheDirectory,
  String? resumeFile,
  MockTestRunner? runner,
  List<String> extraLibraryFiles = const [],
}) {
  final mutations = MutationTest(
    [configPath],
    'out',
    false,
    false,
    ReportFormat.NONE,
    ruleFiles: [],
    builtinRules: true,
    quiet: true,
    platform: MockPlatformFactory(),
    allowLocalFull: true,
    cacheDirectory: cacheDirectory,
    resumeFile: resumeFile,
  );
  final factory = mutations.platformFactory as MockPlatformFactory;
  final system = factory.system!;
  system.useRealFileSystem = false;
  system.rvDirectories = {'lib', 'test'};
  system.rvDirectoryContents = {
    'lib': [file1Path, file2Path, ...extraLibraryFiles],
    'test': [testFilePath],
  };
  system.rvFileContents[configPath] = config;
  system.rvFileContents[file1Path] = file1;
  system.rvFileContents[file2Path] = file2;
  system.rvFileContents[testFilePath] = 'void main() {}';
  system.rvFileContents['pubspec.yaml'] = 'bla';
  for (final extra in extraLibraryFiles) {
    system.rvFileContents[extra] = 'int helper() => 0;';
  }
  final testRunner = runner ?? MockTestRunner();
  factory.runner = testRunner;
  testRunner.rvReport = TestReport(TestResult.Undetected);
  return mutations;
}

/// A stable description of every recorded verdict, independent of elapsed time.
List<String> snapshotReport(ReportData data) {
  final lines = <String>[];
  data.testedFiles.forEach((file, results) {
    void addAll(String verdict, List<MutatedLine> mutations) {
      for (final mutation in mutations) {
        lines.add(
          '$file:$verdict:${mutation.line}:${mutation.mutation.index}:${mutation.replacementIndex}',
        );
      }
    }

    addAll('undetected', results.undetectedMutations);
    addAll('detected', results.detectedMutations);
    addAll('timeout', results.timeoutMutations);
    addAll('notCovered', results.notCoveredByTests);
  });
  lines.sort();
  return lines;
}

void main() {
  late Directory scratch;
  setUp(
    () => scratch = Directory.systemTemp.createTempSync('zmt-incremental-'),
  );
  tearDown(() => scratch.deleteSync(recursive: true));

  test('an identical second run is a 100% cache hit', () async {
    final cacheDir = Directory.systemTemp.createTempSync('zmt-cache-');
    addTearDown(() => cacheDir.deleteSync(recursive: true));

    final first = createIncrementalTest(cacheDirectory: cacheDir.path);
    final firstRunner = (first.platformFactory as MockPlatformFactory).runner!;
    await first.runMutationTest();
    final total = first.total;
    expect(total, greaterThan(0));
    expect(firstRunner.runCallCount, 1 + total); // baseline check + mutants
    expect(first.reporter.cacheHits, 0);
    expect(first.reporter.cacheMisses, total);

    final second = createIncrementalTest(cacheDirectory: cacheDir.path);
    final secondRunner =
        (second.platformFactory as MockPlatformFactory).runner!;
    await second.runMutationTest();
    expect(secondRunner.runCallCount, 1); // only the baseline check
    expect(second.reporter.cacheHits, total);
    expect(second.reporter.cacheMisses, 0);
    expect(snapshotReport(second.reporter), snapshotReport(first.reporter));
  });

  test('changing a test file invalidates the cache', () async {
    final cacheDir = Directory.systemTemp.createTempSync('zmt-cache-');
    addTearDown(() => cacheDir.deleteSync(recursive: true));

    final first = createIncrementalTest(cacheDirectory: cacheDir.path);
    await first.runMutationTest();
    final total = first.total;

    final second = createIncrementalTest(cacheDirectory: cacheDir.path);
    (second.platformFactory as MockPlatformFactory)
            .system!
            .rvFileContents[testFilePath] =
        'void main() { changed(); }';
    await second.runMutationTest();
    expect(second.reporter.cacheHits, 0);
    expect(second.reporter.cacheMisses, total);
  });

  test('changing an imported dependency invalidates the cache', () async {
    final cacheDir = Directory.systemTemp.createTempSync('zmt-cache-');
    addTearDown(() => cacheDir.deleteSync(recursive: true));
    const dependency = 'lib/helper.dart';

    final first = createIncrementalTest(
      cacheDirectory: cacheDir.path,
      extraLibraryFiles: [dependency],
    );
    await first.runMutationTest();
    final total = first.total;

    final second = createIncrementalTest(
      cacheDirectory: cacheDir.path,
      extraLibraryFiles: [dependency],
    );
    (second.platformFactory as MockPlatformFactory)
            .system!
            .rvFileContents[dependency] =
        'int helper() => 42;';
    await second.runMutationTest();
    expect(second.reporter.cacheHits, 0);
    expect(second.reporter.cacheMisses, total);
  });

  test('a resumed sweep produces a complete report', () async {
    final journalPath = '${scratch.path}/checkpoint.ndjson';

    final control = createIncrementalTest();
    await control.runMutationTest();
    final total = control.total;
    final expected = snapshotReport(control.reporter);

    final aborted = createIncrementalTest(
      resumeFile: journalPath,
      runner: AbortingTestRunner(
        3,
        () => abortedMutationTest!.abortMutationTest(),
      ),
    );
    abortedMutationTest = aborted;
    await aborted.runMutationTest();
    abortedMutationTest = null;
    final checkpointLines = File(journalPath)
        .readAsLinesSync()
        .where((l) => l.isNotEmpty)
        .length;
    expect(checkpointLines, 3);

    final resumed = createIncrementalTest(resumeFile: journalPath);
    final resumedRunner =
        (resumed.platformFactory as MockPlatformFactory).runner!;
    await resumed.runMutationTest();
    expect(resumed.reporter.resumeSkips, 3);
    expect(resumedRunner.runCallCount, 1 + (total - 3));
    expect(resumed.reporter.totalMutations, total);
    expect(snapshotReport(resumed.reporter), expected);
    expect(
      File(journalPath).readAsLinesSync().where((l) => l.isNotEmpty).length,
      total,
    );
  });

  test('the command line summary prints cache hit and miss counts', () {
    final system = MockSystemInteractions();
    final data = ReportData(true, system)
      ..cacheEnabled = true
      ..cacheHits = 712
      ..cacheMisses = 65;
    writeCommandLineReport(data, system);
    expect(system.argLine, contains('Cache: 712 hits, 65 misses'));
  });
}

/// The instance the aborting runner interrupts, set while the run is active.
MutationTest? abortedMutationTest;
