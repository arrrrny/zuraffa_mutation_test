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

  /// Per command override of the test selection. When null, the global
  /// setting of the configuration is used.
  TestSelection? selectTests;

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
    final copy =
        Command('$command ${arguments.join(' ')}'.trim(), command, arguments);
    copy.group = group;
    copy.directory = directory;
    copy.expectedReturnValue = expectedReturnValue;
    copy.timeout = timeout;
    copy.selectTests = selectTests;
    return copy;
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
  TestReport(this.result, {this.command});
  final TestResult result;
  final Command? command;
}
