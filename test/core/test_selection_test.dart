// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/core/test_selection.dart';
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

MockSystemInteractions _mock() {
  final mock = MockSystemInteractions()..useRealFileSystem = false;
  mock.rvFileContents.addAll({
    'pubspec.yaml': 'name: pkg\n',
    'lib/x.dart': 'int x = 0;',
    'lib/y.dart': 'int y = 0;',
    'test/domain/x_test.dart': "import 'package:pkg/x.dart';",
    'test/data/y_test.dart': "import 'package:pkg/y.dart';",
    'test/integration/e2e_test.dart': 'void main() {}',
  });
  mock.rvDirectories.addAll({
    'lib',
    'test',
    'test/domain',
    'test/data',
    'test/integration',
    'sub/test',
  });
  mock.rvDirectoryContents.addAll({
    'lib': ['lib/x.dart', 'lib/y.dart'],
    'test': [
      'test/domain/x_test.dart',
      'test/data/y_test.dart',
      'test/integration/e2e_test.dart',
    ],
    'test/domain': ['test/domain/x_test.dart'],
    'test/data': ['test/data/y_test.dart'],
    'test/integration': ['test/integration/e2e_test.dart'],
    'sub/test': ['sub/test/x_test.dart'],
  });
  return mock;
}

Configuration _config(MockSystemInteractions mock) {
  final config = Configuration(mock, false);
  config.selectTests = TestSelection.imports;
  return config;
}

