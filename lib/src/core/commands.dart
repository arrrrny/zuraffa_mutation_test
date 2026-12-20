// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

/// A command to check if a mutation survives your tests.
///
/// The return value of the command is checked against the expectedReturnValue to determine success.
class Command {
  String group = '';
  String? directory;
  int expectedReturnValue = 0;
  Duration? timeout;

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

  /// Whether this command invokes the dart or flutter test runner.
  bool get runsDartOrFlutterTests {
    final executable = command.split(RegExp(r'[/\\]')).last;
    final name = executable.endsWith('.exe')
        ? executable.substring(0, executable.length - 4)
        : executable;
    return (name == 'dart' || name == 'flutter') && arguments.contains('test');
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
  /// present yet.
  List<String> resolvedArguments(bool global, {List<String>? testTargets}) {
    final args = List<String>.of(arguments);
    if (testTargets != null && testTargets.isNotEmpty) {
      args.addAll(testTargets);
    }
    if (!runsDartOrFlutterTests) {
      return args;
    }
    if (resolvesFailFast(global) &&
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
      }
    }
    return args;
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
  TestReport(this.result, {this.command, this.killingTest});
  final TestResult result;
  final Command? command;

  /// The test that proved the mutation was detected, when the early
  /// termination observed a failing test event.
  final String? killingTest;
}
