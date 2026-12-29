// Copyright 2026, domohuhn.
// License: BSD-3-Clause.
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

import 'mock_system_interactions.dart';

/// The review's evidence fixture: the dash literal must not be mutated while
/// the real arithmetic still is. The default text engine (regex) must skip
/// the literal exactly like the AST engine already did.
const leakFixture = '''
int add(int a, int b) => a + b;
const dash = '-';
''';

/// Runs the whole mutation test on [leakFixture] with the given concurrency
/// (1 = filtered plan, > 1 = worker pool) and records every mutant the test
/// runner actually evaluated.
Future<Set<String>> _run(int concurrency) async {
  final project = Directory.systemTemp.createTempSync('pool_literal_leak_');
  final sandboxBase = Directory.systemTemp.createTempSync(
    'pool_literal_leak_sandbox_',
  );
  addTearDown(() {
    if (project.existsSync()) {
      project.deleteSync(recursive: true);
    }
    if (sandboxBase.existsSync()) {
      sandboxBase.deleteSync(recursive: true);
    }
  });
  final leakPath = '${project.path}/lib/leak.dart';
  Directory('${project.path}/lib').createSync(recursive: true);
  File(leakPath).writeAsStringSync(leakFixture);
  final configPath = '${project.path}/config.xml';
  File(configPath).writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>$leakPath</file>
  </files>
  <commands>
    <command group="test" expected="0" working-directory=".">true</command>
  </commands>
</mutations>''');
  File('${project.path}/pubspec.yaml').writeAsStringSync('name: fixture\n');
  Directory('${project.path}/.dart_tool').createSync();
  File('${project.path}/.dart_tool/package_config.json').writeAsStringSync(
    '{"configVersion":2,"packages":[{"name":"fixture","rootUri":"../",'
    '"packageUri":"lib/","languageVersion":"3.0"}]}',
  );

  final system = _RecordingSystemInteractions();
  final factory = _RecordingFactory(system);
  final mutations = MutationTest(
    [configPath],
    '${project.path}/out',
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
  );
  await mutations.runMutationTest();
  return system.executed;
}

class _RecordingSystemInteractions extends MockSystemInteractions {
  final Set<String> executed = {};

  @override
  void writeFile(String path, String text) {
    super.writeFile(path, text);
    // The pre-flight runs the unmodified source; every mutant differs from it.
    if (text != leakFixture) {
      executed.add(text);
    }
  }
}

class _RecordingFactory extends PlatformFactory {
  _RecordingFactory(this.system);

  final _RecordingSystemInteractions system;

  @override
  SystemInteractions createSystemInteractions({
    bool verbose = false,
    bool quiet = false,
  }) {
    return system;
  }

  @override
  TestRunner createTestRunner() {
    return _RecordingRunner(system);
  }
}

class _RecordingRunner extends TestRunner {
  _RecordingRunner(this.system);

  final _RecordingSystemInteractions system;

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
    return TestReport(TestResult.Undetected);
  }
}

void main() {
  test(
    'pool path executes exactly the planned mutants (no literal leak)',
    () async {
      final sequential = await _run(1);
      final parallel = await _run(2);

      // The sequential path executes the filtered plan; the pool path must
      // execute the same set. Pre-fix _runParallel re-materialized the
      // mutants with the raw exclusions and queued an extra one inside the
      // `'-'` literal (the #2635 false-undetected shape at concurrency > 1).
      expect(
        parallel,
        sequential,
        reason:
            'pool path executed a different mutant set — '
            'parallel-only: '
            '${parallel.difference(sequential).join(' | ')} '
            'sequential-only: '
            '${sequential.difference(parallel).join(' | ')}',
      );

      // Non-vacuous: the real arithmetic is still mutated...
      expect(
        sequential,
        contains(allOf(contains('a - b'), contains('int add'))),
        reason: 'the real `a + b` must still be mutated',
      );
      // ...and no executed mutant touches the literal.
      for (final text in sequential) {
        expect(text, contains("const dash = '-';"));
      }
      for (final text in parallel) {
        expect(text, contains("const dash = '-';"));
      }
    },
  );
}
