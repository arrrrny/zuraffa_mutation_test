// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

/// How the tests to run are selected for a mutation.
enum TestSelection {
  /// Run the configured command exactly as written.
  none,

  /// Run only the test files that transitively import the mutated file.
  imports,
}

/// What happens when no test file statically depends on a mutated file.
enum UntestedPolicy {
  /// Run the full, unmodified test command. Never silently passes a mutant.
  fullSuite,

  /// Do not run any test and report the mutant as not covered.
  skip,
}

/// Value-taking Dart/Flutter VM, test-runner and coverage options: the token
/// after such a flag is its value, not a test root or subcommand, unless the
/// value is inline (`=value`).
///
/// Shared by [Command._dartSubcommand] and `TestSelectionEngine._testArguments`
/// so the two scanners cannot drift. Boolean VM flags (`--observe`,
/// `--enable-vm-service`) are deliberately absent — they take no separate value
/// and must not swallow the next token.
const valueTakingDartOptions = <String>{
  // VM options
  '--packages',
  '--define',
  '-D',
  '--root-certs-file',
  '--root-certs-cache',
  '--verbosity',
  // test-runner options
  '-r',
  '--reporter',
  '-j',
  '--concurrency',
  '-n',
  '--name',
  '-N',
  '--plain-name',
  '-p',
  '--platform',
  '-t',
  '--tags',
  '-x',
  '--exclude-tags',
  '--timeout',
  '--test-randomize-ordering-seed',
  '--file-reporter',
  '--preset',
  '--shard-index',
  '--total-shards',
  '--coverage',
  '--dart-define',
  '--dart-define-from-file',
  '--flavor',
  '--target',
  // coverage options (previously missing from both lists)
  '--coverage-path',
  '--coverage-package',
};

/// A command to check if a mutation survives your tests.
///
/// The return value of the command is checked against the expectedReturnValue to determine success.
class Command {
  /// The placeholder in the command arguments that is replaced by the
  /// selected test files when test selection is active.
  static const testsPlaceholder = '{tests}';

  String group = '';
  String? directory;
  int expectedReturnValue = 0;
  Duration? timeout;

  /// Per command memory cap in megabytes.
  ///
  /// While the command runs, the combined resident memory of its whole
  /// process tree is sampled; exceeding the cap kills the tree. Null
  /// disables the cap. The sample reads the process table, so the cap is
  /// inert where `ps` is unavailable (Windows).
  int? maxMemoryMb;

  /// Per test wall clock limit.
  ///
  /// A single test that keeps running longer than this is killed together
  /// with its process tree. The limit is enforced by the parent process from
  /// the dart test json events, so a test isolate blocked in a synchronous
  /// loop cannot defeat it. Null disables the limit.
  Duration? testStallTimeout;

  /// Per command override of the test selection. When null, the global
  /// setting of the configuration is used.
  TestSelection? selectTests;

  /// Enables test level early termination for this command.
  ///
  /// If null, the global command line setting is used.
  bool? failFast;

  /// The reporter the test program is started with, e.g. "json".
  ///
  /// If null, the reporter is detected from the [arguments] or chosen
  /// automatically for dart and flutter test commands. A non json reporter
  /// disables the event monitor of the early termination, even when
  /// fail fast is enabled.
  String? reporter;

  /// The number of retries the test runner performs for a failed test.
  ///
  /// Mirrors the retry setting of the test runner (e.g. the retry option in
  /// dart_test.yaml). While retries are possible, the early termination
  /// ignores attempt level failures: a test reports its final result only
  /// after the last attempt.
  int retry = 0;

  final String original;
  final String command;
  final List<String> arguments;

  Command(this.original, this.command, List<String> arguments)
    : arguments = List.unmodifiable(arguments);

  /// Returns true if any argument contains the [testsPlaceholder].
  bool get hasTestsPlaceholder =>
      arguments.any((argument) => argument.contains(testsPlaceholder));

  /// Creates a copy of this command that runs with [arguments] instead.
  Command copyWithArguments(List<String> arguments) {
    final copy = Command(
      '$command ${arguments.join(' ')}'.trim(),
      command,
      arguments,
    );
    copy.group = group;
    copy.directory = directory;
    copy.expectedReturnValue = expectedReturnValue;
    copy.timeout = timeout;
    copy.maxMemoryMb = maxMemoryMb;
    copy.testStallTimeout = testStallTimeout;
    copy.selectTests = selectTests;
    copy.failFast = failFast;
    copy.reporter = reporter;
    copy.retry = retry;
    return copy;
  }

