// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/commands.dart';
import 'package:zuraffa_mutation_test/src/core/mutated_line.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/reports/file_mutation_results.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:zuraffa_mutation_test/src/version.dart';
import 'package:xml/xml.dart' as xml;

import 'dart:io' show Platform;

/// Writes the xunit report in directory [outPath].
/// The report will be named "mutation-test-report.xunit.xml".
/// [reporter] holds the results of the test run that will be formatted to xunit
/// documents.
/// [system] is used to make the file system interactions testable.
void writeXUnitReport(
  String outPath,
  ReportData data,
  SystemInteractions system, {
  bool deterministic = false,
}) {
  final contents = createXUnitReport(data, false, deterministic: deterministic);
  final fileName = createReportFileName(
    defaultReportName(),
    outPath,
    'xunit.xml',
    appendReport: false,
  );
  system.createPathsAndWriteFile(fileName, contents);
}

/// Writes the junit report in directory [outPath].
/// The report will be named "mutation-test-report.junit.xml".
/// [reporter] holds the results of the test run that will be formatted to junit
/// documents.
/// [system] is used to make the file system interactions testable.
void writeJUnitReport(
  String outPath,
  ReportData data,
  SystemInteractions system, {
  bool deterministic = false,
}) {
  final contents = createXUnitReport(data, true, deterministic: deterministic);
  final fileName = createReportFileName(
    defaultReportName(),
    outPath,
    'junit.xml',
    appendReport: false,
  );
  system.createPathsAndWriteFile(fileName, contents);
}

/// Creates an xunit report xml using the results stored in the [reporter].
/// There is no "official" schema to create a conforming xml document.
/// However, there are a unofficial ones on github, e.g.
/// http://windyroad.com.au/dl/Open%20Source/JUnit.xsd
/// or
/// https://gist.github.com/jclosure/45d7005d120d90ba6430130356e4cd61
///
/// Both of the these schemas should be compatible with external tools such as
/// Polarion.
///
/// If [conformToJUnit] is set to true, the produced output will match
/// the first schema, otherwise the second one.
///
/// When [deterministic] is true, volatile fields (timestamp, hostname and the
/// elapsed times of the suite and of each test case) are normalized to fixed
/// values so identical inputs produce byte-identical output.
///
/// Layout:
/// Each mutation rule is converted to a test suite.
/// Each mutated line is a test case.
///
String createXUnitReport(
  ReportData reporter,
  bool conformToJUnit, {
  bool deterministic = false,
}) {
  final builder = xml.XmlBuilder();
  builder.processing('xml', 'version="1.0"');
  builder.element(
    'testsuites',
    nest: () {
      for (final rule in reporter.rules) {
        builder.element(
          'testsuite',
          nest: () {
            final filtered = reporter.filterResultsByRuleIndex(rule.index);
            _addAttributesToTestSuite(
              filtered,
              rule,
              builder,
              conformToJUnit,
              deterministic: deterministic,
            );
            filtered.forEach((file, results) {
              _addTestCases(
                builder,
                file,
                results.detectedMutations,
                TestResult.Detected,
                deterministic: deterministic,
              );
              _addTestCases(
                builder,
                file,
                results.undetectedMutations,
                TestResult.Undetected,
                deterministic: deterministic,
              );
              _addTestCases(
                builder,
                file,
                results.timeoutMutations,
                TestResult.Timeout,
                deterministic: deterministic,
              );
              _addTestCases(
                builder,
                file,
                results.notCoveredByTests,
                TestResult.NotCovered,
                deterministic: deterministic,
              );
            });
            if (conformToJUnit) {
              builder.element('system-out');
              builder.element('system-err');
            }
          },
        );
      }
    },
  );
  final document = builder.buildDocument();
  return document.toXmlString(
    pretty: true,
    preserveWhitespace: (node) => node.parentElement?.name.local == 'testcase',
  );
}

void _addAttributesToTestSuite(
  Map<String, FileMutationResults> filtered,
  Mutation rule,
  xml.XmlBuilder builder,
  bool conformToJUnit, {
  bool deterministic = false,
}) {
  final tmpNow = DateTime.now().toIso8601String();
  final now = deterministic
      ? '1970-01-01T00:00:00'
      : tmpNow.substring(0, tmpNow.lastIndexOf('.'));
  int tests = 0;
  int failures = 0;
  int errors = 0;
  var total = Duration();
  filtered.forEach((file, results) {
    tests += results.mutationCount;
    failures += results.undetectedCount;
    errors += results.blockedCount;
    total += results.elapsed;
  });
  builder.attribute('id', rule.index);
  builder.attribute('name', rule.xUnitId);
  builder.attribute('package', rule.xUnitId);
  builder.attribute('tests', tests);
  builder.attribute('failures', failures);
  builder.attribute('errors', errors);
  builder.attribute('time', deterministic ? 0.0 : total.inMilliseconds * 0.001);
  builder.attribute('timestamp', now);
  final String hostname = deterministic ? 'localhost' : Platform.localHostname;
  builder.attribute('hostname', hostname);

  if (conformToJUnit) {
    builder.element(
      'properties',
      nest: () {
        builder.element(
          'property',
          nest: () {
            builder.attribute('name', 'test_runner');
            builder.attribute('value', 'mutation_test');
          },
        );
        builder.element(
          'property',
          nest: () {
            builder.attribute('name', 'version');
            builder.attribute('value', mutationTestVersion());
          },
        );
      },
    );
  }
}

void _addTestCases(
  xml.XmlBuilder builder,
  String file,
  List<MutatedLine> lines,
  TestResult type, {
  bool deterministic = false,
}) {
  for (final line in lines) {
    builder.element(
      'testcase',
      nest: () {
        builder.attribute(
          'name',
          'Line${line.line}_${line.mutation.xUnitId}_${line.replacementIndex}',
        );
        builder.attribute('classname', file);
        final elapsedSeconds = deterministic
            ? 0.0
            : line.elapsed.inMilliseconds * 0.001;
        builder.attribute('time', elapsedSeconds);
        if (type == TestResult.Timeout) {
          builder.element(
            'error',
            nest: () {
              builder.attribute('type', 'timeout');
              builder.attribute(
                'message',
                'The test command timed out after $elapsedSeconds s',
              );
              builder.text(
                '\nFile: $file\nLine: ${line.line}\nOriginal line: ${line.original}\nMutation: ${line.mutated}\n',
              );
            },
          );
        }
        if (type == TestResult.NotCovered) {
          builder.element(
            'error',
            nest: () {
              builder.attribute('type', 'not covered by tests');
              builder.attribute('message', 'The line is not covered by tests');
              builder.text(
                '\nFile: $file\nLine: ${line.line}\nOriginal line: ${line.original}\nMutation: ${line.mutated}\n',
              );
            },
          );
        }
        if (type == TestResult.Undetected) {
          builder.element(
            'failure',
            nest: () {
              builder.attribute('type', 'undetected');
              builder.attribute(
                'message',
                'All tests passed despite changing the code!',
              );
              builder.text(
                '\nFile: $file\nLine: ${line.line}\nOriginal line: ${line.original}\nMutation: ${line.mutated}\n',
              );
            },
          );
        }
        if (type == TestResult.Detected && line.killingTest != null) {
          builder.element(
            'system-out',
            nest: () {
              builder.text('Killed by test: ${line.killingTest}');
            },
          );
        }
      },
    );
  }
}
