// Regression test for issue #99: a test command that hits its per-command
// timeout must never freeze the mutation sweep, and the killed process tree
// must be reaped even when it resists SIGTERM.
//
// Faithful to the report: a mutant introduces a hang, the test command runs
// past its timeout, the engine kills the tree and must continue with the next
// mutant instead of freezing at 0 CPU with the counter stuck.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

// WORKAROUND(windows-ci-regression): https://github.com/arrrrny/zuraffa_mutation_test/issues/229 — .workarounds/windows-ci-regression/workaround.md
final _posixOnly = Platform.isWindows ? 'POSIX-only process test' : null;

const _source = '''
String alpha() => 'one';
String beta() => 'two';
String gamma() => 'three';
''';

// $1 = mode ("always" hangs; "watch" hangs only when the cwd lib/a.dart
// contains a mutant marker - mutation-induced hang). $2 = pid dir.
// The hung process ignores SIGTERM so the tree killer must escalate to
// SIGKILL, exactly like the reported dart_web_scraper freeze.
const _hangScript = r'''#!/bin/sh
MODE="$1"
PIDDIR="$2"
if [ "$MODE" = "watch" ]; then
  if ! grep -qE 'uno|dos|tres' lib/a.dart; then
    exit 0
  fi
fi
trap "" TERM
echo $$ > "$PIDDIR/sh.pid"
sleep 300 &
echo $! > "$PIDDIR/sleep.pid"
wait
''';
const _configTemplate = r'''<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.0">
  <files>
    <file>${PROJECT}/lib/a.dart</file>
  </files>
  <commands>
    <command group="test" expected="0" working-directory="." timeout="2">sh ${PROJECT}/hang.sh watch ${PROJECT}/pids</command>
  </commands>
  <rules>
    <literal text="one"><mutation text="uno"/></literal>
    <literal text="two"><mutation text="dos"/></literal>
    <literal text="three"><mutation text="tres"/></literal>
  </rules>
</mutations>
''';
bool _alive(String pidFile) {
  final pid = int.tryParse(File(pidFile).readAsStringSync().trim());
  if (pid == null) {
    return false;
  }
  return Process.runSync('ps', ['-p', '$pid']).exitCode == 0;
}