  /// Whether this command invokes the dart or flutter test runner.
  bool get runsDartOrFlutterTests {
    final executable = command.split(RegExp(r'[/\\]')).last;
    final name = executable.endsWith('.exe')
        ? executable.substring(0, executable.length - 4)
        : executable;
    return (name == 'dart' || name == 'flutter') &&
        _dartSubcommand(arguments) == 'test';
  }

  /// The first positional subcommand of a dart/flutter invocation, or null
  /// when there is none or scanning stopped at `--`.
  ///
  /// Value tokens of value-taking VM options are skipped so an option value is
  /// not mistaken for the subcommand, and scanning stops at `--`. Without
  /// this, `dart analyze test` and `dart run tool/x.dart test` would be
  /// mistaken for `dart test`, and the json reporter / fail-fast injected
  /// into them.
  String? _dartSubcommand(List<String> arguments) {
    for (var i = 0; i < arguments.length; i += 1) {
      final argument = arguments[i];
      if (argument == '--') {
        return null;
      }
      if (valueTakingDartOptions.contains(argument)) {
        if (!argument.contains('=')) {
          i += 1; // skip the separate value token
        }
        continue;
      }
      if (argument.startsWith('-')) {
        continue;
      }
      return argument;
    }
    return null;
  }

  /// The reporter configured in [arguments], if any.
  String? get reporterInArguments {
    for (var i = 0; i < arguments.length; ++i) {
      final arg = arguments[i];
      if ((arg == '--reporter' || arg == '-r') && i + 1 < arguments.length) {
        return arguments[i + 1];
      }
      if (arg.startsWith('--reporter=')) {
        return arg.substring('--reporter='.length);
      }
      if (arg.startsWith('-r=')) {
        return arg.substring(3);
      }
    }
    return null;
  }

  /// The effective fail fast setting, [global] is the command line default.
  bool resolvesFailFast(bool global) => failFast ?? global;

  /// The effective retry count, honoring an explicit `--no-retry`.
  int get resolvesRetry => arguments.contains('--no-retry') ? 0 : retry;

  /// Whether the json event monitor should watch this command.
  bool resolvesJsonMonitor(bool global) {
    if (arguments.contains('--no-fail-fast')) {
      return false;
    }
    if (reporter != null) {
      return reporter == 'json';
    }
    final configured = reporterInArguments;
    if (configured != null) {
      return configured == 'json';
    }
    return resolvesFailFast(global) && runsDartOrFlutterTests;
  }

  /// The arguments to start the process with.
  ///
  /// Adds --fail-fast and the json reporter for dart and flutter test
  /// commands when early termination is enabled and the flags are not
  /// present yet. With [earlyKill] false (the baseline run) no early
  /// termination flag is added, but the json reporter still streams when a
  /// [testStallTimeout] needs the test events.
  List<String> resolvedArguments(bool global, {bool earlyKill = true}) {
    final args = List<String>.of(arguments);
    if (!runsDartOrFlutterTests) {
      return args;
    }
    if (earlyKill &&
        resolvesFailFast(global) &&
        !args.contains('--fail-fast') &&
        !args.contains('--no-fail-fast')) {
      args.add('--fail-fast');
    }
    if (reporterInArguments == null) {
      if (resolvesJsonMonitor(global)) {
        args
          ..add('--reporter')
          ..add('json');
      } else if (reporter != null) {
        args
          ..add('--reporter')
          ..add(reporter!);
      } else if (testStallTimeout != null) {
        // The stall watchdog reads the json test events, so they must stream.
        args
          ..add('--reporter')
          ..add('json');
      }
    }
    return args;
  }

  /// Whether a configured [testStallTimeout] can never fire because an
  /// explicitly configured non json reporter suppresses the test events the
  /// stall watchdog reads.
  bool get stallLimitIsInert {
    final configured = reporterInArguments ?? reporter;
    return testStallTimeout != null &&
        runsDartOrFlutterTests &&
        configured != null &&
        configured != 'json';
  }

  @override
  String toString() {
    return 'Command: "$original"';
  }
}

/// Result of running a test command
enum TestResult { Timeout, Detected, Undetected, NotCovered }

/// A report after running a test command.
class TestReport {
  TestReport(
    this.result, {
    this.command,
    this.killingTest,
    this.killingTestFile,
    this.killingTestDurationMs,
  });
  final TestResult result;
  final Command? command;

  /// The test that proved the mutation was detected, when the early
  /// termination observed a failing test event.
  final String? killingTest;

  /// The file of the killing test as the test runner reported it (relative
  /// to the working directory of [command]), when known.
  final String? killingTestFile;

  /// The duration of the killing test itself, from its test event, when
  /// known. Unlike the duration of the whole mutant run it is not inflated by
  /// the other tests that ran before the killer.
  final int? killingTestDurationMs;
}
