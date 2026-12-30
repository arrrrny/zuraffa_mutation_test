// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/src/cli/cli_runner.dart';

export 'package:zuraffa_mutation_test/src/cli/cli_runner.dart'
    show registerAbortHandlers;

Future<void> main(List<String> arguments) async =>
    exit(await runCli(arguments));
