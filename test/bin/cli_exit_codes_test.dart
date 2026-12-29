// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

final _exec = Platform.resolvedExecutable;

/// Runs the CLI with [arguments] and returns (exitCode, stdout, stderr).
Future<(int, String, String)> _runCli(List<String> arguments) async {
  final process = await Process.start(_exec, [
    'run',
    'bin/mutation_test.dart',
    ...arguments,
  ]);
  final stdoutText = process.stdout.transform(utf8.decoder).join();
  final stderrText = process.stderr.transform(utf8.decoder).join();
  final code = await process.exitCode.timeout(const Duration(seconds: 300));
  return (code, await stdoutText, await stderrText);
}

void main() {
  late Directory work;
  setUp(() {
    work = Directory.systemTemp.createTempSync('zmt-cli-');
    File('${work.path}/tiny.dart')
        .writeAsStringSync('int add(int a, int b) => a + b;\n');
    // `dart --version` always returns 0: every mutation survives -> the gate
    // fails.
    File('${work.path}/gate.xml').writeAsStringSync('''
<mutations version="1.0">
  <files>
    <file>tiny.dart</file>
  </files>
  <commands>
    <command group="test" expected-return="0">dart --version</command>
  </commands>
</mutations>
''');
    File('${work.path}/pubspec.yaml').writeAsStringSync(
      'name: zmt_cli_fixture\nenvironment:\n  sdk: ">=3.0.0 <4.0.0"\n',
    );
  });
  tearDown(() => work.deleteSync(recursive: true));

  /// Runs the CLI with [arguments] inside the fixture [work] directory.
  Future<(int, String, String)> runInWork(List<String> arguments) async {
    final entryPoint = '${Directory.current.path}/bin/mutation_test.dart';
    final process = await Process.start(_exec, [
      entryPoint,
      ...arguments,
    ], workingDirectory: work.path);
    final stdoutText = process.stdout.transform(utf8.decoder).join();
    final stderrText = process.stderr.transform(utf8.decoder).join();
    final code = await process.exitCode.timeout(const Duration(seconds: 300));
    return (code, await stdoutText, await stderrText);
  }

  group('CLI exit codes', () {
    test('exit 0 on --version', () async {
      final (code, _, _) = await _runCli(['--version']);
      expect(code, 0);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('exit 0 on --help', () async {
      final (code, _, _) = await _runCli(['--help']);
      expect(code, 0);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('exit 2 on an unknown option (usage error)', () async {
      final (code, _, _) = await _runCli(['--this-flag-does-not-exist']);
      expect(code, 2);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('exit 2 on a processing error (missing input file)', () async {
      final (code, _, err) = await _runCli([
        '--allow-local-full',
        '-f',
        'none',
        'no/such/file.xml',
      ]);
      expect(code, 2);
      expect(err, contains('Error while processing'));
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('exit 1 when the quality gate fails (surviving mutants)', () async {
      final (code, _, _) = await runInWork([
        '--allow-local-full',
        '-f',
        'none',
        'gate.xml',
      ]);
      expect(code, 1);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('exit 2 on --schemata --sandbox (configuration error)', () async {
      final (code, out, err) = await _runCli(['--schemata', '--sandbox']);
      expect(code, 2);
      expect(
        err,
        contains(
          '--schemata / --mode=schemata cannot be combined with --concurrency > 1 or --sandbox',
        ),
      );
      expect(out, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('exit 2 on --schemata -j 2 (configuration error)', () async {
      final (code, out, err) = await _runCli(['--schemata', '-j', '2']);
      expect(code, 2);
      expect(
        err,
        contains(
          '--schemata / --mode=schemata cannot be combined with --concurrency > 1 or --sandbox',
        ),
      );
      expect(out, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 5)));

    test('exit 2 on --mode=schemata --sandbox (configuration error)', () async {
      final (code, out, err) = await _runCli(['--mode=schemata', '--sandbox']);
      expect(code, 2);
      expect(
        err,
        contains(
          '--schemata / --mode=schemata cannot be combined with --concurrency > 1 or --sandbox',
        ),
      );
      expect(out, isEmpty);
    }, timeout: const Timeout(Duration(minutes: 5)));
  });

  group('CLI diagnostics', () {
    test('usage errors are written to stderr', () async {
      final (code, out, err) = await _runCli(['--this-flag-does-not-exist']);
      expect(code, 2);
      expect(err, contains('Error while parsing command line arguments'));
      expect(
        out,
        isNot(contains('Error while parsing command line arguments')),
      );
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
