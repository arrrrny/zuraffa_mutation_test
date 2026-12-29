// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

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
    );
  }

  Future<_Run> runFixture(
    int concurrency, {
    bool sandbox = false,
    String? cacheDirectory,
    String? resumeFile,
    int? maxSurvivors,
    int? abortAfter,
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
}

/// Cache entry file names (keys) in [directory], sorted.
List<String> _cacheKeys(String directory) {
  final root = Directory(directory);
  if (!root.existsSync()) return const [];
  return root
      .listSync()
      .where((entry) => entry is File && entry.path.endsWith('.json'))
      .map((entry) => p.basename(entry.path))
      .toList()
    ..sort();
}

/// The ids recorded in a NDJSON journal, sorted.
List<String> _journalIds(String path) {
  final file = File(path);
  if (!file.existsSync()) return const [];
  final ids = <String>[];
  for (final line in file.readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    ids.add(jsonDecode(line)['id'] as String);
  }
  ids.sort();
  return ids;
}

int _journalLineCount(String path) {
  final file = File(path);
  if (!file.existsSync()) return 0;
  return file.readAsLinesSync().where((line) => line.trim().isNotEmpty).length;
}

/// Total test-runner invocations across a run's workers.
int _runnerCalls(_Run run) => run.factory.runners.fold<int>(
  0,
  (sum, runner) => sum + runner.runCallCount,
);

class _Run {
  _Run(this.mutations, this.system, this.factory, this.elapsed, this.foundAll);

  final MutationTest mutations;
  final RecordingSystemInteractions system;
  final _TimedFactory factory;
  final Duration elapsed;
  final bool foundAll;

  ReportData get reporter => mutations.reporter;

  String verdictKey() {
    final buffer = StringBuffer();
    buffer.writeln(
      'total ${reporter.totalMutations} found '
      '${reporter.foundMutations} undetected ${reporter.undetectedMutations} '
      'timeouts ${reporter.totalTimeouts} not covered '
      '${reporter.totalNotCovered}',
    );
    buffer.writeln('groups ${reporter.groupStatistics}');
    for (final path in reporter.testedFiles.keys) {
      final results = reporter.testedFiles[path]!;
      for (final list in [
        results.detectedMutations,
        results.undetectedMutations,
        results.timeoutMutations,
        results.notCoveredByTests,
      ]) {
        buffer.writeln(
          '$path: ${list.map((m) => '${m.line}:'
              '${m.mutation.index}:${m.replacementIndex}:${m.mutated}').join('|')}',
        );
      }
    }
    return buffer.toString();
  }

  List<String> fileSummaries() {
    return system.argLine
        .where((line) => line.startsWith('\rOK') || line.startsWith('\rFAILED'))
        .toList();
  }

  String xunitReport() {
    final files = system.createdFiles.keys
        .where((path) => path.endsWith('xunit.xml'))
        .toList();
    expect(files, isNotEmpty);
    return _stripTiming(system.createdFiles[files.first]!);
  }

  /// Every generated report, with the timing-dependent values normalized.
  Map<String, String> normalizedReports() {
    return {
      for (final entry in system.createdFiles.entries)
        entry.key: _stripTiming(entry.key, entry.value),
    };
  }

  String _stripTiming(String path, [String? contents]) {
    var text = contents ?? system.createdFiles[path]!;
    if (path.endsWith('.xml')) {
      text = text
          .replaceAll(RegExp('time="[^"]*"'), 'time="T"')
          .replaceAll(RegExp('timestamp="[^"]*"'), 'timestamp="T"')
          .replaceAll(
            RegExp('<elapsed>[^<]*</elapsed>'),
            '<elapsed>T</elapsed>',
          );
    }
    if (path.endsWith('.md')) {
      text = text
          .replaceAll(RegExp(r'\| Elapsed\s+\|[^|]*\|'), '| Elapsed | T |')
          .replaceAll(
            RegExp(
              r'^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d+$',
              multiLine: true,
            ),
            'T',
          );
    }
    if (path.endsWith('.json')) {
      text = text.replaceAll(RegExp(r'"elapsedMs": \d+'), '"elapsedMs": T');
    }
    if (path.endsWith('.html')) {
      text = text.replaceAll(
        RegExp('<td class="ItemText" width="35%">[^<]*</td>'),
        '<td class="ItemText" width="35%">T</td>',
      );
    }
    return text;
  }
}

class RecordingSystemInteractions extends MockSystemInteractions {
  final List<String> progressWrites = [];
  final Map<String, String> writtenFiles = {};
  final Map<String, String> createdFiles = {};
  String? lastWrittenText;

  @override
  void write(String text) {
    progressWrites.add(text);
    super.write(text);
  }

  @override
  void writeFile(String path, String text) {
    lastWrittenText = text;
    writtenFiles[path] = text;
    super.writeFile(path, text);
  }

  @override
  void createPathsAndWriteFile(String path, String text) {
    createdFiles[path] = text;
    super.createPathsAndWriteFile(path, text);
  }
}

