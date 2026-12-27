// Regression for issue #90: TestRunner.run() passed the literal `{tests}`
// placeholder to the test command on baseline runs (targetFile == null &&
// testTargets == null), so the baseline check aborted with
// "Running the test commands failed with unmodified code!". The placeholder
// must be expanded to the command's configured/discovered test roots (or
// removed when the command declares no roots).
//
// The detector scripts below exit 1 when the literal placeholder reaches the
// process (the bug) and 0 when it was expanded to a real test path (or
// removed, for the no-roots case). They build the pattern with octal escapes
// so the script source itself never contains the contiguous `{tests}` token
// the runner rewrites.

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/mutation_test.dart';
import 'package:zuraffa_mutation_test/src/reports/report_formats.dart';
import 'package:test/test.dart';

import 'mock_platform_factory.dart';
import 'mock_system_interactions.dart';

/// Exits 1 if the literal `{tests}` placeholder reaches the process, or if
/// no argument looks like a test path (nothing was expanded). Exits 0 when
/// the placeholder was expanded to a root or a test file.
const _detectExpansion = r'''
P=$(printf '\173tests\175')
found=0
for a in "$0" "$@"; do
  case "$a" in *"$P"*) exit 1;; esac
  case "$a" in test|*'_test.dart') found=1;; esac
done
[ "$found" = 1 ] || exit 1
exit 0
''';

/// Exits 1 only if the literal `{tests}` placeholder reaches the process.
/// Used for the no-roots case, where removing the placeholder (leaving no
/// explicit test path) is the correct behavior.
const _detectPlaceholder = r'''
P=$(printf '\173tests\175')
for a in "$0" "$@"; do
  case "$a" in *"$P"*) exit 1;; esac
done
exit 0
''';

/// A mock filesystem that has a `test` root with one test file, so a
/// `{tests}` command expands to that root.
MockSystemInteractions _mockWithRoots() {
  final mock = MockSystemInteractions()..useRealFileSystem = false;
  mock.rvDirectories.addAll({'lib', 'test'});
  mock.rvDirectoryContents['lib'] = ['lib/a.dart'];
  mock.rvDirectoryContents['test'] = ['test/a_test.dart'];
  mock.rvFileContents['lib/a.dart'] = 'int a = 0;';
  mock.rvFileContents['test/a_test.dart'] = 'void main() {}';
  return mock;
}

/// A mock filesystem with no test root and no explicit root argument, so a
/// `{tests}` command must have the placeholder removed.
MockSystemInteractions _mockWithoutRoots() {
  final mock = MockSystemInteractions()..useRealFileSystem = false;
  mock.rvDirectories.add('lib');
  mock.rvDirectoryContents['lib'] = ['lib/a.dart'];
  mock.rvFileContents['lib/a.dart'] = 'int a = 0;';
  return mock;
}

void main() {
  test(
    'TestRunner.run expands {tests} to the command roots on a baseline run',
    () async {
      final mock = _mockWithRoots();
      final config = Configuration(mock, false);
      config.commands.add(
        Command('sh -c "$_detectExpansion" {tests}', 'sh', [
          '-c',
          _detectExpansion,
          '{tests}',
        ]),
      );
      final report = await (TestRunner()..allowLocalFull = true).run(
        config,
        mock,
      );
      // The literal placeholder must never reach the process, and the roots
      // must be passed instead: a passing baseline (Undetected) proves both.
      expect(report.result, TestResult.Undetected);
    },
  );

  test('TestRunner.run removes {tests} when the command declares no roots', () async {
    final mock = _mockWithoutRoots();
    final config = Configuration(mock, false);
    config.commands.add(
      Command('sh -c "$_detectPlaceholder" {tests}', 'sh', [
        '-c',
        _detectPlaceholder,
        '{tests}',
      ]),
    );
    final report = await (TestRunner()..allowLocalFull = true).run(
      config,
      mock,
    );
    // The placeholder is gone (or would make the detector exit 1 -> Detected).
    expect(report.result, TestResult.Undetected);
  });

  test(
    'MutationTest.checkTests passes with a {tests} command (issue #90)',
    () async {
      final mutations = MutationTest(
        [],
        'out',
        false,
        false,
        ReportFormat.NONE,
        platform: MockPlatformFactory(),
      );
      final system = (mutations.platformFactory as MockPlatformFactory).system!;
      final config = Configuration(system, false);
      config.commands.add(
        Command('sh -c "$_detectExpansion" {tests}', 'sh', [
          '-c',
          _detectExpansion,
          '{tests}',
        ]),
      );
      // With the bug, the literal placeholder reaches the detector, the
      // baseline is Detected, and checkTests throws MutationError.
      await mutations.checkTests(config, TestRunner()..allowLocalFull = true);
    },
  );
}
