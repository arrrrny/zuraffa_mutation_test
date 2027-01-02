// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'mock_system_interactions.dart';
part 'parallel_fixtures_part.dart';

const configPath = 'input.xml';
const fileAPath = 'lib/a.dart';
const fileBPath = 'lib/b.dart';
const fileA = 'aaa aaa aaa\n';
const fileB = 'aaa\n';

const astConfigPath = 'ast.xml';
const astFilePath = 'lib/ast.dart';
const astFile = '''
String label() => 'aaa';
int add(int a, int b) => a + b;
''';

const astConfig =
    '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>$astFilePath</file>
  </files>
  <commands>
    <command group="test" expected="0" working-directory=".">dart test</command>
  </commands>
  <rules>
    <literal text="aaa">
      <mutation text="bbb"/>
    </literal>
  </rules>
</mutations>''';

const config =
    '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>$fileAPath</file>
    <file>$fileBPath</file>
  </files>
  <commands>
    <command group="test" expected="0" working-directory=".">dart test</command>
  </commands>
  <rules>
    <literal text="aaa">
      <mutation text="bbb"/>
      <mutation text="ccc"/>
    </literal>
    <literal text="AA">
      <mutation text="BB"/>
    </literal>
  </rules>
</mutations>''';

void main() {
  late Directory project;
  late Directory sandboxBase;

  setUp(() {
    project = Directory.systemTemp.createTempSync('mutation_parallel_project_');
    sandboxBase = Directory.systemTemp.createTempSync(
      'mutation_parallel_sandbox_',
    );
    Directory(p.join(project.path, 'lib')).createSync(recursive: true);
    File(p.join(project.path, fileAPath)).writeAsStringSync(fileA);
    File(p.join(project.path, fileBPath)).writeAsStringSync(fileB);
    File(p.join(project.path, astFilePath)).writeAsStringSync(astFile);
    File(p.join(project.path, 'pubspec.yaml'))
        .writeAsStringSync('name: fixture\n');
    Directory(p.join(project.path, '.dart_tool')).createSync();
    File(p.join(project.path, '.dart_tool', 'package_config.json'))
        .writeAsStringSync(
          '{"configVersion":2,"packages":[{"name":"fixture","rootUri":"../",'
          '"packageUri":"lib/","languageVersion":"3.0"}]}',
        );
  });

  tearDown(() {
    if (project.existsSync()) {
      project.deleteSync(recursive: true);
    }
    if (sandboxBase.existsSync()) {
      sandboxBase.deleteSync(recursive: true);
    }
  });

  RecordingSystemInteractions createSystem() {
    final system = RecordingSystemInteractions();
    system.useRealFileSystem = false;
    system.rvFileContents[configPath] = config;
    system.rvFileContents[fileAPath] = fileA;
    system.rvFileContents[fileBPath] = fileB;
    return system;
  }

  MutationTest createMutationTest(
    PlatformFactory factory,
    RecordingSystemInteractions system, {
    int concurrency = 1,
    bool sandbox = false,
    String? cacheDirectory,
    String? resumeFile,
    int? maxSurvivors,
    Duration stallWindow = const Duration(seconds: 120),
  }) {
    return MutationTest(
      [configPath],
      p.join(project.path, 'out'),
      false,
      false,
      ReportFormat.ALL,
      ruleFiles: [],
      builtinRules: false,
      quiet: true,
      platform: factory,
      allowLocalFull: true,
      concurrency: concurrency,
      sandbox: sandbox,
      projectRoot: project.path,
      sandboxBasePath: sandboxBase.path,
      useCopyOnWrite: false,
      cacheDirectory: cacheDirectory,
      resumeFile: resumeFile,
      maxSurvivors: maxSurvivors,
      stallWindow: stallWindow,
    );
  }

  Future<_Run> runFixture(
    int concurrency, {
    bool sandbox = false,
    String? cacheDirectory,
    String? resumeFile,
    int? maxSurvivors,
    int? abortAfter,
    Duration stallWindow = const Duration(seconds: 120),
  }) async {
    final system = createSystem();
    final factory = _TimedFactory(
      system,
      const Duration(milliseconds: 20),
      abortAfter: abortAfter,
    );
    final mutations = createMutationTest(
      factory,
      system,
      concurrency: concurrency,
      sandbox: sandbox,
      cacheDirectory: cacheDirectory,
      resumeFile: resumeFile,
      maxSurvivors: maxSurvivors,
      stallWindow: stallWindow,
    );
    final stopwatch = Stopwatch()..start();
    final foundAll = await mutations.runMutationTest();
    stopwatch.stop();
    return _Run(mutations, system, factory, stopwatch.elapsed, foundAll);
  }

  /// Creates the fixture without running it, so a test can arm the abort
  /// target before the run starts.
  MutationTest createRunFixture(
    int concurrency, {
    String? cacheDirectory,
    String? resumeFile,
    int? maxSurvivors,
    int? abortAfter,
    Duration stallWindow = const Duration(seconds: 120),
  }) {
    final system = createSystem();
    final factory = _TimedFactory(
      system,
      const Duration(milliseconds: 20),
      abortAfter: abortAfter,
    );
    return createMutationTest(
      factory,
      system,
      concurrency: concurrency,
      cacheDirectory: cacheDirectory,
      resumeFile: resumeFile,
      maxSurvivors: maxSurvivors,
      stallWindow: stallWindow,
    );
  }

  Future<_Run> runAstFixture(int concurrency) async {
    final system = createSystem();
    system.rvFileContents[astConfigPath] = astConfig;
    system.rvFileContents[astFilePath] = astFile;
    final factory = _TimedFactory(system, const Duration(milliseconds: 20));
    final mutations = MutationTest(
      [astConfigPath],
      p.join(project.path, 'out'),
      false,
      false,
      ReportFormat.ALL,
      ruleFiles: [],
      builtinRules: true,
      quiet: true,
      platform: factory,
      allowLocalFull: true,
      concurrency: concurrency,
      projectRoot: project.path,
      sandboxBasePath: sandboxBase.path,
      useCopyOnWrite: false,
      engine: MutationEngine.ast,
    );
    final stopwatch = Stopwatch()..start();
    final foundAll = await mutations.runMutationTest();
    stopwatch.stop();
    return _Run(mutations, system, factory, stopwatch.elapsed, foundAll);
  }

  test('ast engine applies in the parallel path', () async {
    final sequential = await runAstFixture(1);
    final parallel = await runAstFixture(4);
    expect(sequential.reporter.totalMutations, greaterThan(0));
    expect(parallel.verdictKey(), sequential.verdictKey());
    // The text rule matches inside the string literal; the AST engine must
    // never run it, in any path.
    for (final run in [sequential, parallel]) {
      for (final text in run.system.writtenFiles.values) {
        expect(text, isNot(contains('bbb')));
      }
    }
  });

  test('parallel run overlaps in wall clock time', () async {
    final sequential = await runFixture(1);
    final parallel = await runFixture(4);
    expect(
      parallel.reporter.totalMutations,
      sequential.reporter.totalMutations,
    );
    // Counting simultaneously running runners proves actual parallelism
    // without depending on wall clock timing, which flakes on a loaded host.
    expect(sequential.factory.probe.maxActive, 1);
    expect(
      parallel.factory.probe.maxActive,
      greaterThan(1),
      reason:
          'sequential: ${sequential.elapsed}, parallel: ${parallel.elapsed}',
    );
  });

  test('reports have identical verdicts and deterministic ordering', () async {
    final sequential = await runFixture(1);
    final parallel = await runFixture(4);
    expect(parallel.verdictKey(), sequential.verdictKey());
    expect(parallel.fileSummaries(), sequential.fileSummaries());
    final sequentialReports = sequential.normalizedReports();
    expect(sequentialReports, isNotEmpty);
    expect(parallel.normalizedReports(), sequentialReports);
    // Every generated format is compared, not only the xunit report.
    bool has(String suffix) =>
        sequentialReports.keys.any((path) => path.endsWith(suffix));
    expect(has('.xunit.xml'), true);
    expect(has('.junit.xml'), true);
    expect(has('mutation-test-report.xml'), true);
    expect(has('.md'), true);
    expect(has('.html'), true);
  });

  test('parallel run never writes into the primary working tree', () async {
    final run = await runFixture(4);
    expect(run.system.writtenFiles, isNotEmpty);
    for (final path in run.system.writtenFiles.keys) {
      expect(
        p.isWithin(sandboxBase.path, path),
        true,
        reason: '"$path" must live in the sandbox',
      );
    }
    expect(File(p.join(project.path, fileAPath)).readAsStringSync(), fileA);
    expect(File(p.join(project.path, fileBPath)).readAsStringSync(), fileB);
    expect(Directory(sandboxBase.path).listSync(), isEmpty);
  });

  test('sandbox flag isolates a single worker run', () async {
    final run = await runFixture(1, sandbox: true);
    expect(run.system.writtenFiles, isNotEmpty);
    for (final path in run.system.writtenFiles.keys) {
      expect(p.isWithin(sandboxBase.path, path), true);
    }
    expect(File(p.join(project.path, fileAPath)).readAsStringSync(), fileA);
  });

  test('progress bar renders are complete and serialized', () async {
    final run = await runFixture(4);
    expect(run.system.progressWrites, isNotEmpty);
    for (final text in run.system.progressWrites) {
      expect(text.startsWith('\r'), true, reason: '"$text"');
      expect('\r'.allMatches(text).length, 1, reason: '"$text"');
      expect(text.contains('\n'), false, reason: '"$text"');
    }
    expect(run.system.progressWrites.length, run.reporter.totalMutations);
  });

  test('abort kills active workers and removes the sandboxes', () async {
    final system = createSystem();
    final factory = _BlockingFactory(system);
    final mutations = createMutationTest(factory, system, concurrency: 2);
    final running = mutations.runMutationTest();
    await factory.workerStarted.future.timeout(const Duration(seconds: 10));
    mutations.abortMutationTest();
    await running.timeout(const Duration(seconds: 10));
    final workers = factory.runners.where((r) => r.ranAsWorker).toList();
    expect(workers, isNotEmpty);
    expect(
      workers.every((r) => r.killCallCount >= 1),
      true,
      reason: 'every active worker must be killed',
    );
    expect(Directory(sandboxBase.path).listSync(), isEmpty);
  });

  test('unhandled exception removes the sandboxes', () async {
    final system = createSystem();
    final factory = _ThrowingFactory(system);
    final mutations = createMutationTest(factory, system, concurrency: 2);
    await expectLater(mutations.runMutationTest(), throwsA(isA<StateError>()));
    expect(Directory(sandboxBase.path).listSync(), isEmpty);
  });

  test('worker exception flushes already-completed outcomes to cache and resume journal once', () async {
    final cacheDir = Directory.systemTemp.createTempSync('zmt-err-cache-');
    final resumeDir = Directory.systemTemp.createTempSync('zmt-err-resume-');
    addTearDown(() => cacheDir.deleteSync(recursive: true));
    addTearDown(() => resumeDir.deleteSync(recursive: true));
    final journalPath = p.join(resumeDir.path, 'resume.ndjson');

    final system = createSystem();
    final factory = _ThrowingFactory(system, throwAfter: 1);
    final mutations = createMutationTest(
      factory,
      system,
      concurrency: 2,
      cacheDirectory: cacheDir.path,
      resumeFile: journalPath,
    );
    await expectLater(mutations.runMutationTest(), throwsA(isA<StateError>()));
    expect(Directory(sandboxBase.path).listSync(), isEmpty);
    final ids = _journalIds(journalPath);
    expect(ids, isNotEmpty);
    expect(ids.toSet().length, _journalLineCount(journalPath));
    expect(_cacheKeys(cacheDir.path), isNotEmpty);
  });

  test('parallel cache fills on run 1 and hits 100% on run 2, keys match concurrency 1', () async {
    final cacheDir1 = Directory.systemTemp.createTempSync('zmt-pc1-');
    final cacheDir2 = Directory.systemTemp.createTempSync('zmt-pc2-');
    addTearDown(() => cacheDir1.deleteSync(recursive: true));
    addTearDown(() => cacheDir2.deleteSync(recursive: true));

    final sequential = await runFixture(1, cacheDirectory: cacheDir1.path);
    final total = sequential.reporter.totalMutations;
    expect(total, greaterThan(0));
    expect(sequential.reporter.cacheHits, 0);
    expect(sequential.reporter.cacheMisses, total);
    final keys1 = _cacheKeys(cacheDir1.path);

    final cold = await runFixture(2, cacheDirectory: cacheDir2.path);
    expect(cold.reporter.totalMutations, total);
    expect(cold.reporter.cacheHits, 0);
    expect(cold.reporter.cacheMisses, total);
    // Identical cache keys to the concurrency: 1 run.
    expect(_cacheKeys(cacheDir2.path), keys1);

    final warm = await runFixture(2, cacheDirectory: cacheDir2.path);
    expect(warm.reporter.cacheHits, total);
    expect(warm.reporter.cacheMisses, 0);
    // Nothing re-executed: every mutant was served from the cache, so the
    // warm run starts far fewer test runners than the cold one.
    expect(_runnerCalls(warm), lessThan(_runnerCalls(cold)));
  });

  test('parallel resume skips recorded mutants and appends valid entries matching concurrency 1', () async {
    final scratch = Directory.systemTemp.createTempSync('zmt-pres-');
    addTearDown(() => scratch.deleteSync(recursive: true));
    final resumePath = '${scratch.path}/checkpoint.ndjson';
    final cleanPath = '${scratch.path}/clean.ndjson';

    final control = await runFixture(2);
    final total = control.reporter.totalMutations;
    expect(total, greaterThan(2));

    // Partial run: abort a few mutants in, leaving a partial journal.
    final partial = createRunFixture(2, resumeFile: resumePath, abortAfter: 3);
    parallelAbortingTarget = partial;
    await partial.runMutationTest();
    parallelAbortingTarget = null;
    final partialLines = _journalLineCount(resumePath);
    expect(partialLines, greaterThan(0));
    expect(partialLines, lessThan(total));

    // Resume from the partial journal: the recorded mutants are skipped, the
    // rest are evaluated and appended, and the report completes.
    final resumed = await runFixture(2, resumeFile: resumePath);
    expect(resumed.reporter.resumeSkips, greaterThan(0));
    expect(_runnerCalls(resumed), lessThan(_runnerCalls(control)));
    expect(resumed.verdictKey(), control.verdictKey());
    expect(_journalLineCount(resumePath), total);

    // Clean concurrency: 1 run for id comparison.
    await runFixture(1, resumeFile: cleanPath);
    expect(_journalIds(resumePath), _journalIds(cleanPath));
    // Every journal line is a valid entry with a non-empty id/file/hash.
    for (final line in File(resumePath).readAsLinesSync()) {
      if (line.trim().isEmpty) continue;
      final decoded = jsonDecode(line);
      expect(decoded['id'], isNotEmpty);
      expect(decoded['file'], isNotEmpty);
      expect(decoded['fileHash'], isNotEmpty);
      expect(decoded['verdict'], isMap);
    }
  });

  test(
    'parallel maxSurvivors 1 bails early with exactly one undetected mutation',
    () async {
      final control = await runFixture(2); // full sweep, no bail
      final bailed = await runFixture(2, maxSurvivors: 1);
      expect(bailed.reporter.bailTriggered, true);
      expect(bailed.reporter.undetectedMutations, 1);
      // Stopped early: far fewer mutant executions than the full sweep.
      expect(_runnerCalls(bailed), lessThan(_runnerCalls(control)));
    },
  );

  test('parallel negative control: no cache/resume/bail keeps verdicts and overlaps', () async {
    final sequential = await runFixture(1);
    final parallel = await runFixture(2);
    expect(parallel.verdictKey(), sequential.verdictKey());
    expect(parallel.factory.probe.maxActive, greaterThan(1));
    // No session configured: nothing is cached or journaled, and the
    // pre-pass must not fabricate hits/misses/skips.
    expect(parallel.reporter.cacheHits, 0);
    expect(parallel.reporter.cacheMisses, 0);
    expect(parallel.reporter.resumeSkips, 0);
  });

  test('stall detector aborts a no-child idle parallel run and reports the last mutant', () async {
    final system = createSystem();
    final factory = _BlockingFactory(system);
    final mutations = createMutationTest(
      factory,
      system,
      concurrency: 2,
      stallWindow: const Duration(milliseconds: 600),
    );
    await expectLater(
      mutations.runMutationTest(),
      throwsA(isA<MutationStallError>()),
    );
    final workers = factory.runners.where((r) => r.ranAsWorker).toList();
    expect(
      workers,
      isNotEmpty,
      reason: 'workers must be running before the stall',
    );
    expect(
      workers.every((r) => r.killCallCount >= 1),
      true,
      reason: 'every active worker must be killed when the run stalls',
    );
    expect(
      Directory(sandboxBase.path).listSync(),
      isEmpty,
      reason: 'the pool must clean up its sandboxes on abort',
    );
  });

  test(
    'stall abort stops worker loops: runners do not re-loop after the stall',
    () async {
      final system = createSystem();
      // Non-blocking runners: each returns after a delay, so workers return
      // between mutants. The delay exceeds the stall window, so the run goes
      // silent and the stall fires while workers are parked in-flight; they
      // return afterwards and — without the fix — re-loop and dispatch new
      // mutants, which shows up as a growing runner-call count.
      final factory = _TimedFactory(system, const Duration(milliseconds: 900));
      final mutations = createMutationTest(
        factory,
        system,
        concurrency: 2,
        stallWindow: const Duration(milliseconds: 300),
      );
      final run = mutations.runMutationTest();
      await expectLater(run, throwsA(isA<MutationStallError>()));
      int calls() =>
          factory.runners.fold<int>(0, (sum, r) => sum + r.runCallCount);
      final atStall = calls();
      // Settle past the in-flight evaluations so re-looping workers would
      // dispatch more mutants; with the fix the loops are stopped and the
      // count must stay frozen.
      await Future<void>.delayed(const Duration(milliseconds: 2500));
      final afterSettle = calls();
      expect(
        afterSettle,
        atStall,
        reason:
            'workers re-loop and dispatch new mutants after the stall abort '
            '(runner calls $atStall -> $afterSettle); the stall path must set '
            'stop/_continue so the loops exit',
      );
    },
  );

  test('healthy parallel run with a short window does not stall (no false positive)', () async {
    // The mock runners have no live child, but the loop signals activity on
    // every dispatch/result/bar-render, so a fast healthy run must complete
    // well inside even a 1s window without being reported stalled.
    final run = await runFixture(4, stallWindow: const Duration(seconds: 1));
    expect(run.reporter.totalMutations, greaterThan(0));
    expect(
      run.system.argverboseLine.where((l) => l.contains('stalled')),
      isEmpty,
      reason: 'a healthy run must not be reported stalled',
    );
  });
}