void main() {
  late Directory project;
  late String hangScript;

  Future<void> killLeftovers() async {
    for (final dir in [project.path, p.join(project.path, 'pids')]) {
      for (final suffix in ['sh.pid', 'sleep.pid']) {
        final pidFile = p.join(dir, suffix);
        if (File(pidFile).existsSync()) {
          final pid = int.tryParse(File(pidFile).readAsStringSync().trim());
          if (pid != null) {
            Process.runSync('kill', ['-KILL', '$pid']);
          }
        }
      }
    }
  }

  setUp(() {
    project = Directory.systemTemp.createTempSync('zmt_issue99_');
    hangScript = p.join(project.path, 'hang.sh');
    Directory(p.join(project.path, 'lib')).createSync(recursive: true);
    Directory(p.join(project.path, 'pids')).createSync();
    File(p.join(project.path, 'lib', 'a.dart')).writeAsStringSync(_source);
    File(hangScript).writeAsStringSync(_hangScript);
    File(p.join(project.path, 'config.xml')).writeAsStringSync(
      _configTemplate.replaceAll(r'${PROJECT}', project.path),
    );
    File(p.join(project.path, 'pubspec.yaml'))
        .writeAsStringSync('name: fixture\n');
    Directory(p.join(project.path, '.dart_tool')).createSync();
    File(p.join(project.path, '.dart_tool', 'package_config.json'))
        .writeAsStringSync(
          '{"configVersion":2,"packages":[{"name":"fixture","rootUri":"../",'
          '"packageUri":"lib/","languageVersion":"3.0"}]}',
        );
  });

  tearDown(() async {
    await killLeftovers();
    if (project.existsSync()) {
      project.deleteSync(recursive: true);
    }
  });
  test(
    'U99b: a SIGTERM-resisting command that times out returns Timeout and reaps the tree',
    () async {
      final system = SystemInteractions(false, false);
      final config = Configuration(system, false);
      final cmd = Command('hang', 'sh', [hangScript, 'always', project.path]);
      cmd.timeout = const Duration(seconds: 2);
      config.commands.add(cmd);
      final stopwatch = Stopwatch()..start();
      final report = await (TestRunner()..allowLocalFull = true).run(
        config,
        system,
        outputOnFailure: false,
      );
      stopwatch.stop();
      expect(report.result, TestResult.Timeout);
      expect(
        stopwatch.elapsed,
        lessThan(const Duration(seconds: 30)),
        reason:
            'the timeout path must return within a bound instead of hanging',
      );
      expect(
        _alive(p.join(project.path, 'sh.pid')),
        isFalse,
        reason: 'the SIGTERM-resisting direct child must be killed',
      );
      expect(
        _alive(p.join(project.path, 'sleep.pid')),
        isFalse,
        reason: 'the descendant must be killed too',
      );
    },
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test(
    'U99i: a null survivors read on the first check escalates to SIGKILL '
    'instead of leaking the tree',
    () async {
      final dir = Directory.systemTemp.createTempSync('zmt_issue99i_');
      addTearDown(() {
        // Clean up a wedged (unfixed) run's leftovers.
        Process.runSync('pkill', ['-f', p.join(dir.path, 'hang.sh')]);
        Process.runSync('pkill', ['-f', p.join(dir.path, 'driver99i.dart')]);
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      final fakeBin = p.join(dir.path, 'fakebin');
      Directory(fakeBin).createSync();
      // The snapshot read (`-o pid=,ppid=,lstart=`) works; the identities read
      // (`-o pid=,lstart=`) fails immediately after it — the exact window the
      // review finding describes: the tree is SIGTERM'd but the escalation
      // never runs and the survivors leak.
      final realPs = Process.runSync('which', ['ps']).stdout.trim();
      File(p.join(fakeBin, 'ps')).writeAsStringSync(
        '#!/bin/sh\n'
        'for arg in "\$@"; do\n'
        '  case "\$arg" in\n'
        '    *ppid=*) exec $realPs "\$@" ;;\n'
        '  esac\n'
        'done\n'
        'exit 1\n',
      );
      Process.runSync('chmod', ['+x', p.join(fakeBin, 'ps')]);
      final driver = r"""
import 'dart:io';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';

void main() async {
  final dir = Directory.systemTemp.createTempSync('zmt99i_');
  final script = '${dir.path}/hang.sh';
  File(script).writeAsStringSync(r'''#!/bin/sh
trap "" TERM
echo $$ > "$1/sh.pid"
sleep 300 &
echo $! > "$1/sleep.pid"
wait
''');
  Process.runSync('chmod', ['+x', script]);
  final target = await Process.start('sh', [script, dir.path]);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final system = SystemInteractions(false, false);
  await system.killProcessTree(target.pid);
  await Future<void>.delayed(const Duration(seconds: 1));
  final alive = Process.runSync('kill', ['-0', '${target.pid}']).exitCode == 0;
  print(alive ? 'STILL_ALIVE' : 'DONE_KILLED');
  exit(alive ? 1 : 0);
}
""";
      final driverPath = p.join(dir.path, 'driver99i.dart');
      File(driverPath).writeAsStringSync(driver);
      final pkgConfig = p.join(
        Directory.current.path,
        '.dart_tool',
        'package_config.json',
      );
      // The subprocess gets the fake ps first on PATH and runs the real kill
      // path against it: the snapshot succeeds, the identities read fails, so
      // the first survivors read returns null. The fixed kill path must
      // SIGKILL the known targets then; unfixed code leaks the tree.
      final proc = await Process.start('bash', [
        '-c',
        'PATH=$fakeBin:\$PATH dart --packages=$pkgConfig run "$driverPath"',
      ]);
      final outBytes = <int>[];
      proc.stdout.listen((d) => outBytes.addAll(d));
      proc.stderr.listen((d) => outBytes.addAll(d));
      final completed = await proc.exitCode.timeout(
        const Duration(seconds: 20),
        onTimeout: () {
          proc.kill();
          return -1;
        },
      );
      expect(
        completed,
        0,
        reason:
            'killProcessTree must escalate to SIGKILL when the first '
            'survivors read returns null; without the fix the '
            'SIGTERM-resisting tree leaks',
      );
      expect(
        String.fromCharCodes(outBytes),
        contains('DONE_KILLED'),
        reason: 'the killed tree must actually die',
      );
    },
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test(
    'U99j: a hung ps under an active memory watchdog does not freeze the run',
    () async {
      final dir = Directory.systemTemp.createTempSync('zmt_issue117_');
      addTearDown(() {
        Process.runSync('pkill', ['-f', p.join(dir.path, 'fakebin')]);
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      final fakeBin = p.join(dir.path, 'fakebin');
      Directory(fakeBin).createSync();
      // Every ps call hangs (the frozen CI process-table read): the memory
      // watchdog must read the table asynchronously, timing out in 3s without
      // blocking the isolate. Unfixed code freezes in the synchronous ps read
      // and the run never finishes inside the bound.
      File(p.join(fakeBin, 'ps'))
          .writeAsStringSync('#!/bin/sh\nexec sleep 20\n');
      Process.runSync('chmod', ['+x', p.join(fakeBin, 'ps')]);
      final driver = r'''
import 'dart:async';
import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

void main() async {
  stdout.writeln('D: before run');
  final system = SystemInteractions(false, false);
  final config = Configuration(system, false);
  final cmd = Command('hang', 'sh', ['-c', 'sleep 6']);
  cmd.timeout = const Duration(seconds: 12);
  cmd.maxMemoryMb = 100000; // watchdog active; the cap never exceeds
  config.commands.add(cmd);
  final stopwatch = Stopwatch()..start();
  final timer = Timer(const Duration(seconds: 12), () {
    stdout.writeln('DRIVER_HANG: run() did not return in 12s');
    exit(3);
  });
  final report = await (TestRunner()..allowLocalFull = true).run(
    config,
    system,
    outputOnFailure: false,
  );
  timer.cancel();
  stopwatch.stop();
  stdout.writeln('E: after run RESULT=${report.result} ELAPSED=${stopwatch.elapsed.inSeconds}s');
  final ok = report.result != TestResult.Timeout &&
      stopwatch.elapsed < const Duration(seconds: 15);
  // Let a watchdog read dispatched before the run ended time out and get
  // killed, so the fake ps does not outlive the driver.
  await Future<void>.delayed(const Duration(seconds: 4));
  exit(ok ? 0 : 1);
}
''';
      final driverPath = p.join(dir.path, 'driver117.dart');
      File(driverPath).writeAsStringSync(driver);
      final pkgConfig = p.join(
        Directory.current.path,
        '.dart_tool',
        'package_config.json',
      );
      // Compile the driver to a fresh exe first: `dart run` can reuse a
      // package kernel compiled before the fix, which would silently run the
      // old synchronous watchdog and make this test lie. The exe embeds the
      // current sources. The driver gets the hung ps first on PATH and runs
      // the real TestRunner against it; the fixed watchdog finishes in ~6s,
      // unfixed code freezes in the synchronous ps read and never finishes.
      final exePath = '$driverPath.exe';
      final build = await Process.run('dart', [
        'compile',
        'exe',
        driverPath,
        '--packages=$pkgConfig',
        '-o',
        exePath,
      ]);
      expect(
        build.exitCode,
        0,
        reason: 'driver build failed: ${build.stdout} ${build.stderr}',
      );
      final proc = await Process.start('bash', [
        '-c',
        'PATH=$fakeBin:\$PATH "$exePath"',
      ]);
      final outBytes = <int>[];
      proc.stdout.listen((d) => outBytes.addAll(d));
      proc.stderr.listen((d) => outBytes.addAll(d));
      final completed = await proc.exitCode.timeout(
        const Duration(seconds: 25),
        onTimeout: () {
          proc.kill();
          return -1;
        },
      );
      expect(
        completed,
        0,
        reason:
            'the memory watchdog must not block on a hung ps; unfixed code '
            'freezes the isolate in the synchronous ps read\n'
            'driver output: ${String.fromCharCodes(outBytes)}',
      );
      expect(
        String.fromCharCodes(outBytes),
        contains('ELAPSED='),
        reason: 'the driver must report its elapsed time',
      );
    },
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
