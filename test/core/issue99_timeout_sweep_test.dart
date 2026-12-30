// Regression test for issue #99: a test command that hits its per-command
// timeout must never freeze the mutation sweep, and the killed process tree
// must be reaped even when it resists SIGTERM.
//
// Faithful to the report: a mutant introduces a hang, the test command runs
// past its timeout, the engine kills the tree and must continue with the next
// mutant instead of freezing at 0 CPU with the counter stuck.
import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

const _source = '''
String alpha() => 'one';
String beta() => 'two';
String gamma() => 'three';
''';

// $1 = mode ("always" hangs; "watch" hangs only when the cwd lib/a.dart
// contains a mutant marker - mutation-induced hang). $2 = pid dir.
// The hung process ignores SIGTERM so the tree killer must escalate to
// SIGKILL, exactly like the reported dart_web_scraper freeze.
final _posixOnly = Platform.isWindows ? 'POSIX-only process test' : null;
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

/// POSIX-only process tests: they spawn `sh`/`setsid` scripts and inspect the
/// tree with `ps`/`pgrep`/`pkill`/`kill -0`, which do not exist on Windows.
/// Skipped there per the repo's existing `_posixOnly` convention.
final _posixOnly = Platform.isWindows ? 'POSIX-only process test' : null;

bool _alive(String pidFile) {
  final pid = int.tryParse(File(pidFile).readAsStringSync().trim());
  if (pid == null) {
    return false;
  }
  return Process.runSync('ps', ['-p', '$pid']).exitCode == 0;
}

