// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/configuration/coverage.dart';
import 'package:zuraffa_mutation_test/src/configuration/per_test_coverage.dart';
import 'package:zuraffa_mutation_test/src/core/app_progress_bar.dart';
import 'package:zuraffa_mutation_test/src/core/mutation_data.dart';
import 'package:zuraffa_mutation_test/src/core/mutant_cache.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';
import 'package:zuraffa_mutation_test/src/core/test_runner.dart';
import 'package:zuraffa_mutation_test/src/reports/report_data.dart';

import 'mock_system_interactions.dart';

void main() {
  late ReportData results;
  late ProjectLineCoverage coverage;

  setUp(() {
    results = ReportData(true, MockSystemInteractions());
    coverage = ProjectLineCoverage();
  });

  MutationData build({
    TargetFile? filename,
    String contents = 'var x = 1;',
    MutantSession? session,
    PerTestCoverageIndex? perTestCoverage,
    String projectRoot = '/project',
  }) {
    return MutationData(
      Configuration(MockSystemInteractions(), false),
      TestRunner(),
      filename ?? TargetFile('lib/a.dart', <Range>[]),
      contents,
      results,
      AppProgressBar(1, 0.5, MockSystemInteractions()),
      coverage,
      session: session,
      perTestCoverage: perTestCoverage,
      projectRoot: projectRoot,
    );
  }

  group('MutationData', () {
    test('holds the run collaborators it was constructed with', () {
      final configuration = Configuration(MockSystemInteractions(), false);
      final runner = TestRunner();
      final data = MutationData(
        configuration,
        runner,
        TargetFile('lib/a.dart', <Range>[]),
        'var x = 1;',
        results,
        AppProgressBar(1, 0.5, MockSystemInteractions()),
        coverage,
        projectRoot: '/project',
      );
      expect(data.configuration, same(configuration));
      expect(data.test, same(runner));
      expect(data.results, same(results));
      expect(data.coverageData, same(coverage));
      expect(data.projectRoot, '/project');
    });

    test('contentsHash starts empty until a hashing pass fills it', () {
      final data = build();
      expect(data.contentsHash, isEmpty);
      data.contentsHash = 'abc';
      expect(data.contentsHash, 'abc');
    });

    test('filename and contents are mutable for the next file of the run', () {
      final data = build();
      data.filename = TargetFile('lib/b.dart', <Range>[]);
      data.contents = 'var y = 2;';
      expect(data.filename.path, 'lib/b.dart');
      expect(data.contents, 'var y = 2;');
    });

    test('session and perTestCoverage are optional and default to null', () {
      final data = build();
      expect(data.session, isNull);
      expect(data.perTestCoverage, isNull);
    });

    test('session and perTestCoverage are carried when supplied', () {
      final perTest = PerTestCoverageIndex();
      final data = build(perTestCoverage: perTest, projectRoot: '/root');
      expect(data.perTestCoverage, same(perTest));
      expect(data.projectRoot, '/root');
      expect(data.session, isNull);
    });
  });
}
