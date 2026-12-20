// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

// A helper process used by the early termination tests.
//
// It prints dart test machine protocol events on stdout and then keeps
// running, so a test runner that reacts to the events has to kill it
// instead of waiting for it to finish.
import 'dart:io';

Future<void> main(List<String> args) async {
  final mode = args.isNotEmpty ? args[0] : 'fail';
  final pidFile = args.length > 1 ? args[1] : '';
  switch (mode) {
    case 'pass':
      stdout.writeln('a log line that is not json');
      stdout.writeln('{"type":"start","protocolVersion":"0.1.1"}');
      stdout.writeln(
        '{"type":"testStart","test":{"id":1,"name":"passing test"}}',
      );
      stdout.writeln('{"type":"testDone","testID":1,"result":"success"}');
      stdout.writeln('{"type":"done","success":true}');
      exit(0);
    case 'retry-pass':
      stdout.writeln(
        '{"type":"testStart","test":{"id":8,"name":"flaky test"}}',
      );
      stdout.writeln(
        '{"type":"error","testID":8,"isFailure":true,"error":"first attempt"}',
      );
      stdout.writeln('{"type":"testDone","testID":8,"result":"success"}');
      stdout.writeln('{"type":"done","success":true}');
      exit(0);
    case 'fail':
      stdout.writeln('some log line');
      stdout.writeln(
        '{"type":"testStart","test":{"id":7,"name":"failing test"}}',
      );
      stdout.writeln('another log line {not json');
      stdout.writeln('{"type":"testDone","testID":7,"result":"failure"}');
      stdout.writeln('this line only appears without early termination');
      await _sleepForever();
    case 'fail-tree':
      final child = await Process.start('sleep', ['60']);
      if (pidFile.isNotEmpty) {
        File(pidFile).writeAsStringSync('${child.pid}');
      }
      stdout.writeln('{"type":"testStart","test":{"id":3,"name":"tree test"}}');
      stdout.writeln('{"type":"testDone","testID":3,"result":"error"}');
      await _sleepForever();
    case 'slow-fail':
      stdout.writeln('{"type":"testStart","test":{"id":1,"name":"slow"}}');
      stdout.writeln('{"type":"testDone","testID":1,"result":"failure"}');
      stdout.writeln('FINAL DIAGNOSTIC');
      await Future<void>.delayed(const Duration(seconds: 3));
      exit(1);
  }
}

Future<void> _sleepForever() async {
  while (true) {
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}
