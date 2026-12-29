// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:test/test.dart';

void main() {
  group('command early termination', () {
    test('detects dart and flutter test commands', () {
      expect(
        Command('dart test', 'dart', ['test']).runsDartOrFlutterTests,
        true,
      );
      expect(
        Command('flutter test', 'flutter', ['test']).runsDartOrFlutterTests,
        true,
      );
      expect(
        Command('dart test', '/usr/local/bin/dart', [
          'test',
        ]).runsDartOrFlutterTests,
        true,
      );
      expect(
        Command('dart test', 'dart.exe', ['test']).runsDartOrFlutterTests,
        true,
      );
      expect(
        Command('dart run', 'dart', ['run', 'x.dart']).runsDartOrFlutterTests,
        false,
      );
      expect(Command('make', 'make', ['test']).runsDartOrFlutterTests, false);
    });

    test('injects fail-fast and the json reporter into dart test', () {
      final cmd = Command('dart test', 'dart', ['test']);
      expect(cmd.resolvedArguments(true), [
        'test',
        '--fail-fast',
        '--reporter',
        'json',
      ]);
      expect(cmd.resolvedArguments(false), ['test']);
    });

    test('injects fail-fast and the json reporter into flutter test', () {
      final cmd = Command('flutter test', 'flutter', ['test']);
      expect(cmd.resolvedArguments(true), [
        'test',
        '--fail-fast',
        '--reporter',
        'json',
      ]);
    });

    test('does not duplicate existing flags', () {
      final cmd = Command('dart test --fail-fast -r json', 'dart', [
        'test',
        '--fail-fast',
        '-r',
        'json',
      ]);
      expect(cmd.resolvedArguments(true), [
        'test',
        '--fail-fast',
        '-r',
        'json',
      ]);
      expect(cmd.resolvesJsonMonitor(true), true);
    });

    test('honors an explicit no-fail-fast flag', () {
      final cmd = Command('dart test --no-fail-fast', 'dart', [
        'test',
        '--no-fail-fast',
      ]);
      expect(cmd.resolvesJsonMonitor(true), false);
      expect(cmd.resolvedArguments(true), ['test', '--no-fail-fast']);
    });

    test('no-fail-fast disables the monitor of an explicit json reporter', () {
      final cmd = Command('dart test --no-fail-fast -r json', 'dart', [
        'test',
        '--no-fail-fast',
        '-r',
        'json',
      ]);
      expect(cmd.resolvesJsonMonitor(true), false);
      expect(cmd.resolvedArguments(true), [
        'test',
        '--no-fail-fast',
        '-r',
        'json',
      ]);
    });

    test('retry is resolved from the attribute and no-retry', () {
      final cmd = Command('dart test', 'dart', ['test'])..retry = 2;
      expect(cmd.resolvesRetry, 2);
      final noRetry = Command('dart test --no-retry', 'dart', [
        'test',
        '--no-retry',
      ])..retry = 2;
      expect(noRetry.resolvesRetry, 0);
    });

    test('a per command fail-fast attribute overrides the global setting', () {
      final cmd = Command('dart test', 'dart', ['test'])..failFast = false;
      expect(cmd.resolvesFailFast(true), false);
      expect(cmd.resolvedArguments(true), ['test']);
      cmd.failFast = true;
      expect(cmd.resolvesFailFast(false), true);
      expect(cmd.resolvedArguments(false), [
        'test',
        '--fail-fast',
        '--reporter',
        'json',
      ]);
    });

    test(
      'an explicit reporter attribute disables the automatic json monitor',
      () {
        final cmd = Command('dart test', 'dart', ['test'])
          ..reporter = 'expanded';
        expect(cmd.resolvesJsonMonitor(true), false);
        expect(cmd.resolvedArguments(true), [
          'test',
          '--fail-fast',
          '--reporter',
          'expanded',
        ]);
      },
    );

    test('reporter json enables the monitor without fail fast', () {
      final cmd = Command('some tool', 'some_tool', ['--json'])
        ..reporter = 'json';
      expect(cmd.resolvesJsonMonitor(false), true);
      expect(cmd.resolvesFailFast(false), false);
      expect(cmd.resolvedArguments(false), ['--json']);
    });

    test('non test commands are untouched', () {
      final cmd = Command('make', 'make', ['-j8']);
      expect(cmd.resolvedArguments(true), ['-j8']);
      expect(cmd.resolvesJsonMonitor(true), false);
    });

    test('a stall limit streams json on the baseline run too', () {
      final cmd = Command('dart test', 'dart', ['test'])
        ..testStallTimeout = const Duration(seconds: 5);
      expect(cmd.resolvedArguments(true, earlyKill: false), [
        'test',
        '--reporter',
        'json',
      ]);
      expect(cmd.stallLimitIsInert, false);
    });

    test('a non json reporter makes the stall limit inert', () {
      final cmd = Command('dart test', 'dart', ['test'])
        ..testStallTimeout = const Duration(seconds: 5)
        ..reporter = 'expanded';
      expect(cmd.stallLimitIsInert, true);
      expect(
        cmd.resolvedArguments(false),
        containsAllInOrder(['--reporter', 'expanded']),
      );
    });

    group('runsDartOrFlutterTests ignores option values and trailing args', () {
      test('dart analyze test is not a test command', () {
        expect(
          Command('dart analyze test', 'dart', [
            'analyze',
            'test',
          ]).runsDartOrFlutterTests,
          false,
        );
      });

      test('dart run tool/x.dart test is not a test command', () {
        expect(
          Command('dart run tool/x.dart test', 'dart', [
            'run',
            'tool/x.dart',
            'test',
          ]).runsDartOrFlutterTests,
          false,
        );
      });

      test('dart --define foo=bar test is still a test command', () {
        expect(
          Command('dart --define foo=bar test', 'dart', [
            '--define',
            'foo=bar',
            'test',
          ]).runsDartOrFlutterTests,
          true,
        );
      });

      test('dart --observe test is still a test command', () {
        expect(
          Command('dart --observe test', 'dart', [
            '--observe',
            'test',
          ]).runsDartOrFlutterTests,
          true,
        );
      });
    });
  });
}
