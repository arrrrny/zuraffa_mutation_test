// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/text_helpers.dart' as th;
import 'package:zuraffa_mutation_test/src/core/app_progress_bar.dart';
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

void main() {
  test('App Progress bar - start file', () {
    final mock = MockSystemInteractions();
    final bar = AppProgressBar(500, 0.8, mock);
    bar.startFile('moo', 100);
    expect(mock.argLine.length, 1);
    expect(mock.argLine[0], 'moo : 100 mutations');
  });

  test('App Progress bar - render', () {
    final mock = MockSystemInteractions();
    final bar = AppProgressBar(500, 0.8, mock);
    bar.startFile('moo', 100);
    for (int i = 0; i < 50; ++i) {
      bar.increment();
    }
    mock.clear();
    bar.render();
    expect(mock.argLine.length, 0);
    expect(mock.argTexts.length, 1);
    expect(mock.argverboseLine.length, 1);
    expect(
      mock.argTexts[0].substring(0, 76),
      '\rFile [=========>         ]  50% Total [=>                 ]  10% (50/500) ~',
    );
    expect(mock.argverboseLine[0], '');
  });

  test('App Progress bar - end file - failed', () {
    final mock = MockSystemInteractions();
    final bar = AppProgressBar(500, 80, mock);
    bar.startFile('moo', 100);
    mock.clear();
    bar.endFile(50);
    expect(mock.argLine.length, 1);
    expect(
      mock.argLine[0],
      '\rFAILED: 50/100 (50.00%) mutations were not detected!',
    );
  });

  test('App Progress bar - end file - ok', () {
    final mock = MockSystemInteractions();
    final bar = AppProgressBar(500, 80, mock);
    bar.startFile('moo', 100);
    mock.clear();
    bar.endFile(0);
    expect(mock.argLine.length, 1);
    expect(mock.argLine[0], '\rOK: 0/100 (0.00%) mutations were not detected!');
  });

  test('renders before any increment without dividing by zero (MT-08)', () {
    final mock = MockSystemInteractions();
    final bar = AppProgressBar(500, 80, mock);
    bar.startFile('moo', 100);
    // total.progress is 0 before the first increment: `duration *
    // (1.0 / 0)` used to throw `UnsupportedError: Infinity or NaN toInt`
    // out of the ETA math.
    expect(
      bar.render,
      returnsNormally,
      reason:
          'rendering before the first mutant must show a zero ETA, '
          'not throw on an infinite duration',
    );
  });

  test('ends a zero-mutant file without NaN output (MT-08)', () {
    final mock = MockSystemInteractions();
    final bar = AppProgressBar(500, 80, mock);
    bar.startFile('empty', 0);
    mock.clear();
    // Inconsistent input (failed > maximum = 0): the only input where the
    // endFile zero-denominator guard changes output — base prints FAILED,
    // head prints OK. The (0, 0) input did not discriminate (base == head).
    bar.endFile(5);
    expect(mock.argLine.single, isNot(contains('FAILED')));
    expect(mock.argLine.single, isNot(contains('NaN')));
  });

  test('helpers come from core/text_helpers (MT-21)', () {
    // The bar formats its counters with the core helper, not a reports copy.
    expect(th.asPercentString(1, 4), '25.00%');
    expect(th.formatDuration(const Duration(seconds: 90)), '1m 30s');
  });
}