class _ConcurrencyProbe {
  int active = 0;
  int maxActive = 0;

  void enter() {
    active += 1;
    if (active > maxActive) {
      maxActive = active;
    }
  }

  void leave() {
    active -= 1;
  }
}

class _TimedFactory extends PlatformFactory {
  _TimedFactory(this.system, this.delay, {this.abortAfter});

  final RecordingSystemInteractions system;
  final Duration delay;
  final int? abortAfter;
  final List<_TimedRunner> runners = [];
  final _ConcurrencyProbe probe = _ConcurrencyProbe();

  @override
  SystemInteractions createSystemInteractions({
    bool verbose = false,
    bool quiet = false,
  }) {
    return system;
  }

  @override
  TestRunner createTestRunner() {
    final runner = _TimedRunner(system, delay, probe, abortAfter: abortAfter);
    runners.add(runner);
    return runner;
  }
}

class _TimedRunner extends TestRunner {
  _TimedRunner(this.system, this.delay, this.probe, {this.abortAfter});

  final RecordingSystemInteractions system;
  final Duration delay;
  final _ConcurrencyProbe probe;
  final int? abortAfter;
  int runCallCount = 0;
  int _mutantRuns = 0;

  @override
  Future<TestReport> run(
    Configuration config,
    SystemInteractions sys, {
    bool outputOnFailure = false,
    Map<String, String>? environment,
    bool Function(Command)? include,
    bool allowEarlyKill = true,
    String? targetFile,
    List<String>? testTargets,
  }) async {
    probe.enter();
    try {
      runCallCount += 1;
      final mutated = system.lastWrittenText ?? '';
      final verdict = mutated.contains('bbb')
          ? TestReport(TestResult.Detected)
          : TestReport(TestResult.Undetected);
      // Finish out of order so the aggregation order is actually tested.
      await Future<void>.delayed(
        delay + Duration(milliseconds: 5 * (mutated.length % 3)),
      );
      final limit = abortAfter;
      if (limit != null &&
          (mutated.contains('bbb') || mutated.contains('ccc'))) {
        _mutantRuns += 1;
        if (_mutantRuns >= limit) {
          parallelAbortingTarget?.abortMutationTest();
        }
      }
      return verdict;
    } finally {
      probe.leave();
    }
  }
}

/// The fixture the aborting runner interrupts; set around a partial run.
MutationTest? parallelAbortingTarget;

class _BlockingFactory extends PlatformFactory {
  _BlockingFactory(this.system);

  final RecordingSystemInteractions system;
  final List<_BlockingRunner> runners = [];
  final Completer<void> workerStarted = Completer<void>();

  @override
  SystemInteractions createSystemInteractions({
    bool verbose = false,
    bool quiet = false,
  }) {
    return system;
  }

  @override
  TestRunner createTestRunner() {
    final runner = _BlockingRunner(system, workerStarted);
    runners.add(runner);
    return runner;
  }
}

class _BlockingRunner extends TestRunner {
  _BlockingRunner(this.system, this.started);

  final RecordingSystemInteractions system;
  final Completer<void> started;
  final Completer<void> release = Completer<void>();
  int killCallCount = 0;
  bool ranAsWorker = false;

  @override
  Future<TestReport> run(
    Configuration config,
    SystemInteractions sys, {
    bool outputOnFailure = false,
    Map<String, String>? environment,
    bool Function(Command)? include,
    bool allowEarlyKill = true,
    String? targetFile,
    List<String>? testTargets,
  }) async {
    if (system.lastWrittenText == null) {
      // The pre-flight check on unmodified sources.
      return TestReport(TestResult.Undetected);
    }
    ranAsWorker = true;
    if (!started.isCompleted) {
      started.complete();
    }
    await release.future;
    return TestReport(TestResult.Undetected);
  }

  @override
  bool kill() {
    killCallCount += 1;
    if (!release.isCompleted) {
      release.complete();
    }
    return true;
  }
}

class _ThrowingFactory extends PlatformFactory {
  _ThrowingFactory(this.system);

  final RecordingSystemInteractions system;

  @override
  SystemInteractions createSystemInteractions({
    bool verbose = false,
    bool quiet = false,
  }) {
    return system;
  }

  @override
  TestRunner createTestRunner() {
    return _ThrowingRunner(system);
  }
}

class _ThrowingRunner extends TestRunner {
  _ThrowingRunner(this.system);

  final RecordingSystemInteractions system;

  @override
  Future<TestReport> run(
    Configuration config,
    SystemInteractions sys, {
    bool outputOnFailure = false,
    Map<String, String>? environment,
    bool Function(Command)? include,
    bool allowEarlyKill = true,
    String? targetFile,
    List<String>? testTargets,
  }) async {
    if (system.lastWrittenText == null) {
      return TestReport(TestResult.Undetected);
    }
    throw StateError('boom');
  }
}
