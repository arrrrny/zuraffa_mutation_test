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
    'U105: a command without a timeout is bounded by the default and the '
    'sweep completes instead of waiting forever',
    () async {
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
      File(p.join(dir.path, 'pubspec.yaml'))
          .writeAsStringSync('name: fixture\n');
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
    },
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 120)),
  );

  test(
    'U142: a per-command timeout kills the child and its grandchild even '
    'when ps hangs, via the process group (issue #142)',
    () async {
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
    },
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 300)),
  );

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
    skip: _posixOnly,
    timeout: const Timeout(Duration(seconds: 300)),
  );
}
