// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/mutation.dart';
import 'package:zuraffa_mutation_test/src/reports/file_mutation_results.dart';

void main() {
  late FileMutationResults file;

  MutatedLine line(int number, {Duration elapsed = Duration.zero}) {
    final mutated = MutatedLine(
      number,
      0,
      4,
      'aaaa',
      'bbbb',
      Mutation(0, 'aaaa'),
    );
    mutated.elapsed = elapsed;
    return mutated;
  }

  setUp(() {
    file = FileMutationResults('lib/a.dart', 'a\nb\nc\n');
  });

  group('FileMutationResults', () {
    test('starts with empty result lists and zero counts', () {
      expect(file.path, 'lib/a.dart');
      expect(file.contents, 'a\nb\nc\n');
      expect(file.detectedMutations, isEmpty);
      expect(file.undetectedMutations, isEmpty);
      expect(file.timeoutMutations, isEmpty);
      expect(file.notCoveredByTests, isEmpty);
      expect(file.mutationCount, 0);
      expect(file.blockedCount, 0);
      expect(file.elapsed, Duration.zero);
    });

    test('mutationCount is the sum of all four lists', () {
      file.detectedMutations.add(line(1));
      file.undetectedMutations.add(line(2));
      file.timeoutMutations.add(line(3));
      file.notCoveredByTests.add(line(4));
      expect(file.mutationCount, 4);
      expect(file.blockedCount, 2);
    });

    test('the per-verdict counts follow their lists', () {
      file.detectedMutations.add(line(1));
      file.detectedMutations.add(line(1));
      file.undetectedMutations.add(line(2));
      file.timeoutMutations.add(line(3));
      file.notCoveredByTests.add(line(4));
      expect(file.detectedCount, 2);
      expect(file.undetectedCount, 1);
      expect(file.timeoutCount, 1);
      expect(file.notCoveredCount, 1);
    });

    test('elapsed sums the elapsed time of detected, undetected and timed out mutations only', () {
      file.detectedMutations.add(line(1, elapsed: const Duration(seconds: 1)));
      file.undetectedMutations.add(
        line(2, elapsed: const Duration(seconds: 2)),
      );
      file.timeoutMutations.add(line(3, elapsed: const Duration(seconds: 3)));
      file.notCoveredByTests.add(line(4, elapsed: const Duration(seconds: 4)));
      expect(file.elapsed, const Duration(seconds: 6));
    });

    test('lineHasUndetectedMutation answers only for that verdict', () {
      file.undetectedMutations.add(line(5));
      expect(file.lineHasUndetectedMutation(5), true);
      expect(file.lineHasUndetectedMutation(6), false);
      expect(file.lineHasDetectedMutation(5), false);
      expect(file.lineHasMutation(5), true);
      expect(file.lineHasProblem(5), true);
    });

    test('lineHasDetectedMutation answers only for that verdict', () {
      file.detectedMutations.add(line(5));
      expect(file.lineHasDetectedMutation(5), true);
      expect(file.lineHasUndetectedMutation(5), false);
      expect(file.lineHasMutation(5), true);
      expect(file.lineHasProblem(5), false);
    });

    test('lineHasTimeoutMutation answers only for that verdict', () {
      file.timeoutMutations.add(line(5));
      expect(file.lineHasTimeoutMutation(5), true);
      expect(file.lineHasDetectedMutation(5), false);
      expect(file.lineHasMutation(5), true);
      expect(file.lineHasProblem(5), true);
    });

    test('lineHasMutationNotCovered answers only for that verdict', () {
      file.notCoveredByTests.add(line(5));
      expect(file.lineHasMutationNotCovered(5), true);
      expect(file.lineHasUndetectedMutation(5), false);
      expect(file.lineHasMutation(5), true);
      expect(file.lineHasProblem(5), true);
    });

    test('a line can carry mutations of different verdicts at once', () {
      file.detectedMutations.add(line(7));
      file.undetectedMutations.add(line(7));
      expect(file.lineHasDetectedMutation(7), true);
      expect(file.lineHasUndetectedMutation(7), true);
      expect(file.lineHasProblem(7), true);
    });

    test('sort orders every list by line number', () {
      file.detectedMutations.addAll([line(3), line(1), line(2)]);
      file.undetectedMutations.addAll([line(9), line(4)]);
      file.timeoutMutations.add(line(8));
      file.notCoveredByTests.addAll([line(6), line(5)]);
      file.sort();
      expect(file.detectedMutations.map((m) => m.line), [1, 2, 3]);
      expect(file.undetectedMutations.map((m) => m.line), [4, 9]);
      expect(file.timeoutMutations.map((m) => m.line), [8]);
      expect(file.notCoveredByTests.map((m) => m.line), [5, 6]);
    });

    test('path and contents are mutable', () {
      file.path = 'lib/b.dart';
      file.contents = 'x';
      expect(file.path, 'lib/b.dart');
      expect(file.contents, 'x');
    });
  });
}
