// Regression for the review finding on PR #177 (issue #114): the parallel
// and schemata verdict-construction sites omitted killingTestFile and
// killingTestDurationMs, so a warm-cache replay in those modes dropped the
// kill. The test writes verdicts from a parallel pass into the cache, then
// replays them warm and asserts the kills land in the written per-test
// coverage. It fails without the fix and passes with it.

import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/per_test_coverage.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

const _configPath = 'input.xml';
const _configXml = '''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files><file>lib/a.dart</file></files>
  <commands>
    <command group="test" expected="0" working-directory=".">dart test</command>
  </commands>
  <rules>
    <literal text="aaa">
      <mutation text="bbb"/>
    </literal>
  </rules>
</mutations>''';

const _fileAPath = 'lib/a.dart';
const _fileA = 'aaa aaa aaa\n';

class _RecordingSystem extends MockSystemInteractions {
  String? lastWrittenText;

  @override
  void writeFile(String path, String text) {
    lastWrittenText = text;
    super.writeFile(path, text);
  }
}

/// Returns a kill report (with file + duration) when a mutant is applied, and
/// an undetected verdict otherwise — the shape the real runner produces.
class _KillRunner extends TestRunner {
  _KillRunner(this.system);

  final _RecordingSystem system;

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
    final mutated = system.lastWrittenText ?? '';
    if (mutated.contains('bbb')) {
      return TestReport(
        TestResult.Detected,
        killingTest: 'kills the mutant',
        killingTestFile: 'test/a_test.dart',
        killingTestDurationMs: 42,
      );
    }
    return TestReport(TestResult.Undetected);
  }
}

class _Factory extends PlatformFactory {
  _Factory(this.system);

  final _RecordingSystem system;

  @override
  SystemInteractions createSystemInteractions({
    bool verbose = false,
    bool quiet = false,
  }) => system;

  @override
  TestRunner createTestRunner() => _KillRunner(system);
}

void main() {
  late Directory project;
  late Directory sandboxBase;

  setUp(() {
    project = Directory.systemTemp.createTempSync(
      'zmt_parallel_replay_project_',
    );
    sandboxBase = Directory.systemTemp.createTempSync(
      'zmt_parallel_replay_sandbox_',
    );
    Directory(p.join(project.path, 'lib')).createSync(recursive: true);
    File(p.join(project.path, _fileAPath)).writeAsStringSync(_fileA);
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

  (MutationTest, _RecordingSystem) build(
    String cacheDir, {
    String? perTestIn,
    String? writeTo,
    int concurrency = 2,
    bool schemata = false,
  }) {
    final system = _RecordingSystem()..useRealFileSystem = false;
    system.rvFileContents[_configPath] = _configXml;
    system.rvFileContents[_fileAPath] = _fileA;
    if (perTestIn != null) {
      system.rvFileContents[perTestIn] = jsonEncode(
        PerTestCoverageIndex().toJson(),
      );
    }
    final run = MutationTest(
      [_configPath],
      p.join(project.path, 'out'),
      false,
      false,
      ReportFormat.NONE,
      ruleFiles: [],
      builtinRules: false,
      quiet: true,
      platform: _Factory(system),
      allowLocalFull: true,
      concurrency: concurrency,
      schemata: schemata,
      projectRoot: project.path,
      sandboxBasePath: sandboxBase.path,
      useCopyOnWrite: false,
      cacheDirectory: cacheDir,
      perTestCoverage: perTestIn,
      writePerTestCoverage: writeTo,
    );
    return (run, system);
  }

  test(
    'a cached parallel run replays its kills into per-test coverage',
    () async {
      final scratch = Directory.systemTemp.createTempSync(
        'zmt_parallel_cache_',
      );
      addTearDown(() => scratch.deleteSync(recursive: true));
      final cache = '${scratch.path}/cache';

      // Pass 1: parallel execution writes every verdict (with the kill fields
      // once the fix lands) into the cache.
      final (first, _) = build(cache);
      await first.runMutationTest();

      // Pass 2: warm cache — every mutant replays — while writing the per-test
      // coverage. The replayed kills must land in the output.
      final (second, system2) = build(
        cache,
        perTestIn: '${scratch.path}/per-test-in.json',
        writeTo: '${scratch.path}/per-test-out.json',
      );
      await second.runMutationTest();
      expect(
        second.reporter.cacheHits,
        second.total,
        reason: 'the second pass must replay every mutant from the warm cache',
      );

      final outIdx = system2.filePaths.indexOf(
        '${scratch.path}/per-test-out.json',
      );
      expect(
        outIdx,
        greaterThanOrEqualTo(0),
        reason: 'the per-test coverage was written',
      );
      final written = system2.fileTexts[outIdx];
      final restored = PerTestCoverageIndex.fromJson(
        jsonDecode(written) as Map<String, dynamic>,
      );
      final targets = restored.targetsFor(_fileAPath, 1).toList();
      expect(
        targets.any((t) => t.path == 'test/a_test.dart' && t.kills > 0),
        isTrue,
        reason: 'the replayed kill must be recorded into per-test coverage',
      );
      expect(targets.any((t) => t.durationMs == 42.0), isTrue);
    },
  );
}
