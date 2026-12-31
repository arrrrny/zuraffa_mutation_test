// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';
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

/// A host that is not a [Configuration]: proves the selection engine binds
/// through the four-member [TestSelectionHost] interface rather than the
/// concrete Configuration type, which is what breaks the configuration/core
/// import cycle.
class _StubHost implements TestSelectionHost {
  _StubHost(this.commands);

  @override
  final List<Command> commands;
<<<<<<< HEAD

=======
>>>>>>> origin/master
  @override
  final TestSelection selectTests = TestSelection.imports;
  @override
  UntestedPolicy untestedPolicy = UntestedPolicy.fullSuite;
  @override
  List<PathMatcher> alwaysRunTests = [];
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

  test(
    'the engine binds to a TestSelectionHost that is not a Configuration',
    () {
      final mock = _mock();
      final cmd = Command('dart test test/domain', 'dart', [
        'test',
        'test/domain',
      ]);
      final host = _StubHost([cmd]);
      final engine = TestSelectionEngine(mock, host);
      final result = engine.commandFor(cmd, 'lib/x.dart')!;
      expect(
        result.arguments,
        ['test', 'test/domain/x_test.dart'],
        reason:
            'a non-Configuration host is selected exactly like a '
            'Configuration - the seam drops into the existing surface',
      );
    },
  );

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
}
