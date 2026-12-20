// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';
import 'package:zuraffa_mutation_test/src/configuration/configuration.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/core/local_scope_policy.dart';

Future<void> main(List<String> arguments) async {
  if (arguments.length != 2) {
    throw ArgumentError('expected <mode> <fixture-root>');
  }
  final mode = arguments[0];
  final root = arguments[1];
  final system = SystemInteractions(false, false);

  if (mode.startsWith('engine-')) {
    final mutations = MutationTest(
      ['$root/scope.xml'],
      '$root/out',
      false,
      false,
      ReportFormat.NONE,
      projectRoot: root,
      allowLocalFull: mode == 'engine-allowed',
    );
    await IOOverrides.runZoned(
      () => mutations.runMutationTest(),
      getCurrentDirectory: () => Directory(root),
    );
    return;
  }

  final config = Configuration(system, false);
  final command = Command('spawn', Platform.resolvedExecutable, [
    '$root/spawn.dart',
    '$root/spawned',
  ]);
  command.directory = '.';
  config.commands.add(command);
  switch (mode) {
    case 'runner-refused':
      await TestRunner().run(config, system);
    case 'runner-allowed':
      await (TestRunner()..allowLocalFull = true).run(config, system);
    case 'runner-engine':
      config.scopeDecision = MutationScopeDecision.changed(<String>{
        'lib/source.dart',
      });
      await TestRunner().run(config, system);
    case 'runner-forged-hosted':
      config.scopeDecision = MutationScopeDecision.hosted;
      await TestRunner().run(config, system);
    default:
      throw ArgumentError.value(mode, 'mode');
  }
}
