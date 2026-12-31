// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';

void main() {
  group('Command', () {
    test('hasTestsPlaceholder follows the arguments', () {
      final placeholder = Command('dart test {tests}', 'dart', [
        'test',
        '{tests}',
      ]);
      final embedded = Command('dart test x{tests}y', 'dart', [
        'test',
        'x{tests}y',
      ]);
      final without = Command('dart test', 'dart', ['test']);
      expect(placeholder.hasTestsPlaceholder, true);
      expect(embedded.hasTestsPlaceholder, true);
      expect(without.hasTestsPlaceholder, false);
    });

    test('the placeholder token is exactly {tests}', () {
      expect(Command.testsPlaceholder, '{tests}');
    });

    test('original is preserved verbatim and the command is separate', () {
      final c = Command('  dart test -r json ', 'dart', ['test', '-r', 'json']);
      expect(c.original, '  dart test -r json ');
      expect(c.command, 'dart');
      expect(c.arguments, ['test', '-r', 'json']);
    });

    test('reporterInArguments reads --reporter, -r and inline forms', () {
      String? reporterOf(List<String> args) =>
          Command('dart test', 'dart', args).reporterInArguments;
      expect(reporterOf(['test', '--reporter', 'compact']), 'compact');
      expect(reporterOf(['test', '-r', 'expanded']), 'expanded');
      expect(reporterOf(['test', '--reporter=json']), 'json');
      expect(reporterOf(['test', '-r=json']), 'json');
      expect(reporterOf(['test', '--reporter']), isNull);
      expect(reporterOf(['test']), isNull);
    });

    test('resolvesFailFast prefers the per command setting', () {
      final on = Command('dart test', 'dart', ['test'])..failFast = true;
      final off = Command('dart test', 'dart', ['test'])..failFast = false;
      final unset = Command('dart test', 'dart', ['test']);
      expect(on.resolvesFailFast(false), true);
      expect(off.resolvesFailFast(true), false);
      expect(unset.resolvesFailFast(true), true);
      expect(unset.resolvesFailFast(false), false);
    });

    test('resolvesRetry honors --no-retry over the retry attribute', () {
      final retries = Command('dart test', 'dart', ['test'])..retry = 3;
      final noRetry = Command('dart test', 'dart', ['test', '--no-retry'])
        ..retry = 3;
      expect(retries.resolvesRetry, 3);
      expect(noRetry.resolvesRetry, 0);
      expect(Command('dart test', 'dart', ['test']).resolvesRetry, 0);
    });

    test('resolvesJsonMonitor short circuits on --no-fail-fast', () {
      final c = Command('dart test', 'dart', [
        'test',
        '--no-fail-fast',
        '--reporter',
        'json',
      ])..failFast = true;
      expect(c.resolvesJsonMonitor(true), false);
    });

    test('resolvesJsonMonitor with a configured reporter field', () {
      final json = Command('dart test', 'dart', ['test'])
        ..reporter = 'json'
        ..failFast = false;
      final compact = Command('dart test', 'dart', ['test'])
        ..reporter = 'compact'
        ..failFast = true;
      expect(json.resolvesJsonMonitor(false), true);
      expect(compact.resolvesJsonMonitor(true), false);
    });

    test('resolvesJsonMonitor with a reporter given in the arguments', () {
      final json = Command('dart test', 'dart', ['test', '-r', 'json']);
      final compact = Command('dart test', 'dart', ['test', '-r', 'compact']);
      expect(json.resolvesJsonMonitor(false), true);
      expect(compact.resolvesJsonMonitor(true), false);
    });

    test('resolvesJsonMonitor falls back to fail fast on test commands', () {
      final c = Command('dart test', 'dart', ['test'])..failFast = true;
      final plain = Command('dart test', 'dart', ['test']);
      expect(c.resolvesJsonMonitor(false), true);
      expect(plain.resolvesJsonMonitor(false), false);
      expect(plain.resolvesJsonMonitor(true), true);
    });

    test('a non test command never gets the json monitor by default', () {
      final c = Command('make check', 'make', ['check'])..failFast = true;
      expect(c.resolvesJsonMonitor(true), false);
    });

    test(
      'copyWithArguments rebuilds original from command and new arguments',
      () {
        final c = Command('dart test -r compact', 'dart', [
          'test',
          '-r',
          'compact',
        ]);
        final copy = c.copyWithArguments(['test', '-r', 'json']);
        expect(copy.command, 'dart');
        expect(copy.arguments, ['test', '-r', 'json']);
        expect(copy.original, 'dart test -r json');
        expect(copy.hasTestsPlaceholder, false);
      },
    );

    test('copyWithArguments carries every setting across', () {
      final c = Command('dart test', 'dart', ['test'])
        ..group = 'unit'
        ..directory = 'pkg'
        ..expectedReturnValue = 1
        ..timeout = const Duration(seconds: 5)
        ..maxMemoryMb = 512
        ..testStallTimeout = const Duration(seconds: 30)
        ..selectTests = TestSelection.imports
        ..failFast = true
        ..reporter = 'json'
        ..retry = 2;
      final copy = c.copyWithArguments(['test', '--no-fail-fast']);
      expect(copy.group, 'unit');
      expect(copy.directory, 'pkg');
      expect(copy.expectedReturnValue, 1);
      expect(copy.timeout, const Duration(seconds: 5));
      expect(copy.maxMemoryMb, 512);
      expect(copy.testStallTimeout, const Duration(seconds: 30));
      expect(copy.selectTests, TestSelection.imports);
      expect(copy.failFast, true);
      expect(copy.reporter, 'json');
      expect(copy.retry, 2);
      expect(copy.original, isNot(c.original));
    });

    test('copyWithArguments trims a command without arguments', () {
      final c = Command('make ', 'make', []);
      expect(c.copyWithArguments([]).original, 'make');
    });

    test('resolvedArguments leaves non test commands untouched', () {
      final c = Command('make check', 'make', ['check'])..failFast = true;
      expect(c.resolvedArguments(true), ['check']);
    });

    test('resolvedArguments without early kill omits fail fast but keeps the json reporter', () {
      final c = Command('dart test', 'dart', ['test'])..failFast = true;
      // The baseline run needs the json events for the stall watchdog, so the
      // reporter streams even when no early kill flag is added.
      expect(c.resolvedArguments(true, earlyKill: false), [
        'test',
        '--reporter',
        'json',
      ]);
    });

    test(
      'resolvedArguments without early kill and without fail fast is untouched',
      () {
        final c = Command('dart test', 'dart', ['test']);
        expect(c.resolvedArguments(false, earlyKill: false), ['test']);
      },
    );

    test('resolvedArguments adds the json reporter when the monitor is on', () {
      final c = Command('dart test', 'dart', ['test'])..failFast = true;
      expect(c.resolvedArguments(false), [
        'test',
        '--fail-fast',
        '--reporter',
        'json',
      ]);
    });

    test('resolvedArguments keeps an explicit non json reporter and adds no monitor', () {
      final c = Command('dart test -r compact', 'dart', [
        'test',
        '-r',
        'compact',
      ])..failFast = true;
      expect(c.resolvedArguments(true), [
        'test',
        '-r',
        'compact',
        '--fail-fast',
      ]);
    });

    test(
      'resolvedArguments adds the configured reporter field when no monitor',
      () {
        final c = Command('dart test', 'dart', ['test'])..reporter = 'compact';
        expect(c.resolvedArguments(false), ['test', '--reporter', 'compact']);
      },
    );

    test(
      'resolvedArguments streams json for a stall limit even without fail fast',
      () {
        final c = Command('dart test', 'dart', ['test'])
          ..testStallTimeout = const Duration(seconds: 10);
        expect(c.resolvedArguments(false), ['test', '--reporter', 'json']);
      },
    );

    test('stallLimitIsInert is false without a configured stall timeout', () {
      final c = Command('dart test -r compact', 'dart', [
        'test',
        '-r',
        'compact',
      ]);
      expect(c.stallLimitIsInert, false);
    });

    test('stallLimitIsInert is false on a non test command', () {
      final c = Command('make check', 'make', ['check'])
        ..testStallTimeout = const Duration(seconds: 10)
        ..reporter = 'compact';
      expect(c.stallLimitIsInert, false);
    });

    test('stallLimitIsInert reads the reporter from the field', () {
      final c = Command('dart test', 'dart', ['test'])
        ..testStallTimeout = const Duration(seconds: 10)
        ..reporter = 'compact';
      final ok = Command('dart test', 'dart', ['test'])
        ..testStallTimeout = const Duration(seconds: 10)
        ..reporter = 'json';
      expect(c.stallLimitIsInert, true);
      expect(ok.stallLimitIsInert, false);
    });

    test('runsDartOrFlutterTests strips a windows .exe suffix', () {
      final dartExe = Command('dart.exe test', 'dart.exe', ['test']);
      final flutterExe = Command('flutter.exe test', 'flutter.exe', ['test']);
      final other = Command('tool.exe test', 'tool.exe', ['test']);
      expect(dartExe.runsDartOrFlutterTests, true);
      expect(flutterExe.runsDartOrFlutterTests, true);
      expect(other.runsDartOrFlutterTests, false);
    });

    test('runsDartOrFlutterTests accepts a full path to the executable', () {
      final c = Command('/usr/bin/dart test', '/usr/bin/dart', ['test']);
      final win = Command(
        r'C:\flutter\flutter.bat test',
        r'C:\flutter\flutter.bat',
        ['test'],
      );
      expect(c.runsDartOrFlutterTests, true);
      expect(win.runsDartOrFlutterTests, false);
    });

    test('the arguments list is unmodifiable', () {
      final c = Command('dart test', 'dart', ['test']);
      expect(() => c.arguments.add('x'), throwsUnsupportedError);
    });

    test('toString quotes the original command line', () {
      final c = Command('dart test', 'dart', ['test']);
      expect(c.toString(), 'Command: "dart test"');
    });
  });

  group('valueTakingDartOptions', () {
    test('value taking options and the boolean VM flags', () {
      expect(valueTakingDartOptions, containsAll(['-r', '--reporter', '-j']));
      expect(valueTakingDartOptions, containsAll(['-p', '--platform', '-t']));
      expect(valueTakingDartOptions, contains('--coverage-path'));
      expect(valueTakingDartOptions, isNot(contains('--observe')));
      expect(valueTakingDartOptions, isNot(contains('--enable-vm-service')));
    });
  });

  group('TestReport', () {
    test('result only', () {
      final r = TestReport(TestResult.Undetected);
      expect(r.result, TestResult.Undetected);
      expect(r.command, isNull);
      expect(r.killingTest, isNull);
      expect(r.killingTestFile, isNull);
      expect(r.killingTestDurationMs, isNull);
    });

    test('carries the killing test details', () {
      final c = Command('dart test', 'dart', ['test']);
      final r = TestReport(
        TestResult.Detected,
        command: c,
        killingTest: 'kills the mutant',
        killingTestFile: 'test/a_test.dart',
        killingTestDurationMs: 42,
      );
      expect(r.command, same(c));
      expect(r.killingTest, 'kills the mutant');
      expect(r.killingTestFile, 'test/a_test.dart');
      expect(r.killingTestDurationMs, 42);
    });
  });

  group('TestSelection and UntestedPolicy', () {
    test('exactly the documented values in declaration order', () {
      expect(TestSelection.values, [TestSelection.none, TestSelection.imports]);
      expect(UntestedPolicy.values, [
        UntestedPolicy.fullSuite,
        UntestedPolicy.skip,
      ]);
    });
  });
}
