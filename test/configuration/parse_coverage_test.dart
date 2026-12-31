// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/src/configuration/coverage.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:test/test.dart';

void main() {
  test('relative LCOV paths resolve against projectRoot, not CWD (E3)', () {
    const lcov = 'SF:lib/sample.dart\nDA:1,0\nend_of_record\n';
    final projectDir = Directory.systemTemp.createTempSync('mt_cov_e3_');
    addTearDown(() => projectDir.deleteSync(recursive: true));
    final saved = Directory.current;
    addTearDown(() => Directory.current = saved);
    Directory.current = Directory.systemTemp.resolveSymbolicLinksSync();

    final coverage = ProjectLineCoverage.fromLCOV(
      lcov,
      projectRoot: projectDir.path,
    );
    expect(
      coverage.isCoveredByTests('${projectDir.path}/lib/sample.dart', 1),
      isFalse,
      reason: 'uncovered line 1 must not fail open when projectRoot != CWD',
    );
  });

  test(
    'getFileOrNull resolves relative paths against projectRoot, not CWD',
    () {
      final projectDir = Directory.systemTemp.createTempSync('mt_cov_proj_');
      final otherDir = Directory.systemTemp.createTempSync('mt_cov_other_');
      final savedCwd = Directory.current;
      addTearDown(() {
        Directory.current = savedCwd;
        projectDir.deleteSync(recursive: true);
        otherDir.deleteSync(recursive: true);
      });

      const lcov = 'SF:lib/src/foo.dart\nDA:1,1\nDA:2,0\nend_of_record\n';
      final cov = ProjectLineCoverage.fromLCOV(
        lcov,
        projectRoot: projectDir.path,
      );

      Directory.current = otherDir;
      expect(cov.getFileOrNull('lib/src/foo.dart'), isNotNull);
      expect(cov.isCoveredByTests('lib/src/foo.dart', 2), isFalse);
    },
  );

  final reader = SystemInteractions(true, true);
  group('Dart coverage', () {
    final contents = reader.readFile(
      'test/configuration/dart_coverage_lcov.info',
    );

    test('parse without error', () {
      final coverage = ProjectLineCoverage.fromLCOV(contents);
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          84,
        ),
        true,
      );
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          85,
        ),
        false,
      );
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          84,
          84,
        ),
        true,
      );
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          85,
          85,
        ),
        false,
      );
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          86,
        ),
        true,
      );
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          87,
        ),
        true,
      );

      // single line: instrumented covered -> covered by tests (mutation runs)
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          84,
          84,
        ),
        true,
      );
      // single line: instrumented uncovered -> NOT covered by tests (mutation skipped)
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          85,
          85,
        ),
        false,
      );
      // degenerate range starts at an uncovered line -> NOT covered (skip)
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          85,
          86,
        ),
        false,
      );
      // half-covered multi-line range (85 uncovered, 87 covered) -> mutation runs
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          85,
          87,
        ),
        true,
      );

      // range over uninstrumented gap lines only -> runs (fail closed)
      expect(
        coverage.isCoveredByTests(
          'lib\\src\\configuration\\configuration.dart',
          88,
          94,
        ),
        true,
      );

      // path not found - should return true (fail closed)
      expect(coverage.isCoveredByTests('configuration.dart', 85, 86), true);
    });

    test('no record started', () {
      expect(() => ProjectLineCoverage.fromLCOV('DA:12,1'), throwsException);
    });

    test('no record started 2', () {
      expect(
        () => ProjectLineCoverage.fromLCOV('end_of_record'),
        throwsException,
      );
    });

    test('no end of record', () {
      expect(
        () => ProjectLineCoverage.fromLCOV('SF:/moo.dart\nSF:/moo2.dart\n'),
        throwsException,
      );
    });

    test('parse error', () {
      expect(
        () =>
            ProjectLineCoverage.fromLCOV('SF:/moo.dart\nDA:125\nend_of_record'),
        throwsException,
      );
    });
    test('parse error 2', () {
      expect(
        () =>
            ProjectLineCoverage.fromLCOV('SF:/moo.dart\nDA:a,b\nend_of_record'),
        throwsException,
      );
    });
  });

  group('FileCoverage.isUncovered', () {
    FileCoverage fileCoverage(Map<int, int> hits) {
      final rv = FileCoverage('lib/src/example.dart');
      rv.coverage.addAll(hits);
      return rv;
    }

    test(
      'only a range whose instrumented lines are all 0-hit is uncovered',
      () {
        // every instrumented line uncovered -> uncovered
        expect(fileCoverage({10: 0, 11: 0}).isUncovered(10, 11), true);
        // one covered line in the range -> covered
        expect(fileCoverage({10: 0, 11: 3}).isUncovered(10, 11), false);
        // every instrumented line covered -> covered
        expect(fileCoverage({10: 3, 11: 3}).isUncovered(10, 11), false);
        // no instrumented line -> fail closed, covered
        expect(fileCoverage({}).isUncovered(10, 11), false);
        // single line range
        expect(fileCoverage({10: 0}).isUncovered(10, 10), true);
      },
    );
  });

  group('Cpp coverage', () {
    final contents = reader.readFile('test/configuration/lcov.info');

    test('parse without error', () {
      try {
        final coverage = ProjectLineCoverage.fromLCOV(contents);
        expect(
          coverage.isCoveredByTests('/usr/include/c++/9/bits/move.h', 98),
          true,
        );
        expect(
          coverage.isCoveredByTests('/usr/include/c++/9/bits/move.h', 99),
          true,
        );
      } catch (e) {
        fail('Exception $e was thrown');
      }
    });
  });
}
