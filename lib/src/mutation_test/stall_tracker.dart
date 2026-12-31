// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of '../mutation_test.dart';

/// The result of a detected run stall: the run went silent — no progress, no
/// live child process, no output — for longer than the configured window.
class StallReport {
  StallReport({
    required this.window,
    required this.silentFor,
    this.lastMutant,
    this.phase,
  });

  /// The configured silence window that was exceeded.
  final Duration window;

  /// How long the run had been silent when the stall was detected.
  final Duration silentFor;

  /// A description of the mutant that was being evaluated, when known.
  final String? lastMutant;

  /// The phase of the run that was active, when known.
  final String? phase;

  @override
  String toString() =>
      'StallReport(window: ${window.inSeconds}s, '
      'silentFor: ${silentFor.inSeconds}s, '
      'lastMutant: ${lastMutant ?? '-'}, phase: ${phase ?? '-'})';
}

/// Tracks whether the mutation run has gone silent for longer than [window].
///
/// A run is alive while it makes progress (a mutant is dispatched, a result is
/// recorded, or the progress bar renders), while a child test process is running
/// ([hasLiveChild]), or while it writes output. When none of those happens for
/// [window] the run is considered stalled and [check] returns a [StallReport] so
/// the caller can abort and report it instead of waiting for an external
/// watchdog.
///
/// Pure logic with an injectable clock and live-child probe, so it is
/// unit-testable without real processes. The parallel runner feeds it activity
/// on dispatch/result/bar-render and probes its workers for live children.
class StallTracker {
  StallTracker({
    required this.window,
    DateTime Function()? clock,
    bool Function()? hasLiveChild,
  }) : _clock = clock ?? DateTime.now,
       _hasLiveChild = hasLiveChild,
       _lastActivity = (clock ?? DateTime.now)();

  /// How long the run may stay silent before it counts as stalled.
  final Duration window;

  final DateTime Function() _clock;
  final bool Function()? _hasLiveChild;

  DateTime _lastActivity;
  String? _lastMutant;
  String? _phase;

  /// Records activity: a mutant was dispatched, a result was recorded, or the
  /// progress bar rendered. Resets the silence clock.
  void signalActivity() {
    _lastActivity = _clock();
  }

  /// Records the mutant currently being evaluated and the phase, for the stall
  /// report. Called synchronously by the runner before evaluating a mutant.
  void setCurrentMutant(String description, {String? phase}) {
    _lastMutant = description;
    if (phase != null) _phase = phase;
  }

  bool get _hasLiveChildNow => _hasLiveChild != null ? _hasLiveChild() : false;

  /// Returns a [StallReport] when the run has been silent for at least [window]
  /// with no live child, otherwise null. A live child counts as liveness and
  /// resets the window, so a slow-but-alive run never false-positives.
  StallReport? check() {
    if (_hasLiveChildNow) {
      _lastActivity = _clock();
      return null;
    }
    final silentFor = _clock().difference(_lastActivity);
    if (silentFor < window) return null;
    return StallReport(
      window: window,
      silentFor: silentFor,
      lastMutant: _lastMutant,
      phase: _phase,
    );
  }
}

/// Raised when the mutation run went silent for longer than the configured
/// window. The runner kills the active workers and reports the stall with the
/// last mutant/phase instead of surviving until an external watchdog.
class MutationStallError extends MutationError {
  MutationStallError(StallReport report)
    : _report = report,
      super(
        'Mutation run stalled: no progress, no child process and no output '
        'for ${report.window.inSeconds}s (silent for '
        '${report.silentFor.inSeconds}s)'
        '${report.lastMutant != null ? ' while evaluating ${report.lastMutant}' : ''}'
        '${report.phase != null ? ' [${report.phase}]' : ''}. '
        'Killed the run instead of waiting for an external watchdog.',
      );

  final StallReport _report;

  /// The measured stall, with the last mutant and phase.
  StallReport get report => _report;
}