void main() {
  test('selects only impacted tests and preserves runner flags', () {
    final mock = _mock();
    final config = _config(mock);
    final cmd = Command(
      'dart test --concurrency=2 test/domain test/data',
      'dart',
      ['test', '--concurrency=2', 'test/domain', 'test/data'],
    );
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    final result = engine.commandFor(cmd, 'lib/x.dart')!;
    expect(result.arguments, [
      'test',
      '--concurrency=2',
      'test/domain/x_test.dart',
    ]);
  });

  test('expands the {tests} placeholder', () {
    final mock = _mock();
    final config = _config(mock);
    final cmd = Command('dart test --concurrency=2 {tests}', 'dart', [
      'test',
      '--concurrency=2',
      '{tests}',
    ]);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    final result = engine.commandFor(cmd, 'lib/x.dart')!;
    expect(result.arguments, [
      'test',
      '--concurrency=2',
      'test/domain/x_test.dart',
    ]);
  });

  test('appends the selection when the command has no test roots', () {
    final mock = _mock();
    final config = _config(mock);
    final cmd = Command('dart test', 'dart', ['test']);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    final result = engine.commandFor(cmd, 'lib/x.dart')!;
    expect(result.arguments, ['test', 'test/domain/x_test.dart']);
  });

  test('untested policy full-suite keeps the original command', () {
    final mock = _mock();
    final config = _config(mock);
    config.untestedPolicy = UntestedPolicy.fullSuite;
    final cmd = Command('dart test test/domain', 'dart', [
      'test',
      'test/domain',
    ]);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    final result = engine.commandFor(cmd, 'lib/unrelated.dart')!;
    expect(result.arguments, ['test', 'test/domain']);
  });

  test('untested policy skip reports the mutation as uncovered', () {
    final mock = _mock();
    final config = _config(mock);
    config.untestedPolicy = UntestedPolicy.skip;
    final cmd = Command('dart test test/domain', 'dart', [
      'test',
      'test/domain',
    ]);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    expect(engine.commandFor(cmd, 'lib/unrelated.dart'), isNull);
  });

  test('selection disabled by default', () {
    final mock = _mock();
    final config = Configuration(mock, false);
    final cmd = Command('dart test test/domain', 'dart', [
      'test',
      'test/domain',
    ]);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    expect(engine.commandFor(cmd, 'lib/x.dart')!.arguments, [
      'test',
      'test/domain',
    ]);
  });

  test('command attribute overrides the global setting', () {
    final mock = _mock();
    final config = Configuration(mock, false);
    config.selectTests = TestSelection.none;
    final cmd = Command('dart test test/domain', 'dart', [
      'test',
      'test/domain',
    ]);
    cmd.selectTests = TestSelection.imports;
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    expect(engine.commandFor(cmd, 'lib/x.dart')!.arguments, [
      'test',
      'test/domain/x_test.dart',
    ]);
  });

  test('always run tests are unioned into the selection', () {
    final mock = _mock();
    final config = _config(mock);
    config.alwaysRunTests = [PathMatcher('test/integration/**', false)];
    final cmd = Command('dart test test/domain test/integration', 'dart', [
      'test',
      'test/domain',
      'test/integration',
    ]);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    final result = engine.commandFor(cmd, 'lib/x.dart')!;
    expect(result.arguments, [
      'test',
      'test/domain/x_test.dart',
      'test/integration/e2e_test.dart',
    ]);
  });

  test('selected paths are relative to the working directory', () {
    final mock = _mock();
    mock.rvFileContents['sub/test/x_test.dart'] =
        "import 'package:pkg/x.dart';";
    final config = _config(mock);
    final cmd = Command('dart test test', 'dart', ['test', 'test'])
      ..directory = 'sub';
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    final result = engine.commandFor(cmd, 'lib/x.dart')!;
    expect(result.arguments, ['test', 'test/x_test.dart']);
  });

  test('untested policy full-suite expands the {tests} placeholder', () {
    final mock = _mock();
    final config = _config(mock);
    config.untestedPolicy = UntestedPolicy.fullSuite;
    final cmd = Command('dart test {tests}', 'dart', ['test', '{tests}']);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    final result = engine.commandFor(cmd, 'lib/unrelated.dart')!;
    expect(result.arguments, ['test', 'test']);
  });

  test('compile and build commands are not rewritten', () {
    final mock = _mock();
    final config = _config(mock);
    final cmd = Command('make -j8', 'make', ['-j8']);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    expect(engine.commandFor(cmd, 'lib/x.dart')!.arguments, ['-j8']);
  });

  test('always run tests outside the command roots are discovered', () {
    final mock = _mock();
    final config = _config(mock);
    config.alwaysRunTests = [PathMatcher('test/integration/**', false)];
    final cmd = Command('dart test test/domain', 'dart', [
      'test',
      'test/domain',
    ]);
    config.commands.add(cmd);
    final engine = TestSelectionEngine(mock, config);
    final result = engine.commandFor(cmd, 'lib/x.dart')!;
    expect(result.arguments, [
      'test',
      'test/domain/x_test.dart',
      'test/integration/e2e_test.dart',
    ]);
  });

  test('each command runs only the tests under its own roots', () {
    final mock = _mock();
    mock.rvFileContents['test/data/y_test.dart'] =
        "import 'package:pkg/x.dart';";
    final config = _config(mock);
    final dartCmd = Command('dart test test/domain', 'dart', [
      'test',
      'test/domain',
    ]);
    final flutterCmd = Command('flutter test test/data', 'flutter', [
      'test',
      'test/data',
    ]);
    config.commands.addAll([dartCmd, flutterCmd]);
    final engine = TestSelectionEngine(mock, config);
    expect(engine.commandFor(dartCmd, 'lib/x.dart')!.arguments, [
      'test',
      'test/domain/x_test.dart',
    ]);
    expect(engine.commandFor(flutterCmd, 'lib/x.dart')!.arguments, [
      'test',
      'test/data/y_test.dart',
    ]);
  });

  group('cache scope', () {
    MockSystemInteractions scopeMock() {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      mock.rvFileContents.addAll({
        'pubspec.yaml': 'name: pkg\n',
        'lib/a.dart': "import 'b.dart';\nint a() => 1;",
        'lib/b.dart': "import 'c.dart';",
        'lib/c.dart': 'int c = 0;',
        'lib/unrelated.dart': 'int u = 0;',
        'test/a_test.dart':
            "import 'package:pkg/a.dart';\nimport 'helpers/fixtures.dart';",
        'test/helpers/fixtures.dart': "import 'package:pkg/c.dart';",
      });
      mock.rvDirectories.addAll(['lib', 'test', 'test/helpers']);
      mock.rvDirectoryContents.addAll({
        'lib': ['lib/a.dart', 'lib/b.dart', 'lib/c.dart', 'lib/unrelated.dart'],
        'test': ['test/a_test.dart', 'test/helpers/fixtures.dart'],
        'test/helpers': ['test/helpers/fixtures.dart'],
      });
      return mock;
    }

    test(
      'returns the dependency closure and the impacted tests with helpers',
      () {
        final mock = scopeMock();
        final config = _config(mock);
        final cmd = Command('dart test', 'dart', ['test']);
        config.commands.add(cmd);
        final engine = TestSelectionEngine(mock, config);
        final scope = engine.cacheScopeFor(cmd, 'lib/a.dart')!;
        expect(scope.dependencies, ['lib/b.dart', 'lib/c.dart']);
        // the tests' own closure includes what they import (lib and helpers)
        expect(
          scope.tests,
          unorderedEquals([
            'lib/a.dart',
            'lib/b.dart',
            'lib/c.dart',
            'test/a_test.dart',
            'test/helpers/fixtures.dart',
          ]),
        );
        expect(
          engine.cacheScopeFor(cmd, 'lib/unrelated.dart'),
          isNull,
          reason: 'no test imports it: nothing can be proven',
        );
      },
    );

    test(
      'falls back when the selection is off or the command is not a test',
      () {
        final mock = scopeMock();
        final config = _config(mock);
        final cmd = Command('dart test', 'dart', ['test']);
        final analyze = Command('dart analyze', 'dart', ['analyze']);
        config.commands.addAll([cmd, analyze]);
        final engine = TestSelectionEngine(mock, config);
        expect(engine.cacheScopeFor(analyze, 'lib/a.dart'), isNull);
        config.selectTests = TestSelection.none;
        expect(engine.cacheScopeFor(cmd, 'lib/a.dart'), isNull);
      },
    );

    test('falls back on an unresolved dependency', () {
      final mock = scopeMock();
      mock.rvFileContents['lib/b.dart'] = "import 'generated.dart';";
      final config = _config(mock);
      final cmd = Command('dart test', 'dart', ['test']);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      expect(engine.cacheScopeFor(cmd, 'lib/a.dart'), isNull);
    });

    test('falls back when an always-run pattern matches no known test', () {
      final mock = scopeMock();
      final config = _config(mock);
      config.alwaysRunTests = [PathMatcher('test/integration/**', false)];
      final cmd = Command('dart test', 'dart', ['test']);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      expect(engine.cacheScopeFor(cmd, 'lib/a.dart'), isNull);
      config.alwaysRunTests = [PathMatcher('test/**', false)];
      expect(engine.cacheScopeFor(cmd, 'lib/a.dart'), isNotNull);
    });

    test(
      'canScopeCache requires every command to be an import-selected test',
      () {
        final mock = scopeMock();
        final config = _config(mock);
        final cmd = Command('dart test', 'dart', ['test']);
        config.commands.add(cmd);
        expect(canScopeCache(config), isTrue);
        config.commands.add(Command('dart analyze', 'dart', ['analyze']));
        expect(canScopeCache(config), isFalse);
        config.commands.removeLast();
        config.selectTests = TestSelection.none;
        expect(canScopeCache(config), isFalse);
      },
    );
  });

  group('commandForPrioritizedTests', () {
    MockSystemInteractions coverageMock() {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      mock.rvFileContents.addAll({
        'pubspec.yaml': 'name: pkg\n',
        'lib/a.dart': 'int a = 0;',
        'test/a_test.dart': "import 'package:pkg/a.dart';",
        'test/b_test.dart': "import 'package:pkg/a.dart';",
        'test/c_test.dart': 'void main() {}',
      });
      mock.rvDirectories.addAll(['lib', 'test']);
      mock.rvDirectoryContents.addAll({
        'lib': ['lib/a.dart'],
        'test': ['test/a_test.dart', 'test/b_test.dart', 'test/c_test.dart'],
      });
      return mock;
    }

    Configuration importsConfig(MockSystemInteractions mock) {
      final config = Configuration(mock, false);
      config.selectTests = TestSelection.imports;
      return config;
    }

    test('keeps the recorded killer first and the sibling in the suite', () {
      final mock = coverageMock();
      final config = importsConfig(mock);
      final cmd = Command('dart test {tests}', 'dart', ['test', '{tests}']);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final result = engine.commandForPrioritizedTests(cmd, [
        'test/a_test.dart',
      ], 'lib/a.dart')!;
      expect(result.arguments, [
        'test',
        'test/a_test.dart',
        'test/b_test.dart',
      ]);
    });

    test('skips a deleted preferred test path instead of crashing', () {
      final mock = coverageMock();
      final config = importsConfig(mock);
      final cmd = Command('dart test {tests}', 'dart', ['test', '{tests}']);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final result = engine.commandForPrioritizedTests(cmd, [
        'test/gone_test.dart',
        'test/a_test.dart',
      ], 'lib/a.dart')!;
      expect(result.arguments, [
        'test',
        'test/a_test.dart',
        'test/b_test.dart',
      ]);
    });

    test('returns null under the skip policy when nothing is impacted', () {
      final mock = coverageMock();
      final config = importsConfig(mock);
      config.untestedPolicy = UntestedPolicy.skip;
      final cmd = Command('dart test {tests}', 'dart', ['test', '{tests}']);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      expect(
        engine.commandForPrioritizedTests(cmd, [
          'test/a_test.dart',
        ], 'lib/unrelated.dart'),
        isNull,
      );
    });

    test('leaves a non-test command untouched', () {
      final mock = coverageMock();
      final config = importsConfig(mock);
      final cmd = Command('make -j8', 'make', ['-j8']);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      expect(
        identical(
          engine.commandForPrioritizedTests(cmd, [
            'test/a_test.dart',
          ], 'lib/a.dart'),
          cmd,
        ),
        isTrue,
      );
    });

    test('falls back to the original command when nothing is eligible', () {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      mock.rvFileContents['lib/a.dart'] = 'int a = 0;';
      final config = Configuration(mock, false);
      config.selectTests = TestSelection.none;
      final cmd = Command('dart test nonexistent_root', 'dart', [
        'test',
        'nonexistent_root',
      ]);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      expect(
        identical(
          engine.commandForPrioritizedTests(cmd, [
            'test/a_test.dart',
          ], 'lib/a.dart'),
          cmd,
        ),
        isTrue,
      );
    });
  });
  group('projectRoot resolution', () {
    test(
      'monorepo subdir command resolves package:foo under packages/foo/lib',
      () {
        final mock = MockSystemInteractions()..useRealFileSystem = false;
        mock.rvFileContents.addAll({
          'mono/packages/foo/pubspec.yaml': 'name: foo\n',
          'mono/packages/foo/lib/a.dart': "import 'b.dart';",
          'mono/packages/foo/lib/b.dart': 'int b = 1;',
          'mono/packages/foo/test/a_test.dart': "import 'package:foo/a.dart';",
          // root/decoy entries the unfixed code would use instead
          'pubspec.yaml': 'name: decoy\n',
          'lib/decoy.dart': 'int decoy() => 0;',
          'test/decoy_test.dart': 'void main() {}',
        });
        mock.rvDirectories.addAll({
          'mono',
          'mono/packages',
          'mono/packages/foo',
          'mono/packages/foo/lib',
          'mono/packages/foo/test',
          'lib',
          'test',
        });
        mock.rvDirectoryContents.addAll({
          'mono/packages/foo/lib': [
            'mono/packages/foo/lib/a.dart',
            'mono/packages/foo/lib/b.dart',
          ],
          'mono/packages/foo/test': ['mono/packages/foo/test/a_test.dart'],
          'lib': ['lib/decoy.dart'],
          'test': ['test/decoy_test.dart'],
        });
        final config = Configuration(mock, false);
        config.selectTests = TestSelection.imports;
        final cmd = Command('dart test', 'dart', ['test']);
        cmd.directory = 'packages/foo';
        config.commands.add(cmd);
        final engine = TestSelectionEngine(mock, config, projectRoot: 'mono');
        final scope = engine.cacheScopeFor(cmd, 'mono/packages/foo/lib/a.dart');
        expect(scope, isNotNull);
        // a.dart's dependency closure is b.dart (the target itself is excluded)
        expect(scope!.dependencies, contains('mono/packages/foo/lib/b.dart'));
        expect(
          scope.dependencies,
          isNot(contains('mono/packages/foo/lib/a.dart')),
        );
        expect(scope.tests, contains('mono/packages/foo/test/a_test.dart'));
        expect(scope.tests, isNot(contains('test/decoy_test.dart')));
      },
    );

    test('a foreign Directory.current outside projectRoot is not read', () {
      final project = Directory.systemTemp.createTempSync('zmt-ts-project-');
      final decoy = Directory.systemTemp.createTempSync('zmt-ts-decoy-');
      _writeFile('${project.path}/pubspec.yaml', 'name: pkg\n');
      _writeFile(
        '${project.path}/lib/a.dart',
        "import 'b.dart';\nint a() => 1;",
      );
      _writeFile('${project.path}/lib/b.dart', 'int b() => 2;');
      _writeFile(
        '${project.path}/test/a_test.dart',
        "import 'package:pkg/a.dart';\nvoid main() {}",
      );
      _writeFile('${decoy.path}/pubspec.yaml', 'name: decoy\n');
      _writeFile('${decoy.path}/lib/decoy.dart', 'int decoy() => 0;');
      _writeFile('${decoy.path}/test/decoy_test.dart', 'void main() {}');
      final original = Directory.current.path;
      Directory.current = decoy;
      try {
        final system = SystemInteractions(false, false);
        final config = Configuration(system, false)
          ..selectTests = TestSelection.imports;
        final cmd = Command('dart test', 'dart', ['test']);
        config.commands.add(cmd);
        final engine = TestSelectionEngine(
          system,
          config,
          projectRoot: project.path,
        );
        final result = engine.commandFor(
          cmd,
          p.join(project.path, 'lib/a.dart'),
        );
        expect(result, isNotNull);
        expect(result!.arguments, contains('test/a_test.dart'));
        expect(
          result.arguments,
          isNot(contains(p.join('test', 'decoy_test.dart'))),
        );
        expect(result.arguments, isNot(contains('decoy_test.dart')));
      } finally {
        Directory.current = original;
        project.deleteSync(recursive: true);
        decoy.deleteSync(recursive: true);
      }
    });
  });

  group('option values and the -- separator are not test roots', () {
    MockSystemInteractions mockWithUnit() {
      final mock = _mock();
      mock.rvFileContents['test/a_test.dart'] = "import 'package:pkg/x.dart';";
      mock.rvFileContents['test/unit/other_test.dart'] =
          "import 'package:pkg/y.dart';";
      mock.rvDirectories.addAll(['test/unit']);
      mock.rvDirectoryContents['test/unit'] = ['test/unit/other_test.dart'];
      mock.rvDirectoryContents['test'] = [
        'test/domain/x_test.dart',
        'test/data/y_test.dart',
        'test/integration/e2e_test.dart',
        'test/a_test.dart',
        'test/unit/other_test.dart',
      ];
      return mock;
    }

    test('keeps the subcommand and replaces only the real root when a '
        'value-taking flag precedes it', () {
      final mock = mockWithUnit();
      final engine = TestSelectionEngine(mock, _config(mock));
      final rewritten = engine.commandForTests(
        Command('dart --define foo=bar test test/unit', 'dart', [
          '--define',
          'foo=bar',
          'test',
          'test/unit',
        ]),
        ['test/a_test.dart'],
      );
      expect(rewritten.arguments, [
        '--define',
        'foo=bar',
        'test',
        'test/a_test.dart',
      ]);
    });

    test('does not treat the -r value json as a test root', () {
      final mock = _mock();
      mock.rvFileContents['json/j_test.dart'] = "import 'package:pkg/x.dart';";
      mock.rvDirectories.addAll(['json']);
      mock.rvDirectoryContents['json'] = ['json/j_test.dart'];
      final config = _config(mock);
      final cmd = Command('dart test -r json test/domain', 'dart', [
        'test',
        '-r',
        'json',
        'test/domain',
      ]);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final result = engine.commandFor(cmd, 'lib/x.dart')!;
      expect(result.arguments, [
        'test',
        '-r',
        'json',
        'test/domain/x_test.dart',
      ]);
    });

    test('stops root scanning at -- and keeps --name and its value', () {
      final mock = _mock();
      final config = _config(mock);
      final cmd = Command('dart test -- --name test', 'dart', [
        'test',
        '--',
        '--name',
        'test',
      ]);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final result = engine.commandFor(cmd, 'lib/x.dart')!;
      expect(result.arguments, [
        'test',
        '--',
        '--name',
        'test',
        'test/domain/x_test.dart',
      ]);
    });

    test('collects the root after a boolean VM flag that takes no value', () {
      final mock = mockWithUnit();
      final config = _config(mock);
      final cmd = Command('dart --observe test test/unit', 'dart', [
        '--observe',
        'test',
        'test/unit',
      ]);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final rewritten = engine.commandForTests(cmd, ['test/a_test.dart']);
      expect(rewritten.arguments, ['--observe', 'test', 'test/a_test.dart']);
    });

    test('keeps a value option\'s value out of the roots and collects the '
        'root after it', () {
      final mock = mockWithUnit();
      final config = _config(mock);
      final cmd = Command('dart --packages relpkg test test/unit', 'dart', [
        '--packages',
        'relpkg',
        'test',
        'test/unit',
      ]);
      config.commands.add(cmd);
      final engine = TestSelectionEngine(mock, config);
      final rewritten = engine.commandForTests(cmd, ['test/a_test.dart']);
      expect(rewritten.arguments, [
        '--packages',
        'relpkg',
        'test',
        'test/a_test.dart',
      ]);
    });
  });
}

void _writeFile(String path, String text) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}
