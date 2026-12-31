// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/cli/cli_runner.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

final _posixOnly = Platform.isWindows ? 'POSIX-only signal test' : null;

void main() {
  group('signal handling', () {
    test(
      'U15: SIGTERM triggers the same abort path as SIGINT',
      () async {
        final process = await Process.start(Platform.resolvedExecutable, [
          'test/bin/signal_probe.dart',
        ]);
        final output = <String>[];
        final ready = Completer<void>();
        process.stdout
            .transform(utf8.decoder)
            .transform(const LineSplitter())
            .listen((line) {
              output.add(line);
              if (line == 'READY' && !ready.isCompleted) {
                ready.complete();
              }
            });
        final stderrText = process.stderr.transform(utf8.decoder).join();
        try {
          await ready.future.timeout(const Duration(seconds: 120));
        } on TimeoutException {
          fail(
            'probe never reported READY; output: $output; '
            'stderr: ${await stderrText}',
          );
        }

        Process.killPid(process.pid, ProcessSignal.sigterm);

        final exitCode = await process.exitCode.timeout(
          const Duration(seconds: 30),
        );
        expect(
          output,
          contains('ABORTED'),
          reason:
              'the probe must abort on SIGTERM; stderr: ${await stderrText}',
        );
        expect(
          exitCode,
          0,
          reason: 'the probe must exit cleanly after the abort',
        );
      },
      skip: _posixOnly,
      timeout: const Timeout(Duration(seconds: 180)),
    );

    test(
      'registerAbortHandlers returns cancellable subscriptions (MT-07)',
      () async {
        final mt = MutationTest([], 'out', false, true, ReportFormat.NONE);
        final sink = StringBuffer();
        final dynamic subscriptions = registerAbortHandlers(mt, out: sink);
        expect(
          subscriptions,
          isA<List<StreamSubscription<ProcessSignal>>>(),
          reason:
              'the signal watchers must be returned so runCli can cancel '
              'them when the run ends (MT-07): a void return leaks every '
              'subscription for the isolate lifetime and a second in-process '
              'run stacks a duplicate listener',
        );
        for (final subscription
            in subscriptions as List<StreamSubscription<ProcessSignal>>) {
          await subscription.cancel();
        }
      },
    );
  });
}
