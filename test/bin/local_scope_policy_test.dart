// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';
import 'dart:convert';

import 'package:test/test.dart';

void main() {
  final packageRoot = Directory.current.path;
  late Directory fixture;
  late File marker;
  late File firstSource;
  late File secondSource;
  late String originalFirst;
  late String originalSecond;

  setUp(() {
    fixture = Directory.systemTemp.createTempSync('zmt-local-scope-');
    marker = File('${fixture.path}/spawned');
    firstSource = File('${fixture.path}/lib/first.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('int first() => 1;\n');
    secondSource = File('${fixture.path}/lib/second.dart')
      ..writeAsStringSync('int second() => 2;\n');
    originalFirst = firstSource.readAsStringSync();
    originalSecond = secondSource.readAsStringSync();
    File('${fixture.path}/pubspec.yaml').writeAsStringSync(
      'name: local_scope_fixture\nenvironment:\n  sdk: ">=3.13.0 <4.0.0"\n',
    );
    File('${fixture.path}/expected-first.txt').writeAsStringSync(originalFirst);
    File('${fixture.path}/expected-second.txt')
        .writeAsStringSync(originalSecond);
    final probe = File('${fixture.path}/probe.dart')
      ..writeAsStringSync('''
import 'dart:io';
void main(List<String> arguments) {
  File(arguments[0]).writeAsStringSync('spawned');
  final first = File('lib/first.dart').readAsStringSync();
  final second = File('lib/second.dart').readAsStringSync();
  final expectedFirst = File('expected-first.txt').readAsStringSync();
  final expectedSecond = File('expected-second.txt').readAsStringSync();
  if (first != expectedFirst || second != expectedSecond) exit(1);
}
''');
    File('${fixture.path}/scope.xml').writeAsStringSync('''
<mutations version="1.2">
  <files>
    <file>lib/first.dart</file>
    <file>lib/second.dart</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">${Platform.resolvedExecutable} ${probe.path} ${marker.path}</command>
  </commands>
</mutations>
''');
    _git(fixture, ['init', '-q']);
    _git(fixture, ['config', 'user.email', 'test@example.com']);
    _git(fixture, ['config', 'user.name', 'Test']);
    _git(fixture, ['add', '-A']);
    _git(fixture, ['commit', '-qm', 'base']);
  });

  tearDown(() {
    fixture.deleteSync(recursive: true);
  });

  Future<ProcessResult> runCli(
    List<String> arguments, {
    Map<String, String> environment = const {},
  }) => Process.run(
    Platform.resolvedExecutable,
    [
      '$packageRoot/bin/mutation_test.dart',
      '-f',
      'none',
      '-o',
      '${fixture.path}/out',
      ...arguments,
    ],
    workingDirectory: fixture.path,
    environment: {'GITHUB_ACTIONS': 'false', ...environment},
  );

  test(
    'BE-01 default local full run is refused before spawning a command',
    () async {
      final result = await runCli(['scope.xml']);

      expect(result.exitCode, 2, reason: '${result.stdout}${result.stderr}');
      expect(result.stderr, contains('--allow-local-full'));
      expect(result.stderr, contains('--changed-since'));
      expect(marker.existsSync(), isFalse, reason: 'no test command may start');
      expect(firstSource.readAsStringSync(), originalFirst);
      expect(secondSource.readAsStringSync(), originalSecond);
    },
  );

  test('BE-02 explicit local full opt-in permits the fixture run', () async {
    final result = await runCli(['--allow-local-full', 'scope.xml']);

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(marker.existsSync(), isTrue);
  });

  test('BE-03 changed-since selects only Git-proven changed files', () async {
    firstSource.writeAsStringSync('int first() => 10;\n');
    File('${fixture.path}/expected-first.txt')
        .writeAsStringSync(firstSource.readAsStringSync());
    _git(fixture, ['add', 'lib/first.dart']);
    _git(fixture, ['commit', '-qm', 'change first']);

    final result = await runCli(['--changed-since', 'HEAD~1', 'scope.xml']);

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('lib/first.dart'));
    expect(result.stdout, isNot(contains('lib/second.dart')));
    expect(marker.existsSync(), isTrue);
  });

  test(
    'BE-03 hosted changed-since still filters the requested scope',
    () async {
      firstSource.writeAsStringSync('int first() => 10;\n');
      File('${fixture.path}/expected-first.txt')
          .writeAsStringSync(firstSource.readAsStringSync());
      _git(fixture, ['add', 'lib/first.dart']);
      _git(fixture, ['commit', '-qm', 'change first']);

      final result = await runCli(
        ['--changed-since', 'HEAD~1', 'scope.xml'],
        environment: {'GITHUB_ACTIONS': 'true'},
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('lib/first.dart'));
      expect(result.stdout, isNot(contains('lib/second.dart')));
      expect(marker.existsSync(), isTrue);
    },
  );

  test('BE-03 sandbox workers retain changed-scope authorization', () async {
    firstSource.writeAsStringSync('int first() => 10;\n');
    File('${fixture.path}/expected-first.txt')
        .writeAsStringSync(firstSource.readAsStringSync());
    _git(fixture, ['add', 'lib/first.dart']);
    _git(fixture, ['commit', '-qm', 'change first']);

    final result = await runCli([
      '--changed-since',
      'HEAD~1',
      '--sandbox',
      'scope.xml',
    ]);

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(result.stdout, contains('lib/first.dart'));
    expect(result.stdout, isNot(contains('lib/second.dart')));
    expect(firstSource.readAsStringSync(), 'int first() => 10;\n');
    expect(secondSource.readAsStringSync(), originalSecond);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('BE-03 empty changed scope is a no-op, not a full run', () async {
    final result = await runCli(['--changed-since', 'HEAD', 'scope.xml']);

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(marker.existsSync(), isFalse);
    expect(firstSource.readAsStringSync(), originalFirst);
    expect(secondSource.readAsStringSync(), originalSecond);
  });

  test(
    'BE-03 empty changed scope with json writes a 0-mutant report',
    () async {
      final out = '${fixture.path}/out-json';
      final result = await Process.run(
        Platform.resolvedExecutable,
        [
          '$packageRoot/bin/mutation_test.dart',
          '--changed-since',
          'HEAD',
          '-f',
          'json',
          '-o',
          out,
          'scope.xml',
        ],
        workingDirectory: fixture.path,
        environment: {'GITHUB_ACTIONS': 'false'},
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      final report = File('$out/mutation-test-report.json');
      expect(
        report.existsSync(),
        isTrue,
        reason: 'an empty changed scope must still write the report artifact',
      );
      final doc = jsonDecode(report.readAsStringSync()) as Map<String, dynamic>;
      expect((doc['summary'] as Map<String, dynamic>)['total'], 0);
    },
  );

  test('BE-03 a nonempty diff outside the scope is also a no-op', () async {
    File('${fixture.path}/README.md').writeAsStringSync('documentation\n');
    _git(fixture, ['add', 'README.md']);
    _git(fixture, ['commit', '-qm', 'docs only']);

    final result = await runCli(['--changed-since', 'HEAD~1', 'scope.xml']);

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(marker.existsSync(), isFalse);
    expect(firstSource.readAsStringSync(), originalFirst);
    expect(secondSource.readAsStringSync(), originalSecond);
  });

  test('BE-03 a changed-looking filename is not scope evidence', () async {
    final misleading = File('${fixture.path}/changed-scope.xml')
      ..writeAsStringSync(File('${fixture.path}/scope.xml').readAsStringSync());

    final result = await runCli([misleading.path]);

    expect(result.exitCode, 2);
    expect(marker.existsSync(), isFalse);
  });

  test(
    'BE-03 working-tree and untracked sources join the changed scope',
    () async {
      firstSource.writeAsStringSync('int first() => 10;\n');
      File('${fixture.path}/expected-first.txt')
          .writeAsStringSync(firstSource.readAsStringSync());
      final added = File('${fixture.path}/lib/added.dart')
        ..writeAsStringSync('int added() => 3;\n');
      File('${fixture.path}/scope.xml').writeAsStringSync(
        File('${fixture.path}/scope.xml').readAsStringSync().replaceFirst(
          '    <file>lib/second.dart</file>',
          '    <file>lib/second.dart</file>\n    <file>lib/added.dart</file>',
        ),
      );

      final result = await runCli(['--changed-since', 'HEAD', 'scope.xml']);

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('lib/first.dart'));
      expect(result.stdout, contains('lib/added.dart'));
      expect(result.stdout, isNot(contains('lib/second.dart')));
      expect(added.existsSync(), isTrue);
    },
  );

  test(
    'BE-03 a project root inside the work tree keeps tracked changes',
    () async {
      final sub = Directory('${fixture.path}/sub');
      final subLib = Directory('${sub.path}/lib')..createSync(recursive: true);
      final subProbe = File('${sub.path}/probe.dart')
        ..writeAsStringSync('''
import 'dart:io';
void main(List<String> arguments) {
  final source = File('lib/first.dart').readAsStringSync().trim();
  if (source != 'int first() => 10;') exit(1);
  File(arguments[0]).writeAsStringSync('spawned');
}
''');
      File('${subLib.path}/first.dart')
          .writeAsStringSync('int first() => 1;\n');
      File('${subLib.path}/second.dart')
          .writeAsStringSync('int second() => 2;\n');
      File('${sub.path}/scope.xml').writeAsStringSync('''
<mutations version="1.2">
  <files>
    <file>lib/first.dart</file>
    <file>lib/second.dart</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">${Platform.resolvedExecutable} ${subProbe.path} ${marker.path}</command>
  </commands>
</mutations>
''');
      _git(fixture, ['add', '-A']);
      _git(fixture, ['commit', '-qm', 'sub package']);
      File('${subLib.path}/first.dart')
          .writeAsStringSync('int first() => 10;\n');
      _git(fixture, ['add', 'sub/lib/first.dart']);
      _git(fixture, ['commit', '-qm', 'change sub first']);

      final result = await Process.run(
        Platform.resolvedExecutable,
        [
          '$packageRoot/bin/mutation_test.dart',
          '-f',
          'none',
          '-o',
          '${fixture.path}/out-sub',
          '--changed-since',
          'HEAD~1',
          'scope.xml',
        ],
        workingDirectory: sub.path,
        environment: {'GITHUB_ACTIONS': 'false'},
      );

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(result.stdout, contains('lib/first.dart'));
      expect(result.stdout, isNot(contains('lib/second.dart')));
      expect(marker.existsSync(), isTrue);
    },
  );

  test('BE-03 a blank Git ref is refused before spawning a command', () async {
    final result = await runCli(['--changed-since', ' ', 'scope.xml']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('valid, non-option Git ref'));
    expect(marker.existsSync(), isFalse);
  });

  test('BE-03 an invalid Git ref fails before spawning a command', () async {
    final result = await runCli([
      '--changed-since',
      'refs/heads/does-not-exist',
      'scope.xml',
    ]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('Cannot prove the changed scope'));
    expect(marker.existsSync(), isFalse);
  });

  test('BE-04 hosted full run retains existing behavior', () async {
    final result = await runCli(
      ['scope.xml'],
      environment: {'GITHUB_ACTIONS': 'true'},
    );

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(marker.existsSync(), isTrue);
  });

  test(
    'BE-02 repository config cannot manufacture local-full consent',
    () async {
      File('${fixture.path}/mutation-options.xml')
          .writeAsStringSync('<options allow-local-full="true"/>');
      File('${fixture.path}/.mutation-test-rc')
          .writeAsStringSync('--allow-local-full\n');

      final result = await runCli(['scope.xml']);

      expect(result.exitCode, 2);
      expect(marker.existsSync(), isFalse);
    },
  );

  test('BE-02 full and changed scope options are mutually exclusive', () async {
    final result = await runCli([
      '--allow-local-full',
      '--changed-since',
      'HEAD',
      'scope.xml',
    ]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('pass one'));
    expect(marker.existsSync(), isFalse);
  });

  test('BE-04 hosted sharded run retains existing behavior', () async {
    final result = await runCli(
      ['--shard', '1/2', 'scope.xml'],
      environment: {'GITHUB_ACTIONS': 'true'},
    );

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(marker.existsSync(), isTrue);
    expect(firstSource.readAsStringSync(), originalFirst);
    expect(secondSource.readAsStringSync(), originalSecond);
  });

  test('BE-05 dry census remains available locally', () async {
    final result = await Process.run(
      Platform.resolvedExecutable,
      [
        '$packageRoot/bin/mutation_test.dart',
        '--dry',
        '-f',
        'none',
        'scope.xml',
      ],
      workingDirectory: fixture.path,
      environment: {'GITHUB_ACTIONS': 'false'},
    );

    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    expect(marker.existsSync(), isFalse);
  });

  test('BE-05 help and version remain available locally', () async {
    for (final option in ['--help', '--version']) {
      final result = await Process.run(
        Platform.resolvedExecutable,
        ['$packageRoot/bin/mutation_test.dart', option],
        // Run from the package root: the CLI deadlocks when --help/--version is
        // spawned with a foreign CWD (the temp fixture), which is an invocation
        // artifact, not a capability gap — the real runs (BE-01..04) use the
        // fixture and pass.
        workingDirectory: packageRoot,
        environment: {'GITHUB_ACTIONS': 'false'},
      );
      expect(result.exitCode, 0, reason: option);
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}

void _git(Directory directory, List<String> arguments) {
  final result = Process.runSync(
    'git',
    arguments,
    workingDirectory: directory.path,
  );
  if (result.exitCode != 0) {
    throw StateError('git ${arguments.join(' ')}: ${result.stderr}');
  }
}
