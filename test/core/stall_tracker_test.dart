// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

void main() {
  group('StallTracker', () {
    test(
      'reports a stall when silent for the window, with the last mutant/phase',
      () {
        var now = DateTime.utc(2026, 1, 1);
        final tracker = StallTracker(
          window: const Duration(seconds: 10),
          clock: () => now,
          hasLiveChild: () => false,
        );
        tracker.signalActivity();
        tracker.setCurrentMutant(
          'line 42 (aaa->bbb)',
          phase: 'parallel evaluation',
        );
        now = now.add(const Duration(seconds: 9));
        expect(
          tracker.check(),
          isNull,
          reason: 'under the window: not stalled yet',
        );
        now = now.add(const Duration(seconds: 2)); // 11s silent
        final report = tracker.check();
        expect(report, isNotNull);
        expect(report!.window, const Duration(seconds: 10));
        expect(
          report.silentFor,
          greaterThanOrEqualTo(const Duration(seconds: 10)),
        );
        expect(report.lastMutant, 'line 42 (aaa->bbb)');
        expect(report.phase, 'parallel evaluation');
      },
    );

    test(
      'activity resets the silence window (no false stall on a working gate)',
      () {
        var now = DateTime.utc(2026, 1, 1);
        final tracker = StallTracker(
          window: const Duration(seconds: 10),
          clock: () => now,
          hasLiveChild: () => false,
        );
        tracker.signalActivity();
        now = now.add(const Duration(seconds: 8));
        tracker.signalActivity(); // progress: a mutant was dispatched/recorded
        now = now.add(
          const Duration(seconds: 8),
        ); // 16s since start, 8s since activity
        expect(tracker.check(), isNull, reason: 'activity keeps the run alive');
      },
    );

    test('a live child counts as liveness and resets the window', () {
      var now = DateTime.utc(2026, 1, 1);
      var liveChild = false;
      final tracker = StallTracker(
        window: const Duration(seconds: 10),
        clock: () => now,
        hasLiveChild: () => liveChild,
      );
      tracker.signalActivity();
      now = now.add(const Duration(seconds: 20)); // very silent...
      liveChild = true; // ...but a child test process is running
      expect(tracker.check(), isNull, reason: 'a live child keeps it alive');
      now = now.add(const Duration(seconds: 5));
      expect(tracker.check(), isNull, reason: 'a live child resets the window');
      liveChild = false;
      now = now.add(const Duration(seconds: 20)); // now truly silent > window
      expect(tracker.check(), isNotNull, reason: 'truly silent now stalls');
    });

    test('no stall just before the window elapses', () {
      var now = DateTime.utc(2026, 1, 1);
      final tracker = StallTracker(
        window: const Duration(seconds: 10),
        clock: () => now,
        hasLiveChild: () => false,
      );
      tracker.signalActivity();
      now = now.add(const Duration(seconds: 9, milliseconds: 999));
      expect(tracker.check(), isNull);
    });

    test('MutationStallError reports the last mutant and phase', () {
      final report = StallReport(
        window: const Duration(seconds: 120),
        silentFor: const Duration(seconds: 300),
        lastMutant: 'line 7 (aaa->bbb) in lib/a.dart [3/10]',
        phase: 'parallel evaluation',
      );
      final error = MutationStallError(report);
      expect(error, isA<MutationError>());
      expect(
        error.toString(),
        contains('line 7 (aaa->bbb) in lib/a.dart [3/10]'),
      );
      expect(error.toString(), contains('parallel evaluation'));
      expect(error.report.lastMutant, contains('line 7'));
      expect(error.report.phase, 'parallel evaluation');
    });
  });
}
