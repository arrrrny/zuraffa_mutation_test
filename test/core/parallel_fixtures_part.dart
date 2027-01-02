part of 'parallel_test.dart';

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
  _ThrowingFactory(this.system, {this.throwAfter = 0});

  final RecordingSystemInteractions system;
  final int throwAfter;
  int completedMutants = 0;

  @override
  SystemInteractions createSystemInteractions({
    bool verbose = false,
    bool quiet = false,
  }) {
    return system;
  }

  @override
  TestRunner createTestRunner() {
    return _ThrowingRunner(system, this);
  }
}

class _ThrowingRunner extends TestRunner {
  _ThrowingRunner(this.system, this.factory);

  final RecordingSystemInteractions system;
  final _ThrowingFactory factory;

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
    if (factory.completedMutants < factory.throwAfter) {
      factory.completedMutants += 1;
      return TestReport(TestResult.Detected);
    }
    throw StateError('boom');
  }
}
