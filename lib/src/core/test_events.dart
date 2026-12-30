// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';

/// Parses the machine readable json events of `dart test` and `flutter test`
/// incrementally while the test process is running.
///
/// The class keeps the trailing partial line between chunks, ignores lines
/// that are not json (the test runners interleave plain log output) and
/// reports the first observed test failure or load error. The caller is
/// expected to kill the test process as soon as [failed] becomes true.
class TestEventMonitor {
  /// Creates a monitor.
  ///
  /// [retry] is the number of retries the test runner performs for a failed
  /// test. While retries are possible, attempt level failures are ignored:
  /// the runner reports the final result of a test only after the last
  /// attempt. [clock] stamps test starts and is injectable for tests.
  TestEventMonitor({this.retry = 0, DateTime Function()? clock})
    : _clock = clock ?? DateTime.now;

  /// The number of retries the test runner performs for a failed test.
  final int retry;

  final DateTime Function() _clock;

  final StringBuffer _pending = StringBuffer();
  final Map<int, String> _testNames = {};
  final Map<int, int> _testSuites = {};
  final Map<int, String> _suitePaths = {};
  final Map<int, DateTime> _runningTests = {};

  /// Event-reported start time (ms since the reporter started) of each test
  /// that has not finished, so its duration is testDone.time - testStart.time.
  final Map<int, int> _startTimeByTest = <int, int>{};

  /// The start time of the oldest test that started and has not finished,
  /// or null when no test is running.
  ///
  /// A test isolate blocked in a synchronous loop never sends its testDone,
  /// so the age of this timestamp is a wall clock limit the isolate cannot
  /// disable.
  DateTime? get oldestRunningTestStart {
    DateTime? oldest;
    for (final started in _runningTests.values) {
      if (oldest == null || started.isBefore(oldest)) {
        oldest = started;
      }
    }
    return oldest;
  }

  bool _failed = false;
  String? _killingTest;
  String? _killingTestFile;
  int? _killingTestDurationMs;

  /// True once an event proved that the suite has a failure or load error.
  bool get failed => _failed;

  /// The name (or id) of the test that proved the failure, if available.
  String? get killingTest => _killingTest;

  /// The path of the test file (suite) that proved the failure, relative to
  /// the working directory of the test process, if the events carried it.
  String? get killingTestFile => _killingTestFile;

  /// The duration of the killing test itself, from its `testDone` event, if
  /// the failure was proved by one.
  int? get killingTestDurationMs => _killingTestDurationMs;

  /// Feeds one raw stdout [chunk].
  ///
  /// Returns true as soon as a failure or load error was observed. The
  /// method is safe to call with partial lines, multiple lines and non json
  /// content.
  bool feedChunk(String chunk) {
    if (_failed) {
      return true;
    }
    final text = _pending.toString() + chunk;
    _pending.clear();
    final lines = text.split('\n');
    _pending.write(lines.removeLast());
    for (final line in lines) {
      _parseLine(line);
      if (_failed) {
        return true;
      }
    }
    return false;
  }

  /// Parses the pending line if the stream ended without a trailing newline.
  ///
  /// Returns true as soon as a failure or load error was observed.
  bool finish() {
    if (_failed) {
      return true;
    }
    if (_pending.isNotEmpty) {
      final line = _pending.toString();
      _pending.clear();
      _parseLine(line);
    }
    return _failed;
  }

  void _parseLine(String line) {
    final trimmed = line.trim();
    if (!trimmed.startsWith('{')) {
      return;
    }
    Object? decoded;
    try {
      decoded = jsonDecode(trimmed);
    } catch (_) {
      return;
    }
    if (decoded is! Map) {
      return;
    }
    switch (decoded['type']) {
      case 'suite':
        final suite = decoded['suite'];
        if (suite is Map) {
          final id = _asInt(suite['id']);
          final path = suite['path'];
          if (id != null && path is String) {
            _suitePaths[id] = path;
          }
        }
        break;
      case 'testStart':
        final test = decoded['test'];
        if (test is Map) {
          final id = _asInt(test['id']);
          final name = test['name'];
          if (id != null && name is String) {
            _testNames[id] = name;
            if (!_isPseudoTest(name)) {
              _runningTests[id] = _clock();
            }
          }
          final startTime = _asInt(decoded['time']);
          if (id != null && startTime != null) {
            _startTimeByTest[id] = startTime;
          }
          final suiteId = test['suiteID'];
          if (id != null && suiteId is int) {
            _testSuites[id] = suiteId;
          }
        }
        break;
      case 'testDone':
        {
          final id = _asInt(decoded['testID']);
          _runningTests.remove(id);
          final startTime = _startTimeByTest.remove(id);
          final result = decoded['result'];
          if (result == 'failure' || result == 'error') {
            final doneTime = _asInt(decoded['time']);
            final durationMs = (doneTime != null && startTime != null)
                ? doneTime - startTime
                : null;
            _recordFailure(id, durationMs);
          }
          break;
        }
      case 'error':
        // A failed attempt is reported as an error event even when the test
        // will be retried. With retries configured, defer to the final
        // testDone and done events instead.
        if (retry == 0) {
          _recordFailure(_asInt(decoded['testID']));
        }
        break;
      case 'done':
        _runningTests.clear();
        _startTimeByTest.clear();
        if (decoded['success'] == false) {
          _recordFailure(null);
        }
        break;
    }
  }

  /// package:test emits a synthetic `loading <file>` test per suite while it
  /// compiles the file. It is not a running test, so it must not age the
  /// stall clock - a cold compile would otherwise look like a stall.
  static bool _isPseudoTest(String name) => name.startsWith('loading ');

  void _recordFailure(int? testId, [int? durationMs]) {
    _failed = true;
    _killingTestDurationMs ??= durationMs;
    if (testId != null) {
      _killingTest ??= _testNames[testId] ?? 'test $testId';
      _killingTestFile ??= _suitePaths[_testSuites[testId]];
    }
  }

  static int? _asInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.toInt();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }
}
