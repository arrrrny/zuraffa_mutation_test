import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

/// GitHub Actions rejects a workflow whose mapping repeats a key (for example
/// two `run:` lines in one step), and a plain YAML reader silently keeps only
/// the last one - so the workflow looks fine locally while CI starts no job at
/// all. Parsing both workflows here is the regression guard for #50: a
/// duplicate key throws, and the content assertions pin what each step must do.
YamlMap _workflow(String name) =>
    loadYaml(File('.github/workflows/$name').readAsStringSync()) as YamlMap;

YamlMap _step(YamlMap workflow, String name) {
  final jobs = workflow['jobs'] as YamlMap;
  final build = jobs['build'] as YamlMap;
  final steps = build['steps'] as YamlList;
  return steps.cast<YamlMap>().singleWhere((step) => step['name'] == name);
}

void main() {
  group('dart.yml', () {
    test('parses without duplicate mapping keys', () {
      expect(_workflow('dart.yml'), isA<YamlMap>());
    });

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
  });

  group('release.yml', () {
    test('parses without duplicate mapping keys', () {
      expect(_workflow('release.yml'), isA<YamlMap>());
    });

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
  });
}
