// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/test_selection.dart';
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

Configuration _config(MockSystemInteractions mock) {
  final config = Configuration(mock, false);
  config.selectTests = TestSelection.imports;
  return config;
}

void main() {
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
}
