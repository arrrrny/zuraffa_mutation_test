// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/coverage.dart';
import 'package:zuraffa_mutation_test/src/configuration/per_test_coverage.dart';
import 'package:zuraffa_mutation_test/src/core/mutant_cache.dart';
import 'package:zuraffa_mutation_test/src/core/test_runner.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';

import 'app_progress_bar.dart';

/// Data structure holding all data for a mutation run.
class MutationData {
  /// The current configuration
  final Configuration configuration;

  /// The test runner
  final TestRunner test;

  /// Name of the file to mutate
  TargetFile filename;

  /// Contents of the file to mutate
  String contents;

  /// Hash of [contents], used by the incremental cache.
  String contentsHash = '';

  /// Class to store the results in
  final ReportData results;

  /// A reference to the progress bar.
  final AppProgressBar bar;

  final ProjectLineCoverage coverageData;

  /// The incremental cache and checkpoint journal of this run, if enabled.
  final MutantSession? session;

  /// The per-test coverage index for adaptive test selection (null = every
  /// mutant runs the file-level suite).
  final PerTestCoverageIndex? perTestCoverage;

  /// The root directory of the project. Paths stored in the per-test
  /// coverage index are relative to it.
  final String projectRoot;

  /// Constructor for the mutation data.
  /// The object is given to the test runner to run tests on the given [filename].
  MutationData(
    this.configuration,
    this.test,
    this.filename,
    this.contents,
    this.results,
    this.bar,
    this.coverageData, {
    this.session,
    this.perTestCoverage,
    required this.projectRoot,
  });
}
