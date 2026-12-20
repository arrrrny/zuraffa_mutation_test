// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/coverage.dart';
import 'package:zuraffa_mutation_test/src/core/mutated_line.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/core/commands.dart';

import '../core/mock_system_interactions.dart';

ReportData createTestData() {
  final reporter = ReportData(true, MockSystemInteractions());
  reporter.addInputFile('test.xml');
  reporter.startFileTest('path.dart', 'var x = 0;\n\n// mooo\n');
  reporter.addTestReport(
    'path.dart',
    MutatedLine(1, 0, 5, 'var x = 0;', 'var x = -0;', Mutation(0, '[0-9]+')),
    TestReport(TestResult.Detected),
  );
  reporter.addTestReport(
    'path.dart',
    MutatedLine(1, 0, 5, 'var x = 0;', 'var x = a;', Mutation(0, '[0-9]+')),
    TestReport(TestResult.Undetected),
  );
  reporter.addTestReport(
    'path.dart',
    MutatedLine(
      1,
      0,
      5,
      'var x = 0;',
      'var x = c;',
      Mutation(0, '[0-9]+', id: 'testId'),
    ),
    TestReport(TestResult.Timeout),
  );
  return reporter;
}

ProjectLineCoverage createCodeCoverage() {
  final FileCoverage f = FileCoverage('path.dart');
  f.coverage[1] = 10;
  f.coverage[2] = 0;
  final ProjectLineCoverage coverage = ProjectLineCoverage();
  coverage.coveredFiles['path.dart'] = f;
  return coverage;
}

ReportData createTestDataWithNotCovered() {
  final reporter = createTestData();
  reporter.addTestReport(
    'path.dart',
    MutatedLine(
      1,
      0,
      5,
      'var x = 0;',
      'var x = d;',
      Mutation(0, '[0-9]+', id: 'testId'),
    ),
    TestReport(TestResult.NotCovered),
  );
  reporter.addTestReport(
    'path.dart',
    MutatedLine(
      1,
      0,
      5,
      'var x = 0;',
      'var x = e;',
      Mutation(0, '[0-9]+', id: 'testId'),
    ),
    TestReport(TestResult.NotCovered),
  );
  return reporter;
}
