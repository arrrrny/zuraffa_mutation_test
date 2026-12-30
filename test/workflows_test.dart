import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// GitHub Actions rejects a workflow whose mapping repeats a key (for example
/// two `run:` lines in one step), and a plain YAML reader silently keeps only
/// the last one - so the workflow looks fine locally while CI starts no job at
/// all. Parsing every workflow here is the regression guard for #50: a
/// duplicate key throws, and the content assertions pin what each step must do.
Iterable<YamlMap> _workflows() =>
    Directory('.github/workflows')
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.yml') || f.path.endsWith('.yaml'))
        .map((f) => loadYaml(f.readAsStringSync()) as YamlMap);

YamlMap _workflow(String name) =>
    loadYaml(File('.github/workflows/$name').readAsStringSync()) as YamlMap;

YamlMap _step(YamlMap workflow, String name) {
  final jobs = workflow['jobs'] as YamlMap;
  final build = jobs['build'];
  if (build is! YamlMap) throw StateError('workflow has no `build` job');
  final steps = build['steps'] as YamlList;
  return steps.cast<YamlMap>().singleWhere((step) => step['name'] == name);
}

void main() {
  test('every workflow parses without duplicate mapping keys', () {
    final workflows = _workflows().toList();
    expect(workflows, isNotEmpty);
    for (final workflow in workflows) {
      expect(workflow, isA<YamlMap>());
    }
  });

  group('dart.yml', () {
    test('compiles both executables', () {
      final run =
          _step(_workflow('dart.yml'), 'Compile binary')['run'] as String;
      expect(run, contains('dart compile exe bin/mutation_test.dart'));
      expect(run, contains('dart compile exe bin/zuraffa_mutation_test.dart'));
    });

    test('gates info-level analyzer diagnostics', () {
      final run =
          _step(_workflow('dart.yml'), 'Analyze project source')['run']
              as String;
      expect(run.trim(), 'dart analyze --fatal-infos');
    });

    test('runs the release.sh skip regression test on ubuntu-latest', () {
      final step = _step(
        _workflow('dart.yml'),
        'Run release.sh skip regression test',
      );
      expect(step['if'], contains('matrix.os'));
      expect(step['if'], contains('ubuntu-latest'));
      expect(step['run'], 'bash test/shell/release_skip_test.sh');
    });

    test('verifies the runnable example on ubuntu-latest', () {
      final step = _step(_workflow('dart.yml'), 'Verify runnable example');
      expect(step['if'], contains('matrix.os'));
      expect(step['if'], contains('ubuntu-latest'));
      expect(step['working-directory'], 'example');
      final run = step['run'] as String;
      expect(run, contains('dart pub get'));
      expect(
        run,
        contains('dart format --output=none --set-exit-if-changed .'),
      );
      expect(run, contains('dart analyze --fatal-infos'));
      expect(run, contains('dart run bin/zuraffa_mutation_test_example.dart'));
    });

    test(
      'gates plain Run tests to non-ubuntu so ubuntu does not run it twice',
      () {
        final runTests = _step(_workflow('dart.yml'), 'Run tests');
        expect(runTests['if'], isNotNull, reason: 'Run tests must be gated');
        expect(runTests['if'], contains('matrix.os'));
        expect(runTests['if'], contains("!= 'ubuntu-latest'"));
        expect((runTests['run'] as String).trim(), 'dart test');
      },
    );

    test(
      'runs the coverage suite on ubuntu-latest instead of a second plain run',
      () {
        final coverage = _step(_workflow('dart.yml'), 'Coverage information');
        expect(coverage['if'], contains('matrix.os'));
        expect(coverage['if'], contains('ubuntu-latest'));
        final run = coverage['run'] as String;
        expect(run, contains('dart pub global activate coverage'));
        expect(
          run,
          contains('dart pub global run coverage:test_with_coverage'),
        );
      },
    );
  });

  group('release.yml', () {
    test('compiles both executables', () {
      final run =
          _step(_workflow('release.yml'), 'Compile binary')['run'] as String;
      expect(run, contains('dart compile exe bin/mutation_test.dart'));
      expect(run, contains('dart compile exe bin/zuraffa_mutation_test.dart'));
    });

    test('ships both executables in the Unix package', () {
      final run =
          _step(_workflow('release.yml'), 'Create Package')['run'] as String;
      expect(
        run,
        contains('mv bin/mutation_test.exe bundle/bin/mutation_test'),
      );
      expect(
        run,
        contains(
          'mv bin/zuraffa_mutation_test.exe bundle/bin/zuraffa_mutation_test',
        ),
      );
      expect(run, contains('chmod a+x bundle/bin/mutation_test'));
      expect(run, contains('chmod a+x bundle/bin/zuraffa_mutation_test'));
    });

    test('ships both executables in the Windows package', () {
      final run =
          _step(_workflow('release.yml'), 'Package windows')['run'] as String;
      expect(run, contains('Copy-Item "bin/mutation_test.exe"'));
      expect(run, contains('Copy-Item "bin/zuraffa_mutation_test.exe"'));
    });

    test('resolves RELEASE_VERSION from the tag on every OS and checks it against pubspec', () {
      final step = _step(_workflow('release.yml'), 'Get Tag');
      expect(
        step['if'],
        isNull,
        reason: 'Get Tag must run on every OS (no windows-only skip)',
      );
      final run = step['run'] as String;
      expect(run, contains(r'RELEASE_VERSION=${GITHUB_REF_NAME}'));
      expect(run, contains(r"grep -m1 '^version:' pubspec.yaml"));
      expect(run, contains('exit 1'));
      expect(
        run,
        isNot(contains(r'git describe')),
        reason: 'no deprecated backtick/ describe resolution',
      );
    });

    test('names the Windows archive with the release version', () {
      final run =
          _step(_workflow('release.yml'), 'Package windows')['run'] as String;
      expect(
        run,
        contains(
          r'mutation-test-${{ matrix.package_arch }}-${{ env.RELEASE_VERSION }}.zip',
        ),
      );
    });
  });

  group('cancel-on-close behavior', () {
    test('pull_request includes closed and the job skips it', () {
      for (final f in ['ci.yml', 'dart.yml']) {
        final wf = _workflow(f);
        final types =
            ((wf['on'] as YamlMap)['pull_request'] as YamlMap)['types'];
        expect(types, contains('closed'), reason: '$f must fire on closed');
        final job = (wf['jobs'] as YamlMap).values.first as YamlMap;
        expect(
          job['if'],
          contains("!= 'closed'"),
          reason: '$f must skip the job on closed',
        );
      }
    });

    test('concurrency group keys by PR number, falling back to ref', () {
      for (final f in ['ci.yml', 'dart.yml']) {
        final group =
            (_workflow(f)['concurrency'] as YamlMap)['group'] as String;
        expect(group, contains('github.event.pull_request.number'));
        expect(group, contains('github.ref'));
      }
    });
  });
}
