// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:mutation_test/mutation_test.dart';
import 'package:mutation_test/src/core/core.dart';
import 'package:mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
import 'mock_system_interactions.dart';
import 'mock_test_runner.dart';

const _configPath = 'input.xml';
const _config = '''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>lib/a.dart</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">dart test</command>
  </commands>
</mutations>''';

/// Builds a cached run over lib/a.dart -> lib/dep.dart with an unrelated
/// library file and a test helper, so unrelated/dependency/test edits can be
/// told apart.
MutationTest _build(
  String cacheDir, {
  required TestSelection selection,
  String unrelated = 'int u = 0;',
  String dependency = 'int dep() => 0;',
  String helper = "import 'package:pkg/dep.dart';\nint fixture() => 0;",
}) {
  final factory = MockPlatformFactory();
  final system =
      factory.createSystemInteractions(quiet: true) as MockSystemInteractions;
  system.useRealFileSystem = false;
  system.rvDirectories = {'lib', 'test', 'test/helpers'};
  system.rvDirectoryContents = {
    'lib': ['lib/a.dart', 'lib/dep.dart', 'lib/unrelated.dart'],
    'test': ['test/a_test.dart', 'test/helpers/fixtures.dart'],
    'test/helpers': ['test/helpers/fixtures.dart'],
  };
  system.rvFileContents['pubspec.yaml'] = 'name: pkg\n';
  system.rvFileContents[_configPath] = _config;
  system.rvFileContents['lib/a.dart'] = "import 'dep.dart';\nint a() => 1 + 2;";
  system.rvFileContents['lib/dep.dart'] = dependency;
  system.rvFileContents['lib/unrelated.dart'] = unrelated;
  system.rvFileContents['test/a_test.dart'] = "import 'package:pkg/a.dart';\nimport 'helpers/fixtures.dart';\nvoid main() {}";
  system.rvFileContents['test/helpers/fixtures.dart'] = helper;
  final run = MutationTest(
    [_configPath],
    'out',
    false,
    false,
    ReportFormat.NONE,
    ruleFiles: [],
    builtinRules: true,
    quiet: true,
    platform: factory,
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
}
