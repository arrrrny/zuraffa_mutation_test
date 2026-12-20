// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

// A helper process used by the runaway containment tests.
//
// It emits a started test in the dart test json protocol and then never
// finishes it: the shape of a test isolate blocked in a synchronous loop,
// where no in-isolate timeout can fire.
import 'dart:io';

Future<void> main(List<String> args) async {
  final pidFile = args.isNotEmpty ? args[0] : '';
  if (pidFile.isNotEmpty) {
    File(pidFile).writeAsStringSync('$pid');
  }
  stdout.writeln('{"type":"start","protocolVersion":"0.1.1"}');
  stdout.writeln('{"type":"suite","suite":{"id":1,"path":"stall_test.dart"}}');
  stdout.writeln(
    '{"type":"testStart","test":{"id":1,"name":"blocked test","suiteID":1}}',
  );
  await stdout.flush();
  while (true) {
    await Future<void>.delayed(const Duration(seconds: 1));
  }
}
