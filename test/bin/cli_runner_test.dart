// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:test/test.dart';

import 'package:zuraffa_mutation_test/src/cli/cli_runner.dart' as cli;
import 'package:zuraffa_mutation_test/src/version.dart';

/// Runs the CLI in-process with [arguments], capturing the stdout/stderr
/// sinks the runner was given, and returns (exitCode, stdout, stderr).
Future<(int, String, String)> runCliCaptured(List<String> arguments) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await cli.runCli(arguments, out: out, err: err);
  return (code, out.toString(), err.toString());
}

/// A tiny mutation target whose test command never reads it: every mutant
/// survives, so a real run exits 1.
late String _tiny;
late String _gateXml;
late String _customRules;

/// Runs the CLI in-process inside a throwaway fixture directory and returns
/// (exitCode, stdout, stderr).
Future<(int, String, String)> runInFixture(List<String> arguments) async {
  final out = StringBuffer();
  final err = StringBuffer();
  final code = await cli.runCli(
    ['-f', 'none', '-o', '${_work.path}/out', ...arguments],
    out: out,
    err: err,
  );
  return (code, out.toString(), err.toString());
}

late Directory _work;

void main() {
  setUp(() {
    _work = Directory.systemTemp.createTempSync('zmt-cli-runner-');
    _tiny = '${_work.path}/tiny.dart';
    File(_tiny).writeAsStringSync('int add(int a, int b) => a + b;\n');
    // Builtin rules apply (no <rules>, no -r); the command never reads the
    // target, so every mutant survives -> the quality gate fails -> exit 1.
    _gateXml = '${_work.path}/gate.xml';
    File(_gateXml).writeAsStringSync('''
<mutations version="1.0">
  <files><file>$_tiny</file></files>
  <commands><command group="test" expected-return="0">${Platform.resolvedExecutable} --version</command></commands>
</mutations>
''');
    // A rules document whose literal matches nothing: with -r alone (builtin
    // off) the census plans 0 mutations; with -b builtin rules come back.
    _customRules = '${_work.path}/rules.xml';
    File(_customRules).writeAsStringSync('''
<mutations version="1.0">
  <rules><literal text="no-such-literal-anywhere"><mutation text="replacement"/></literal></rules>
</mutations>
''');
  });

  tearDown(() => _work.deleteSync(recursive: true));

  group('exit codes 0/1/2 and stdout/stderr routing', () {
    test('--version exits 0 on stdout with stderr empty', () async {
      final (code, out, err) = await runCliCaptured(['--version']);
      expect(code, 0);
      expect(out.trim(), isNotEmpty);
      expect(err, isEmpty);
    });

    test(
      '--about exits 0 on stdout and prints the version then licenses',
      () async {
        final (code, out, err) = await runCliCaptured(['--about']);
        expect(code, 0);
        expect(out, contains(mutationTestVersion()));
        expect(err, isEmpty);
      },
    );

    test(
      '--help exits 0 on stdout with the usage text, stderr empty',
      () async {
        final (code, out, err) = await runCliCaptured(['--help']);
        expect(code, 0);
        expect(out, contains('Usage : mutation-test'));
        expect(out, contains('--concurrency'));
        expect(err, isEmpty);
      },
    );

    test('-s prints the example XML on stdout, exits 0', () async {
      final (code, out, err) = await runCliCaptured(['-s']);
      expect(code, 0);
      expect(out, contains('<mutations'));
      expect(err, isEmpty);
    });

    test('-s documents the ast-resolved engine (MT-12)', () async {
      final (code, out, err) = await runCliCaptured(['-s']);
      expect(code, 0);
      expect(err, isEmpty);
      // `--engine=ast-resolved` is accepted by the CLI; the printed sample
      // must describe it next to `regex` and `ast` so users can discover it
      // from `-s` alone.
      expect(out, contains('ast-resolved'));
      expect(out, contains('AnalysisContextCollection'));
    });

    test('-g prints the builtin rules XML on stdout, exits 0', () async {
      final (code, out, err) = await runCliCaptured(['-g']);
      expect(code, 0);
      expect(out, contains('<rules>'));
      expect(err, isEmpty);
    });

    test('an unknown option exits 2 on stderr with empty stdout', () async {
      final (code, out, err) = await runCliCaptured([
        '--this-flag-does-not-exist',
      ]);
      expect(code, 2);
      expect(err, contains('Error while parsing command line arguments'));
      expect(out, isEmpty);
    });

    test('an invalid --concurrency exits 2 on stderr', () async {
      final (code, out, err) = await runCliCaptured([
        '--concurrency',
        'abc',
        _gateXml,
      ]);
      expect(code, 2);
      expect(err, contains('Invalid value for --concurrency'));
      expect(out, isEmpty);
    });

    test('a malformed --shard exits 2 on stderr', () async {
      final (code, out, err) = await runCliCaptured([
        '--shard',
        'nope',
        _gateXml,
      ]);
      expect(code, 2);
      expect(err, contains('--shard expects'));
      expect(out, isEmpty);
    });

    test('--max-survivors 0 exits 2 on stderr', () async {
      final (code, out, err) = await runCliCaptured([
        '--max-survivors',
        '0',
        _gateXml,
      ]);
      expect(code, 2);
      expect(err, contains('--max-survivors must be a positive integer'));
      expect(out, isEmpty);
    });

    test('--schemata with --sandbox exits 2 on stderr', () async {
      final (code, out, err) = await runCliCaptured([
        '--schemata',
        '--sandbox',
      ]);
      expect(code, 2);
      expect(
        err,
        contains(
          '--schemata / --mode=schemata cannot be combined with --concurrency > 1 or --sandbox',
        ),
      );
      expect(out, isEmpty);
    });

    test('--concurrency auto is accepted by a dry census, exiting 0', () async {
      final (code, out, err) = await runInFixture([
        '--dry',
        '--concurrency',
        'auto',
        _gateXml,
      ]);
      expect(code, 0, reason: 'stderr: $err');
    });
  });

  group('run path: exit 0 census, exit 1 failing gate, -b/-r interaction', () {
    test('--dry completes a census and exits 0', () async {
      final (code, out, err) = await runInFixture([
        '--dry',
        '--allow-local-full',
        _gateXml,
      ]);
      expect(code, 0, reason: 'stderr: $err');
    });

    test('a surviving mutant exits 1 with --max-survivors 1', () async {
      final (code, out, err) = await runInFixture([
        '--allow-local-full',
        '--max-survivors',
        '1',
        _gateXml,
      ]);
      expect(code, 1, reason: 'stdout: $out\nstderr: $err');
    });

    test('-r disables the builtin rules until -b re-adds them', () async {
      // Builtin off (no -b): the only rule matches nothing -> 0 mutants ->
      // the gate passes vacuously -> exit 0.
      final withoutBuiltin = await runInFixture([
        '--allow-local-full',
        '-r',
        _customRules,
        _gateXml,
      ]);
      expect(
        withoutBuiltin.$1,
        0,
        reason: 'stdout: ${withoutBuiltin.$2}\nstderr: ${withoutBuiltin.$3}',
      );
      // Builtin on (-b): the builtin rules mutate the target, the command
      // never reads it -> the first mutant survives -> exit 1.
      final withBuiltin = await runInFixture([
        '--allow-local-full',
        '-r',
        _customRules,
        '-b',
        '--max-survivors',
        '1',
        _gateXml,
      ]);
      expect(
        withBuiltin.$1,
        1,
        reason: 'stdout: ${withBuiltin.$2}\nstderr: ${withBuiltin.$3}',
      );
    });
  });

  group('local scope refusal exits 2 before running anything', () {
    test('a blank --changed-since Git ref exits 2', () async {
      final (code, out, err) = await runInFixture([
        '--changed-since',
        ' ',
        _gateXml,
      ]);
      expect(code, 2);
      expect(err, contains('valid, non-option Git ref'));
      expect(out, isEmpty);
    });

    test('an unprovable --changed-since ref exits 2', () async {
      final (code, out, err) = await runInFixture([
        '--changed-since',
        'refs/heads/does-not-exist',
        _gateXml,
      ]);
      expect(code, 2);
      expect(err, contains('Cannot prove the changed scope'));
      expect(out, isEmpty);
    });
  });
}
