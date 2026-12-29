// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/test_events.dart';
import 'package:test/test.dart';

void main() {
  group('test event monitor', () {
    test('detects a testDone failure and records the test name', () {
      final monitor = TestEventMonitor();
      expect(
        monitor.feedChunk(
          '{"type":"testStart","test":{"id":1,"name":"adds numbers"}}\n',
        ),
        false,
      );
      expect(monitor.failed, false);
      expect(monitor.killingTest, isNull);
      expect(
        monitor.feedChunk(
          '{"type":"testDone","testID":1,"result":"failure"}\n',
        ),
        true,
      );
      expect(monitor.failed, true);
      expect(monitor.killingTest, 'adds numbers');
    });

    test('detects a testDone error', () {
      final monitor = TestEventMonitor();
      monitor.feedChunk('{"type":"testStart","test":{"id":2,"name":"boom"}}\n');
      expect(
        monitor.feedChunk('{"type":"testDone","testID":2,"result":"error"}\n'),
        true,
      );
      expect(monitor.killingTest, 'boom');
    });

    test('detects an error event without a test', () {
      final monitor = TestEventMonitor();
      expect(
        monitor.feedChunk(
          '{"type":"error","error":"Failed to load test file"}\n',
        ),
        true,
      );
      expect(monitor.failed, true);
    });

    test('detects an error event with a test id', () {
      final monitor = TestEventMonitor();
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":4,"name":"broken"}}\n',
      );
      expect(
        monitor.feedChunk(
          '{"type":"error","testID":4,"error":"boom","stackTrace":""}\n',
        ),
        true,
      );
      expect(monitor.killingTest, 'broken');
    });

    test('ignores attempt level failures while retries are possible', () {
      final monitor = TestEventMonitor(retry: 1);
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":3,"name":"flaky"}}\n',
      );
      expect(
        monitor.feedChunk(
          '{"type":"error","testID":3,"error":"first attempt"}\n',
        ),
        false,
      );
      expect(monitor.failed, false);
      expect(monitor.killingTest, isNull);
      expect(
        monitor.feedChunk(
          '{"type":"testDone","testID":3,"result":"success"}\n',
        ),
        false,
      );
      expect(monitor.failed, false);
    });

    test('detects a final testDone failure with retries', () {
      final monitor = TestEventMonitor(retry: 1);
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":4,"name":"broken"}}\n',
      );
      expect(
        monitor.feedChunk(
          '{"type":"error","testID":4,"error":"first attempt"}\n',
        ),
        false,
      );
      expect(
        monitor.feedChunk(
          '{"type":"testDone","testID":4,"result":"failure"}\n',
        ),
        true,
      );
      expect(monitor.killingTest, 'broken');
    });

    test('ignores non json noise lines', () {
      final monitor = TestEventMonitor();
      expect(monitor.feedChunk('a plain log line\n'), false);
      expect(monitor.feedChunk('{ this is not json\n'), false);
      expect(monitor.feedChunk('[1,2,3]\n'), false);
      expect(monitor.feedChunk('"a json string"\n'), false);
      expect(monitor.feedChunk('{"type":"print","message":"hello"}\n'), false);
      expect(monitor.failed, false);
    });

    test('parses lines split over multiple chunks', () {
      final monitor = TestEventMonitor();
      expect(monitor.feedChunk('{"type":"testSt'), false);
      expect(monitor.feedChunk('art","test":{"id":5,"name":"split"}}'), false);
      expect(monitor.feedChunk('\n{"type":"testDone","testID":5,'), false);
      expect(monitor.feedChunk('"result":"failure"}'), false);
      expect(monitor.finish(), true);
      expect(monitor.killingTest, 'split');
    });

    test('parses many lines in one chunk', () {
      final monitor = TestEventMonitor();
      expect(
        monitor.feedChunk(
          'noise\n{"type":"testStart","test":{"id":6,"name":"many"}}\n'
          '{"type":"testDone","testID":6,"result":"success"}\n',
        ),
        false,
      );
      expect(
        monitor.feedChunk(
          '{"type":"testDone","testID":7,"result":"failure"}\n',
        ),
        true,
      );
      expect(monitor.killingTest, 'test 7');
    });

    test('a passing suite reports no failure', () {
      final monitor = TestEventMonitor();
      expect(
        monitor.feedChunk(
          '{"type":"testStart","test":{"id":1,"name":"ok"}}\n'
          '{"type":"testDone","testID":1,"result":"success"}\n'
          '{"type":"done","success":true}\n',
        ),
        false,
      );
      expect(monitor.failed, false);
      expect(monitor.killingTest, isNull);
    });

    test('a failing done event reports a failure', () {
      final monitor = TestEventMonitor();
      expect(monitor.feedChunk('{"type":"done","success":false}\n'), true);
      expect(monitor.failed, true);
    });

    test('ignores malformed events', () {
      final monitor = TestEventMonitor();
      expect(monitor.feedChunk('{"type":"testDone"}\n'), false);
      expect(monitor.feedChunk('{"type":"testStart"}\n'), false);
      expect(monitor.feedChunk('{"type":"testDone","testID":"x"}\n'), false);
      expect(monitor.failed, false);
    });

    test('U34: tracks the start of the oldest running test', () {
      var now = DateTime(2026, 1, 1);
      final monitor = TestEventMonitor(clock: () => now);
      expect(monitor.oldestRunningTestStart, isNull);
      monitor.feedChunk('{"type":"testStart","test":{"id":1,"name":"a"}}\n');
      expect(monitor.oldestRunningTestStart, DateTime(2026, 1, 1));
      now = now.add(const Duration(seconds: 3));
      monitor.feedChunk('{"type":"testStart","test":{"id":2,"name":"b"}}\n');
      expect(monitor.oldestRunningTestStart, DateTime(2026, 1, 1));
      now = now.add(const Duration(seconds: 3));
      monitor.feedChunk('{"type":"testDone","testID":1,"result":"success"}\n');
      expect(monitor.oldestRunningTestStart, DateTime(2026, 1, 1, 0, 0, 3));
      monitor.feedChunk('{"type":"testDone","testID":2,"result":"success"}\n');
      expect(monitor.oldestRunningTestStart, isNull);
    });

    test('the synthetic loading test is not tracked as a running test', () {
      final monitor = TestEventMonitor(clock: () => DateTime(2026, 1, 1));
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":0,"name":"loading test/foo_test.dart","suiteID":0}}\n',
      );
      expect(monitor.oldestRunningTestStart, isNull);
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":1,"name":"a real test","suiteID":0}}\n',
      );
      expect(monitor.oldestRunningTestStart, DateTime(2026, 1, 1));
      monitor.feedChunk('{"type":"testDone","testID":0,"hidden":true}\n');
      expect(monitor.oldestRunningTestStart, DateTime(2026, 1, 1));
    });

    test(
      'records the killing test duration as testDone.time - testStart.time',
      () {
        final monitor = TestEventMonitor();
        expect(
          monitor.feedChunk(
            '{"type":"testStart","test":{"id":1,"name":"slow fail"},"time":1000}\n',
          ),
          false,
        );
        expect(
          monitor.feedChunk(
            '{"type":"testDone","testID":1,"result":"failure","time":1350}\n',
          ),
          true,
        );
        expect(monitor.killingTestDurationMs, 350);
      },
    );

    test('leaves the killing duration null when no testStart was seen', () {
      final monitor = TestEventMonitor();
      expect(
        monitor.feedChunk(
          '{"type":"testDone","testID":9,"result":"failure","time":2000}\n',
        ),
        true,
      );
      expect(monitor.killingTestDurationMs, isNull);
    });

    test('a passing testDone records no killing duration', () {
      final monitor = TestEventMonitor();
      monitor.feedChunk(
        '{"type":"testStart","test":{"id":1,"name":"passes"},"time":1000}\n',
      );
      expect(
        monitor.feedChunk(
          '{"type":"testDone","testID":1,"result":"success","time":1200}\n',
        ),
        false,
      );
      expect(monitor.killingTestDurationMs, isNull);
    });
  });
}