/// Runs a POSIX process-integration test: skipped on Windows (no `sh`/`ps`/
/// `kill`/`pgrep`/`pkill`), with the repo's standard reason; run elsewhere.
/// Mirrors `test` but always carries the POSIX skip so the skip can't be
/// dropped when a test is extended.
void posixTest(
  String description,
  FutureOr<dynamic> Function() body, {
  Timeout? timeout,
}) => test(description, body, timeout: timeout, skip: _posixOnly);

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

  posixTest('U99: a mutant-induced timeout does not freeze the sweep and reaps the tree', () async {
    final mutations = MutationTest(
      [p.join(project.path, 'config.xml')],
      p.join(project.path, 'out'),
      false,
      false,
      ReportFormat.ALL,
      ruleFiles: [],
      builtinRules: false,
      quiet: true,
      allowLocalFull: true,
      concurrency: 2,
      projectRoot: project.path,
      sandboxBasePath: p.join(project.path, 'sandbox'),
      useCopyOnWrite: true,
    );
    final stopwatch = Stopwatch()..start();
    await mutations.runMutationTest();
    stopwatch.stop();
    // The sweep must complete instead of freezing on the first timeout.
    expect(
      stopwatch.elapsed,
      lessThan(const Duration(seconds: 120)),
      reason: 'the sweep must finish after a timeout instead of freezing',
    );
    // The killed trees must be reaped: nothing from the hang script survived.
    final survivors =
        Process.runSync('pgrep', ['-f', hangScript]).exitCode == 0;
    expect(
      survivors,
      isFalse,
      reason: 'the killed process trees must not survive the timeout',
    );
  }, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 180)));

  posixTest(
    'U99c: an escaped stdout holder under a timeout does not freeze the drain',
    () async {
      final system = SystemInteractions(false, false);
      final dir = Directory.systemTemp.createTempSync('zmt_issue99c_');
      // The script spawns a detached holder that reparents to init (escaping
      // the process tree) but inherits the engine's stdout pipe and loops
      // forever, while the direct child stays alive until the timeout kills
      // it. If the drain grace did not cap the pipe, the sweep would freeze
      // here with 0 CPU.
      final hold = p.join(dir.path, 'hold.sh');
      File(hold).writeAsStringSync(r'''#!/bin/sh
( setsid bash -c 'trap "" TERM; while :; do sleep 1; done # zmt99c' >&1 2>&1 & )
sleep 300
''');
      addTearDown(() {
        Process.runSync('pkill', ['-f', 'zmt99c']);
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      final config = Configuration(system, false);
      final cmd = Command('hold', 'sh', [hold]);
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
            'the drain must be bounded by the grace, not blocked by the '
            'escaped holder',
      );
    },
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 60)),
  );

  posixTest(
    'U99d: the serial (non-parallel) sweep completes after a timeout',
    () async {
      final mutations = MutationTest(
        [p.join(project.path, 'config.xml')],
        p.join(project.path, 'out'),
        false,
        false,
        ReportFormat.ALL,
        ruleFiles: [],
        builtinRules: false,
        quiet: true,
        allowLocalFull: true,
        concurrency: 1,
        projectRoot: project.path,
        useCopyOnWrite: false,
      );
      final stopwatch = Stopwatch()..start();
      await mutations.runMutationTest();
      stopwatch.stop();
      expect(
        stopwatch.elapsed,
        lessThan(const Duration(seconds: 120)),
        reason:
            'the serial sweep must finish after a timeout instead of freezing',
      );
      expect(
        Process.runSync('pgrep', ['-f', hangScript]).exitCode == 0,
        isFalse,
        reason: 'no killed tree may survive',
      );
    },
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 180)),
  );

  test(
    'U99e: a chatty command that hits its timeout drains and returns Timeout',
    () async {
      final system = SystemInteractions(false, false);
      final dir = Directory.systemTemp.createTempSync('zmt_issue99e_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final chatty = p.join(dir.path, 'chatty.sh');
      File(chatty).writeAsStringSync(r'''#!/bin/sh
yes | head -c 20000000
trap "" TERM
sleep 300
''');
      final config = Configuration(system, false);
      final cmd = Command('chatty', 'sh', [chatty]);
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
        reason: 'the drain under backpressure must be bounded, not freeze',
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  test(
    'U99f: the memory watchdog active during a timeout does not freeze',
    () async {
      final system = SystemInteractions(false, false);
      final config = Configuration(system, false);
      final cmd = Command('hang', 'sh', [hangScript, 'always', project.path]);
      cmd.timeout = const Duration(seconds: 2);
      cmd.maxMemoryMb = 100000; // timer active, but the cap never fires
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
        reason: 'the memory watchdog must not delay or block the timeout path',
      );
      expect(
        _alive(p.join(project.path, 'sh.pid')),
        isFalse,
        reason: 'the killed tree must be reaped',
      );
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );

  posixTest(
    'U99h: a hung process-table read does not freeze the tree kill',
    () async {
      final dir = Directory.systemTemp.createTempSync('zmt_issue99h_');
      addTearDown(() {
        // Clean up a fake ps/driver orphaned by a wedged (unfixed) run.
        Process.runSync('pkill', ['-f', p.join(dir.path, 'fakebin')]);
        Process.runSync('pkill', ['-f', p.join(dir.path, 'driver.dart')]);
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });
      final fakeBin = p.join(dir.path, 'fakebin');
      Directory(fakeBin).createSync();
      // A ps that hangs, simulating the frozen CI process-table read.
      File(p.join(fakeBin, 'ps')).writeAsStringSync('#!/bin/sh\nsleep 300\n');
      Process.runSync('chmod', ['+x', p.join(fakeBin, 'ps')]);
      final driver = r'''
import 'dart:io';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';

void main() async {
  final target = await Process.start('sleep', ['300']);
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final system = SystemInteractions(false, false);
  await system.killProcessTree(target.pid);
  await Future<void>.delayed(const Duration(seconds: 1));
  final alive = Process.runSync('kill', ['-0', '${target.pid}']).exitCode == 0;
  print(alive ? 'STILL_ALIVE' : 'DONE_KILLED');
  exit(alive ? 1 : 0);
}
''';
      final driverPath = p.join(dir.path, 'driver.dart');
      File(driverPath).writeAsStringSync(driver);
      final pkgConfig = p.join(
        Directory.current.path,
        '.dart_tool',
        'package_config.json',
      );
      // The subprocess gets the hung ps first on PATH and runs the real kill
      // path against it. The fixed kill path returns in ~3s (ps read timeout,
      // then kills the direct child); unfixed code blocks in the synchronous
      // ps read and never finishes within the bound.
      final proc = await Process.start('bash', [
        '-c',
        'PATH=$fakeBin:\$PATH dart --packages=$pkgConfig run "$driverPath"',
      ]);
      final outBytes = <int>[];
      proc.stdout.listen((d) => outBytes.addAll(d));
      proc.stderr.listen((d) => outBytes.addAll(d));
      final completed = await proc.exitCode.timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          proc.kill();
          return -1;
        },
      );
      expect(
        completed,
        0,
        reason:
            'killProcessTree must return and kill the target even when ps '
            'hangs; unfixed code freezes in the synchronous ps read',
      );
      expect(
        String.fromCharCodes(outBytes),
        contains('DONE_KILLED'),
        reason: 'the killed process must actually die',
      );
    },
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 40)),
  );

  posixTest('U99b: a SIGTERM-resisting command that times out returns Timeout and reaps the tree', () async {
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
      reason: 'the timeout path must return within a bound instead of hanging',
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
  }, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 60)));

  posixTest(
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

  posixTest('U105: a command without a timeout is bounded by the default and the '
      'sweep completes instead of waiting forever', () async {
    final dir = Directory.systemTemp.createTempSync('zmt_issue105_');
    addTearDown(() {
      Process.runSync('pkill', ['-f', p.join(dir.path, 'hang105.sh')]);
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    final hang = p.join(dir.path, 'hang105.sh');
    // Hangs only when the (absolute) source carries a mutant marker; the
    // baseline passes, mutants hang and must be killed by the default timeout.
    File(hang).writeAsStringSync(r'''#!/bin/sh
SRC="$2"
PIDDIR="$3"
if ! grep -qE 'uno|dos|tres' "$SRC"; then
  exit 0
fi
trap "" TERM
echo $$ > "$PIDDIR/sh.pid"
sleep 300 &
echo $! > "$PIDDIR/sleep.pid"
wait
''');
    Directory(p.join(dir.path, 'lib')).createSync(recursive: true);
    Directory(p.join(dir.path, 'pids')).createSync();
    File(p.join(dir.path, 'lib', 'a.dart')).writeAsStringSync(_source);
    // The hang command OMITS the per-command timeout; the root
    // default-timeout-seconds bounds it. Before the fix the command had no
    // effective timeout, so the first hanging mutant stalled the sweep
    // forever (unbounded 0-CPU stall, issue #105).
    File(p.join(dir.path, 'config.xml')).writeAsStringSync('''
<?xml version="1.0" encoding="UTF-8"?>
<mutations version="1.2" default-timeout-seconds="5">
  <files>
    <file>${p.join(dir.path, 'lib', 'a.dart')}</file>
  </files>
  <commands>
    <command group="test" expected-return="0" working-directory=".">sh $hang watch ${p.join(dir.path, 'lib', 'a.dart')} ${p.join(dir.path, 'pids')}</command>
  </commands>
  <rules>
    <literal text="one"><mutation text="uno"/></literal>
    <literal text="two"><mutation text="dos"/></literal>
    <literal text="three"><mutation text="tres"/></literal>
  </rules>
</mutations>
''');
    File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync('name: fixture\n');
    Directory(p.join(dir.path, '.dart_tool')).createSync();
    File(p.join(dir.path, '.dart_tool', 'package_config.json'))
        .writeAsStringSync(
          '{"configVersion":2,"packages":[{"name":"fixture","rootUri":"../",'
          '"packageUri":"lib/","languageVersion":"3.0"}]}',
        );

    final mutations = MutationTest(
      [p.join(dir.path, 'config.xml')],
      p.join(dir.path, 'out'),
      false,
      false,
      ReportFormat.ALL,
      ruleFiles: [],
      builtinRules: false,
      quiet: true,
      allowLocalFull: true,
      concurrency: 1,
      projectRoot: dir.path,
      useCopyOnWrite: false,
    );
    final stopwatch = Stopwatch()..start();
    await mutations.runMutationTest();
    stopwatch.stop();
    // The no-timeout command must be killed by the 5s default and the sweep
    // must complete; before the fix it waited forever and this test hung.
    expect(
      stopwatch.elapsed,
      lessThan(const Duration(seconds: 60)),
      reason:
          'a command without a timeout must be bounded by the default, not '
          'wait forever',
    );
    expect(
      Process.runSync('pgrep', ['-f', hang]).exitCode == 0,
      isFalse,
      reason: 'the killed tree must be reaped',
    );
}, skip: _posixOnly, timeout: const Timeout(Duration(seconds: 120)));

  test('U142: a per-command timeout kills the child and its grandchild even '
      'when ps hangs, via the process group (issue #142)', () async {
    final dir = Directory.systemTemp.createTempSync('zmt142_e2e_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final script = _hangTreeScript(dir);
    final fakeBin = _hangingPsBin();
    addTearDown(() => Directory(fakeBin).deleteSync(recursive: true));
    final driver = _testRunnerRunDriver();
    // The driver's PATH has the hanging ps first but the real PATH (with
    // setsid) after it, so the launcher still finds setsid and the pgid
    // path must kill the tree without consulting ps.
    final result = await _runTestRunnerDriver(
      driver,
      pathEnv: '$fakeBin:${Platform.environment['PATH']}',
      hangScript: script,
      timeout: const Duration(seconds: 240),
    );
    expect(
      result.code,
      0,
      reason:
          'the timeout kill must reap the child and grandchild with ps '
          'hung: ${result.output}',
    );
    expect(
      result.output,
      contains('shAlive=false'),
      reason: 'the direct child must be reaped',
    );
    expect(
      result.output,
      contains('sleepAlive=false'),
      reason: 'the grandchild must be reaped without needing ps',
    );
    // The driver exits non-zero if the run exceeded 120s or a pid survived,
    // so code==0 above already bounds the kill and proves both reaped.
  }, timeout: const Timeout(Duration(seconds: 300)));

  test(
    'U143: without setsid/perl the runner falls back to direct spawn and '
    'the ps-based kill, reaping the full tree (issue #142 acceptance 3)',
    () async {
      final dir = Directory.systemTemp.createTempSync('zmt142_fb_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final script = _hangTreeScript(dir);
      final restricted = _restrictedBinNoSessionLauncher();
      addTearDown(() => Directory(restricted).deleteSync(recursive: true));
      final driver = _testRunnerRunDriver();
      // PATH has no setsid/perl but a working ps: the launcher must fall
      // back to a direct spawn and the ps-based tree kill must still reap
      // the whole tree.
      final result = await _runTestRunnerDriver(
        driver,
        pathEnv: restricted,
        hangScript: script,
        timeout: const Duration(seconds: 240),
      );
      expect(
        result.code,
        0,
        reason: 'the ps fallback must reap the full tree: ${result.output}',
      );
      expect(
        result.output,
        contains('shAlive=false'),
        reason: 'the direct child must be reaped via the ps path',
      );
      expect(
        result.output,
        contains('sleepAlive=false'),
        reason: 'the grandchild must be reaped via the ps path',
      );
    },
    timeout: const Timeout(Duration(seconds: 300)),
  );
}

/// Writes a hang script that forks a `sleep 300` grandchild and ignores
/// SIGTERM, writing its pid and the grandchild's next to it; returns the
/// script path (the caller owns cleanup).
String _hangTreeScript(Directory dir) {
  final script = p.join(dir.path, 'hang.sh');
  File(script).writeAsStringSync(r'''#!/bin/sh
trap "" TERM
D=$(dirname "$0")
echo $$ > "$D/sh.pid"
sleep 300 &
echo $! > "$D/sleep.pid"
wait
''');
  Process.runSync('chmod', ['+x', script]);
  return script;
}

/// A directory whose `ps` hangs, so a ps-based kill stalls — the issue #142
/// condition the pgid path must survive.
String _hangingPsBin() {
  final bin = Directory.systemTemp.createTempSync('zmt142_bin_');
  File(p.join(bin.path, 'ps')).writeAsStringSync('#!/bin/sh\nsleep 300\n');
  Process.runSync('chmod', ['+x', p.join(bin.path, 'ps')]);
  return bin.path;
}

/// A PATH containing sh/sleep/ps/kill but deliberately NOT setsid/perl, so
/// the launcher probe falls back to a direct spawn (issue #142 acceptance 3).
String _restrictedBinNoSessionLauncher() {
  final bin = Directory.systemTemp.createTempSync('zmt142_nosession_');
  for (final name in ['sh', 'sleep', 'ps', 'kill', 'dirname', 'basename']) {
    final String real = (Process.runSync('which', [name]).stdout as String)
        .trim();
    if (real.isNotEmpty) {
      Process.runSync('ln', ['-s', real, p.join(bin.path, name)]);
    }
  }
  return bin.path;
}

/// A driver that runs TestRunner.run over the hang script (2s timeout) and
/// prints whether the child and grandchild survived and how long it took, exit
/// 0 only when both are dead and the run finished within 120s.
String _testRunnerRunDriver() {
  return r'''
import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/core/test_runner.dart';

void main() async {
  final script = Platform.environment['HANG_SCRIPT']!;
  final dir = p.dirname(script);
  final system = SystemInteractions(false, false);
  final config = Configuration(system, false);
  final cmd = Command('hang', 'sh', [script]);
  cmd.timeout = const Duration(seconds: 2);
  config.commands.add(cmd);
  final stopwatch = Stopwatch()..start();
  final report = await (TestRunner()..allowLocalFull = true).run(config, system);
  stopwatch.stop();
  bool alive(String f) {
    final pid = int.tryParse(File(f).readAsStringSync().trim()) ?? -1;
    return pid > 0 && Process.runSync('kill', ['-0', '$pid']).exitCode == 0;
  }
  final shAlive = alive(p.join(dir, 'sh.pid'));
  final sleepAlive = alive(p.join(dir, 'sleep.pid'));
  print('report=${report.result} elapsed=${stopwatch.elapsed.inSeconds}s '
      'shAlive=$shAlive sleepAlive=$sleepAlive');
  if (shAlive) {
    Process.runSync('kill', ['-KILL', File(p.join(dir, 'sh.pid')).readAsStringSync().trim()]);
  }
  if (sleepAlive) {
    Process.runSync('kill', ['-KILL', File(p.join(dir, 'sleep.pid')).readAsStringSync().trim()]);
  }
  exit((shAlive || sleepAlive || stopwatch.elapsed >= const Duration(seconds: 120)) ? 1 : 0);
}
''';
}

/// Runs [driver] with PATH replaced by [pathEnv] (so the launcher probe and
/// any ps-based kill see exactly that PATH) and HANG_SCRIPT set, returning
/// the exit code and output. The temp driver dir is cleaned up; the caller
/// owns [hangScript]'s directory.
Future<({int code, String output})> _runTestRunnerDriver(
  String driver, {
  required String pathEnv,
  required String hangScript,
  required Duration timeout,
}) async {
  final dir = Directory.systemTemp.createTempSync('zmt142_run_');
  final driverPath = p.join(dir.path, 'driver.dart');
  File(driverPath).writeAsStringSync(driver);
  final pkgConfig = p.join(
    Directory.current.path,
    '.dart_tool',
    'package_config.json',
  );
  final proc = await Process.start(
    Platform.resolvedExecutable,
    ['--packages=$pkgConfig', 'run', driverPath],
    environment: {
      ...Platform.environment,
      'PATH': pathEnv,
      'HANG_SCRIPT': hangScript,
    },
  );
  final out = <int>[];
  proc.stdout.listen((d) => out.addAll(d));
  proc.stderr.listen((d) => out.addAll(d));
  final code = await proc.exitCode.timeout(
    timeout,
    onTimeout: () {
      proc.kill();
      return -1;
    },
  );
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  return (code: code, output: String.fromCharCodes(out));
}
