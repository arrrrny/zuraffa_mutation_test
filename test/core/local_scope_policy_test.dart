// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:test/test.dart';

void main() {
  final packageRoot = Directory.current;
  late Directory fixture;
  late File marker;
  late File source;

  setUp(() {
    fixture = Directory.systemTemp.createTempSync('zmt-library-scope-');
    marker = File('${fixture.path}/spawned');
    source = File('${fixture.path}/lib/source.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('int source() => 1;\n');
    File('${fixture.path}/spawn.dart').writeAsStringSync('''
import 'dart:io';
void main(List<String> arguments) {
  File(arguments[0]).writeAsStringSync('spawned');
}
''');
    File('${fixture.path}/scope.xml').writeAsStringSync('''
<mutations version="1.2">
  <files><file>${source.path}</file></files>
  <commands>
    <command group="test" expected-return="0">${Platform.resolvedExecutable} ${fixture.path}/spawn.dart ${marker.path}</command>
  </commands>
</mutations>
''');
  });

  tearDown(() => fixture.deleteSync(recursive: true));

  Future<ProcessResult> runProbe(String mode) => Process.run(
    Platform.resolvedExecutable,
    [
      '${packageRoot.path}/test/fixtures/local_scope_policy_probe.dart',
      mode,
      fixture.path,
    ],
    workingDirectory: packageRoot.path,
    environment: {'GITHUB_ACTIONS': 'false'},
  );

  test(
    'direct TestRunner refuses local execution without explicit consent',
    () async {
      final result = await runProbe('runner-refused');

      expect(
        result.exitCode,
        isNot(0),
        reason: '${result.stdout}${result.stderr}',
      );
      expect(result.stderr, contains('--allow-local-full'));
      expect(marker.existsSync(), isFalse);
    },
  );

  test(
    'direct TestRunner explicit consent permits one local process',
    () async {
      final result = await runProbe('runner-allowed');

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(marker.existsSync(), isTrue);
    },
  );

  test(
    'configuration scope authorization reaches the process runner',
    () async {
      final result = await runProbe('runner-engine');

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(marker.existsSync(), isTrue);
    },
  );

  test('a locally constructed hosted decision cannot bypass refusal', () async {
    final result = await runProbe('runner-forged-hosted');

    expect(
      result.exitCode,
      isNot(0),
      reason: '${result.stdout}${result.stderr}',
    );
    expect(result.stderr, contains('--allow-local-full'));
    expect(marker.existsSync(), isFalse);
  });

  test(
    'direct MutationTest refuses a default local run before mutation',
    () async {
      final result = await runProbe('engine-refused');

      expect(
        result.exitCode,
        isNot(0),
        reason: '${result.stdout}${result.stderr}',
      );
      expect(result.stderr, contains('--allow-local-full'));
      expect(marker.existsSync(), isFalse);
      expect(source.readAsStringSync(), 'int source() => 1;\n');
    },
  );

  test(
    'direct MutationTest explicit consent permits a local fixture run',
    () async {
      final result = await runProbe('engine-allowed');

      expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
      expect(marker.existsSync(), isTrue);
      expect(source.readAsStringSync(), 'int source() => 1;\n');
    },
  );
}
