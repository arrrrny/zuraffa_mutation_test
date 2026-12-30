// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
import 'mock_system_interactions.dart';
import 'mock_test_runner.dart';

const _configPath = 'input.xml';
const _secondConfigPath = 'input2.xml';
const _config = '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>lib/a.dart</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">dart test</command>
  </commands>
</mutations>''';
const _secondConfig = '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>lib/a.dart</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">dart test --reporter expanded</command>
  </commands>
</mutations>''';

/// Builds a cached run over lib/a.dart -> lib/dep.dart with an unrelated
/// library file, an unrelated test, a test helper and a non-Dart fixture, so
/// each kind of edit can be told apart.
MutationTest _build(
  String cacheDir, {
  required TestSelection selection,
  List<String> configPaths = const [_configPath],
  String unrelated = 'int u = 0;',
  String dependency = 'int dep() => 0;',
  String helper = "import 'package:pkg/dep.dart';\nint fixture() => 0;",
  String unrelatedTest = 'void main() {}',
  String fixture = '{"value": 0}',
  String customRoot = '',
  String customFixture = '{"custom": 0}',
}) {
  final factory = MockPlatformFactory();
  final system =
      factory.createSystemInteractions(quiet: true) as MockSystemInteractions;
  system.useRealFileSystem = false;
  system.rvDirectories = {'lib', 'test', 'test/helpers'};
  system.rvDirectoryContents = {
    'lib': ['lib/a.dart', 'lib/dep.dart', 'lib/unrelated.dart'],
    'test': [
      'test/a_test.dart',
      'test/fixtures/response.json',
      'test/helpers/fixtures.dart',
      'test/unrelated_test.dart',
    ],
    'test/helpers': ['test/helpers/fixtures.dart'],
  };
  system.rvFileContents['pubspec.yaml'] = 'name: pkg\n';
  if (customRoot.isEmpty) {
    system.rvFileContents[_configPath] = _config;
  } else {
    // The custom root is a non-option directory argument of the command, so
    // the scoped asset digest covers it once the fix lands.
    system.rvFileContents[_configPath] =
        '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>lib/a.dart</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">dart test $customRoot</command>
  </commands>
</mutations>''';
    system.rvDirectories.add(customRoot);
    system.rvDirectoryContents[customRoot] = ['$customRoot/fixtures/data.json'];
    system.rvFileContents['$customRoot/fixtures/data.json'] = customFixture;
  }
  system.rvFileContents[_secondConfigPath] = _secondConfig;
  system.rvFileContents['lib/a.dart'] = "import 'dep.dart';\nint a() => 1 + 2;";
  system.rvFileContents['lib/dep.dart'] = dependency;
  system.rvFileContents['lib/unrelated.dart'] = unrelated;
  system.rvFileContents['test/a_test.dart'] = "import 'package:pkg/a.dart';\nimport 'helpers/fixtures.dart';\nvoid main() {}";
  system.rvFileContents['test/helpers/fixtures.dart'] = helper;
  system.rvFileContents['test/unrelated_test.dart'] = unrelatedTest;
  system.rvFileContents['test/fixtures/response.json'] = fixture;
  final run = MutationTest(
    configPaths,
    'out',
    false,
    false,
    ReportFormat.NONE,
    ruleFiles: [],
    builtinRules: true,
    quiet: true,
    platform: factory,
    allowLocalFull: true,
    cacheDirectory: cacheDir,
    selectTests: selection,
  );
  (factory.createTestRunner() as MockTestRunner).rvReport = TestReport(
    TestResult.Undetected,
  );
  return run;
}

void main() {
  late Directory scratch;
  setUp(() => scratch = Directory.systemTemp.createTempSync('zmt-scope-'));
  tearDown(() => scratch.deleteSync(recursive: true));

  test(
    'A1: an unrelated lib edit keeps every cache hit (imports selection)',
    () async {
      final cacheDir = '${scratch.path}/cache';
      final first = _build(cacheDir, selection: TestSelection.imports);
      await first.runMutationTest();
      final total = first.total;
      expect(total, greaterThan(0));
      expect(first.reporter.cacheHits, 0);

      final second = _build(
        cacheDir,
        selection: TestSelection.imports,
        unrelated: 'int u = 1; // edited',
      );
      await second.runMutationTest();
      expect(second.reporter.cacheMisses, 0);
      expect(second.reporter.cacheHits, total);
    },
  );

  test('A2: an edited dependency invalidates the cache', () async {
    final cacheDir = '${scratch.path}/cache';
    final first = _build(cacheDir, selection: TestSelection.imports);
    await first.runMutationTest();
    final second = _build(
      cacheDir,
      selection: TestSelection.imports,
      dependency: 'int dep() => 1; // edited',
    );
    await second.runMutationTest();
    expect(second.reporter.cacheHits, 0);
    expect(second.reporter.cacheMisses, first.total);
  });

  test('A2: an edited test helper invalidates the cache', () async {
    final cacheDir = '${scratch.path}/cache';
    final first = _build(cacheDir, selection: TestSelection.imports);
    await first.runMutationTest();
    final second = _build(
      cacheDir,
      selection: TestSelection.imports,
      helper: "import 'package:pkg/dep.dart';\nint fixture() => 1;",
    );
    await second.runMutationTest();
    expect(second.reporter.cacheHits, 0);
    expect(second.reporter.cacheMisses, first.total);
  });

  test(
    'A3: with select-tests=none an unrelated edit still invalidates',
    () async {
      final cacheDir = '${scratch.path}/cache';
      final first = _build(cacheDir, selection: TestSelection.none);
      await first.runMutationTest();
      final identical = _build(cacheDir, selection: TestSelection.none);
      await identical.runMutationTest();
      expect(identical.reporter.cacheHits, first.total);

      final unrelated = _build(
        cacheDir,
        selection: TestSelection.none,
        unrelated: 'int u = 2; // edited',
      );
      await unrelated.runMutationTest();
      expect(unrelated.reporter.cacheHits, 0);
    },
  );

  test(
    'A1: an unrelated test edit keeps every cache hit (imports selection)',
    () async {
      final cacheDir = '${scratch.path}/cache';
      final first = _build(cacheDir, selection: TestSelection.imports);
      await first.runMutationTest();
      final total = first.total;
      expect(total, greaterThan(0));

      final second = _build(
        cacheDir,
        selection: TestSelection.imports,
        unrelatedTest: 'void main() { print("edited"); }',
      );
      await second.runMutationTest();
      expect(second.reporter.cacheMisses, 0);
      expect(second.reporter.cacheHits, total);
    },
  );

  test('A2: an edited non-Dart fixture invalidates the cache', () async {
    final cacheDir = '${scratch.path}/cache';
    final first = _build(cacheDir, selection: TestSelection.imports);
    await first.runMutationTest();

    final second = _build(
      cacheDir,
      selection: TestSelection.imports,
      fixture: '{"value": 1}',
    );
    await second.runMutationTest();
    expect(second.reporter.cacheHits, 0);
    expect(second.reporter.cacheMisses, first.total);
  });

  test('A2: an edited non-Dart fixture under a custom test root invalidates the scoped cache', () async {
    final cacheDir = '${scratch.path}/cache';
    final first = _build(
      cacheDir,
      selection: TestSelection.imports,
      customRoot: 'integration_test',
    );
    await first.runMutationTest();
    expect(first.total, greaterThan(0));

    final second = _build(
      cacheDir,
      selection: TestSelection.imports,
      customRoot: 'integration_test',
      customFixture: '{"custom": 1}',
    );
    await second.runMutationTest();
    expect(second.reporter.cacheHits, 0);
    expect(second.reporter.cacheMisses, first.total);
  });

  test('A5: configurations do not share their scoped environments', () async {
    final cacheDir = '${scratch.path}/cache';
    final both = _build(
      cacheDir,
      selection: TestSelection.imports,
      configPaths: const [_configPath, _secondConfigPath],
    );
    await both.runMutationTest();
    expect(both.total, greaterThan(0));

    // The second configuration alone must replay everything the joint run
    // cached for it: with shared scope state those entries would carry the
    // first configuration's command digest and all be misses.
    final secondOnly = _build(
      cacheDir,
      selection: TestSelection.imports,
      configPaths: const [_secondConfigPath],
    );
    await secondOnly.runMutationTest();
    expect(secondOnly.reporter.cacheMisses, 0);
    expect(secondOnly.reporter.cacheHits, secondOnly.total);
  });

  group('projectRoot with a foreign Directory.current', () {
    late Directory project;
    late Directory decoy;

    setUp(() {
      project = Directory.systemTemp.createTempSync('zmt-cs-project-');
      addTearDown(() {
        if (project.existsSync()) {
          project.deleteSync(recursive: true);
        }
      });
      decoy = Directory.systemTemp.createTempSync('zmt-cs-decoy-');
      addTearDown(() {
        if (decoy.existsSync()) {
          decoy.deleteSync(recursive: true);
        }
      });
      _writeFile('${project.path}/pubspec.yaml', 'name: pkg\n');
      _writeFile('${project.path}/lib/a.dart', 'int a() => 1;');
      _writeFile('${project.path}/test/a_test.dart', 'void main() {}');
      // the decoy is a flutter project: a CWD-relative inference would say
      // "flutter test", the project is a dart project saying "dart test"
      _writeFile(
        '${decoy.path}/pubspec.yaml',
        'name: decoy\nenvironment:\n  sdk: flutter\n',
      );
      _writeFile('${decoy.path}/lib/decoy.dart', 'int decoy() => 0;');
      _writeFile('${decoy.path}/test/decoy_test.dart', 'void main() {}');
      final original = Directory.current.path;
      // Registered last so LIFO runs it before the temp dirs are deleted.
      addTearDown(() => Directory.current = original);
      Directory.current = decoy;
    });

    test(
      'inferCommandsIfEmpty and createCacheEnvironment read projectRoot',
      () {
        final system = SystemInteractions(false, false);
        final configuration = Configuration(
          system,
          false,
          projectRoot: project.path,
        );
        configuration.inferCommandsIfEmpty();
        expect(configuration.commands, hasLength(1));
        // inferred from the project's dart pubspec (program 'dart', original
        // 'dart test'), not the decoy's flutter pubspec
        expect(configuration.commands.single.original, 'dart test');
        expect(configuration.commands.single.command, 'dart');

        final digestBefore = createCacheEnvironment(
          system: system,
          configuration: configuration,
          projectRoot: project.path,
        ).digest;
        // editing a CWD-relative decoy must not move the digest
        _writeFile('${decoy.path}/lib/decoy.dart', 'int decoy() => 1;');
        expect(
          createCacheEnvironment(
            system: system,
            configuration: configuration,
            projectRoot: project.path,
          ).digest,
          digestBefore,
        );
        // editing the project must move it
        _writeFile('${project.path}/lib/a.dart', 'int a() => 2;');
        expect(
          createCacheEnvironment(
            system: system,
            configuration: configuration,
            projectRoot: project.path,
          ).digest,
          isNot(digestBefore),
        );
      },
    );
  });

  group('createCacheEnvironment projectRoot', () {
    test(
      'hashes projectRoot roots and environment files, not CWD defaults',
      () {
        final mock = MockSystemInteractions()..useRealFileSystem = false;
        mock.rvFileContents.addAll({
          'proj/pubspec.yaml': 'name: pkg\n',
          'proj/lib/a.dart': 'int a() => 1;',
          'proj/test/a_test.dart': 'void main() {}',
          'pubspec.yaml': 'name: decoy\n',
          'lib/decoy.dart': 'int decoy() => 0;',
          'test/decoy_test.dart': 'void main() {}',
        });
        mock.rvDirectories.addAll({
          'proj',
          'proj/lib',
          'proj/test',
          'lib',
          'test',
        });
        mock.rvDirectoryContents.addAll({
          'proj/lib': ['proj/lib/a.dart'],
          'proj/test': ['proj/test/a_test.dart'],
          'lib': ['lib/decoy.dart'],
          'test': ['test/decoy_test.dart'],
        });
        final config = Configuration(mock, false);
        final digest = createCacheEnvironment(
          system: mock,
          configuration: config,
          projectRoot: 'proj',
        ).digest;
        // unprefixed CWD-relative decoy content does not move the digest
        mock.rvFileContents['lib/decoy.dart'] = 'int decoy() => 1;';
        expect(
          createCacheEnvironment(
            system: mock,
            configuration: config,
            projectRoot: 'proj',
          ).digest,
          digest,
        );
        // project content does
        mock.rvFileContents['proj/lib/a.dart'] = 'int a() => 2;';
        expect(
          createCacheEnvironment(
            system: mock,
            configuration: config,
            projectRoot: 'proj',
          ).digest,
          isNot(digest),
        );
      },
    );
  });
}

void _writeFile(String path, String text) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}
