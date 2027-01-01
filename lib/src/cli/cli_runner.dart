// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';
import 'package:zuraffa_mutation_test/zuraffa_mutation_test.dart';

/// Runs the CLI for [arguments] and returns its exit code.
///
/// [out] receives normal output (default [stdout]) and [err] diagnostics
/// (default [stderr]). This function never calls [exit]; the thin wrapper in
/// [bin/mutation_test.dart] maps the returned code to a process exit, which
/// keeps the whole CLI in-process testable.
Future<int> runCli(
  List<String> arguments, {
  StringSink? out,
  StringSink? err,
}) async {
  final outSink = out ?? stdout;
  final errSink = err ?? stderr;

  final help = 'help';
  final generateRules = 'generate-rules';
  final show = 'show-example';
  final rules = 'rules';
  final builtin = 'builtin';
  final verbose = 'verbose';
  final version = 'version';
  final about = 'about';
  final dry = 'dry';
  final output = 'output';
  final coverage = 'coverage';
  final perTestCoverage = 'per-test-coverage';
  final writePerTestCoverage = 'write-per-test-coverage';
  final format = 'format';
  final engine = 'engine';
  final quiet = 'quiet';
  final excludeStrings = 'exclude-strings';
  final concurrency = 'concurrency';
  final stallTimeout = 'stall-timeout';
  final sandbox = 'sandbox';
  final selectTests = 'select-tests';
  final untestedPolicy = 'untested-policy';
  final alwaysRunTests = 'always-run-tests';
  final schemata = 'schemata';
  final mode = 'mode';
  final failFastTests = 'fail-fast-tests';
  final bail = 'bail';
  final maxSurvivors = 'max-survivors';
  final cache = 'cache';
  final noCache = 'no-cache';
  final cacheReadOnly = 'cache-read-only';
  final resume = 'resume';
  final allowLocalFull = 'allow-local-full';
  final changedSince = 'changed-since';

  final shardFlag = 'shard';
  final deterministic = 'deterministic';

  final parser = ArgParser()
    ..addFlag(
      help,
      abbr: 'h',
      help: 'Displays a description of the program',
      negatable: false,
    )
    ..addFlag(
      version,
      help: 'Prints the version',
      negatable: false,
      defaultsTo: false,
    )
    ..addFlag(
      about,
      help: 'Prints information about the application and the licenses of its dependencies',
      negatable: false,
      defaultsTo: false,
    )
    ..addFlag(
      builtin,
      abbr: 'b',
      help: 'Add the builtin rule set',
      negatable: true,
      defaultsTo: true,
    )
    ..addFlag(
      show,
      abbr: 's',
      help: 'Prints a XML file to the console with every possible option',
      negatable: false,
    )
    ..addFlag(
      generateRules,
      abbr: 'g',
      help: 'Prints the builtin rule set as XML string',
      negatable: false,
    )
    ..addFlag(
      verbose,
      abbr: 'v',
      help: 'Verbose output',
      negatable: false,
      defaultsTo: false,
    )
    ..addFlag(
      quiet,
      abbr: 'q',
      help: 'Suppress output to console. Overrides verbose.',
      negatable: false,
      defaultsTo: false,
    )
    ..addFlag(
      dry,
      abbr: 'd',
      help: 'Dry run - loads the configuration and counts the possible mutations in all files, but runs no tests',
      negatable: false,
      defaultsTo: false,
    )
    ..addOption(
      output,
      abbr: 'o',
      help: 'Sets the output directory',
      valueHelp: 'directory',
      defaultsTo: 'mutation-test-report',
    )
    ..addOption(
      coverage,
      abbr: 'c',
      help: 'Provides the coverage information of your test suites to speed up the mutation test run',
      valueHelp: 'path to lcov.info',
    )
    ..addOption(
      perTestCoverage,
      help: 'Provides the per-test coverage index (JSON) so every mutant runs only the test files executing its line, ordered by past kills and duration. Lines without recorded tests run the file-level suite',
      valueHelp: 'path to per-test coverage json',
    )
    ..addOption(
      writePerTestCoverage,
      help: 'Writes the updated per-test coverage index (recorded kills and durations) to the given file when the run ends',
      valueHelp: 'path to per-test coverage json',
    )
    ..addFlag(
      excludeStrings,
      help:
          '(experimental) exclude strings without interpolation from the test',
      negatable: false,
      defaultsTo: false,
    )
    ..addOption(
      concurrency,
      abbr: 'j',
      help: 'Number of mutations that run in parallel. Use "auto" for the number of processors on this machine.',
      valueHelp: 'N or auto',
      defaultsTo: '1',
    )
    ..addOption(
      stallTimeout,
      help:
          'Abort the run and report a stall if it goes silent (no progress, '
          'no child process, no output) for this many seconds. Default: 120.',
      valueHelp: 'SECONDS',
      defaultsTo: '120',
    )
    ..addFlag(
      sandbox,
      help: 'Run every mutation in an isolated copy of the project instead of the working tree',
      negatable: false,
      defaultsTo: false,
    )
    ..addFlag(
      schemata,
      help: '(experimental) inject all mutants of a file at once and switch them at runtime by setting MUTATION_TEST_ACTIVE_ID - saves the recompilation per mutant',
      negatable: false,
      defaultsTo: false,
    )
    ..addOption(
      mode,
      help: 'Sets the execution mode',
      allowed: ['classic', 'schemata'],
      defaultsTo: 'classic',
    )
    ..addFlag(
      failFastTests,
      help: 'Stop a test command as soon as a test fails. Adds --fail-fast and streams the json events of dart/flutter test commands',
      negatable: true,
      defaultsTo: false,
    )
    ..addFlag(
      bail,
      abbr: 'B',
      help: 'Stop the mutation test run after the first surviving mutant (same as --max-survivors 1)',
      negatable: false,
      defaultsTo: false,
    )
    ..addOption(
      maxSurvivors,
      help: 'Stop the mutation test run after N surviving mutants',
      valueHelp: 'N',
    )
    ..addOption(
      cache,
      help: 'Enables the content-addressed mutant result cache in the given directory',
      valueHelp: 'directory',
    )
    ..addFlag(
      noCache,
      help: 'Disables the mutant result cache',
      negatable: false,
      defaultsTo: false,
    )
    ..addFlag(
      cacheReadOnly,
      help: 'Reads the mutant result cache but never writes new entries',
      negatable: false,
      defaultsTo: false,
    )
    ..addOption(
      resume,
      help: 'Resumes an interrupted run from the given checkpoint journal',
      valueHelp: 'file',
    )
    ..addFlag(
      allowLocalFull,
      help:
          'Explicitly permits a full local mutation run for this invocation only. '
          'Automation must use --changed-since instead; never enable this by default.',
      negatable: false,
      defaultsTo: false,
    )
    ..addOption(
      changedSince,
      help:
          'Runs only files changed since this Git ref, including working-tree '
          'and untracked files. This is the default local automation path.',
      valueHelp: 'ref',
    )
    ..addOption(
      format,
      abbr: 'f',
      help: 'Sets the report file format',
      allowed: ['html', 'md', 'xml', 'junit', 'xunit', 'json', 'all', 'none'],
      defaultsTo: 'html',
    )
    ..addOption(
      engine,
      help: 'Selects the mutation engine for Dart source files: regex (text replacements, default) or ast (AST aware mutations that skip comments, annotations and string literals) or ast-resolved (AST mutations filtered with static types via AnalysisContextCollection so uncompilable mutants are not produced)',
      allowed: ['regex', 'ast', 'ast-resolved'],
      defaultsTo: 'regex',
    )
    ..addOption(
      selectTests,
      help: 'Static Dart test selection. "imports" runs only the test files that transitively import the mutated file',
      allowed: ['none', 'imports'],
      defaultsTo: 'none',
    )
    ..addOption(
      untestedPolicy,
      help: 'What to do when no test depends on a mutated file: run the full suite or skip it and report the mutation as uncovered',
      allowed: ['full-suite', 'skip'],
      defaultsTo: 'full-suite',
    )
    ..addMultiOption(
      alwaysRunTests,
      help: 'Test file globs that are always run (e.g. integration tests)',
      valueHelp: 'glob',
    )
    ..addOption(
      shardFlag,
      help: 'Runs only the slice of the mutant plan for shard <index> of <total> (e.g. "2/8") so a mutation run can be split across CI jobs',
      valueHelp: 'index/total',
    )
    ..addFlag(
      deterministic,
      help: 'Renders machine-readable reports with normalized volatile fields (timestamps, hostname, elapsed times) for byte-identical output',
      negatable: false,
      defaultsTo: false,
    )
    ..addMultiOption(
      rules,
      abbr: 'r',
      help: 'Load the rules from the given XML Document',
      valueHelp: 'path to XML file',
    );

  int printUsage(ArgParser parser, [int exitCode = 0]) {
    errSink.writeln('''
Usage : mutation-test <options> <input xml or source files...>  
Options:''');
    errSink.writeln(parser.usage);
    return exitCode;
  }

  int handleCommandLineError(ArgParser parser, [String errorMessage = '']) {
    if (errorMessage != '') {
      errSink.writeln(
        'Error while parsing command line arguments:\n  $errorMessage',
      );
    }
    return printUsage(parser, 2);
  }

  int handleProcessingError(String errorMessage) {
    errSink.writeln('Error while processing:\n  $errorMessage');
    return 2;
  }

  void printHelp(ArgParser parser) {
    outSink.writeln('''
Usage : mutation-test <options> <input xml or source files...>  
A program that mutates your source code and verifies that the test commands
specified in the input xml files are sensitive to those changes. Mutations
are done as simple text replacements with regular expressions, so any text
file can be mutated. Once one of the files has been mutated, all provided
test commands are run as a separate process. The exit code of these
commands is used to verify that the mutation was detected. If all tests
return the expected return value, then the mutation was undetected and is
added to the results. After all mutations were done, the results will be 
written to the terminal and a report file is generated.
mutation-test is free software, as in "free beer" and "free speech".

mutation-test contains a set of builtin rules, that allow you to start 
testing right away. However, all rules defining the behavior of this program
can be customized. They are defined in XML documents, and you can change:
  - input files and whitelist lines for mutations
  - compile/test commands, expected return codes and timeouts
  - provide exclusion zones via regular expressions
  - mutation rules as simple text replacement or via regular
    expressions including capture groups
  - the quality gate and quality ratings
You can view a complete example with every possible XML element parsed by 
this program by invoking "mutation-test -s". This will print a XML document to
the standard output. The displayed document also contains comments explaining
the syntax of the XML file. You can provide multiple input documents for a 
single program start. The inputs are split into three categories:
  - xml rules documents: The mutation rules for all other files are parsed
    from these documents and added globally. Rules are specified via "--rules".
  - xml documents: These files will be parsed like the rules documents, but
    anything defined in them applies only inside this document. 
  - all other input files
If a rules file is provided via the command line flag "--rules", then the
builtin rules are disabled, unless you specifically add them by passing "-b".
You can provide as many rule sets as you like, and all of them will be added
globally. The rest of the input files is processed individually. If the file 
extension is ".xml", then the file will be parsed like an additional rules file.
However, this document must have a <files> element that lists all mutation
targets. Any other file is interpreted as mutation target and processed with 
the rules from the documents provided via "--rules". 

The rules documents and the input xml files use the same syntax, so both 
files may define mutation rules, inputs, exclusions or test commands.
However, a quality threshold may only be defined once. 

The engine can be selected per run with `--engine=ast` (AST aware, skips
comments, annotations and string literals) or the default `--engine=regex`.
By default a local run without a scope is refused: pass `--changed-since <ref>`
to run only files changed since a Git ref, or `--allow-local-full` for one
deliberate full run; both are required for local automation, and GitHub Actions
is exempted automatically.

Exit codes: `0` all mutations were detected (threshold met), `1` the quality
gate failed (a mutation survived or the rating is below threshold), `2` usage,
configuration or processing error.


Options:''');
    outSink.writeln(parser.usage);
  }

  void printExample() {
    outSink.writeln(fullXMLFile());
  }

  void printExampleRules() {
    outSink.writeln(builtinMutationRules());
  }

  void printVersion() {
    outSink.writeln(mutationTestVersion());
  }

  void printAbout() {
    printVersion();
    outSink.writeln(createLicenseText());
  }

  late ArgResults argResults;
  try {
    argResults = parser.parse(arguments);
  } catch (e) {
    return handleCommandLineError(parser, e.toString());
  }

  if (argResults[version] as bool) {
    printVersion();
    return 0;
  }
  if (argResults[about] as bool) {
    printAbout();
    return 0;
  }
  if (argResults[help] as bool) {
    printVersion();
    printHelp(parser);
    return 0;
  }
  if (argResults[show] as bool) {
    printExample();
    return 0;
  }
  if (argResults[generateRules] as bool) {
    printExampleRules();
    return 0;
  }

  final reportFormatStr = argResults[format] as String;
  var fmt = ReportFormat.NONE;
  if (reportFormatStr == 'html') {
    fmt = ReportFormat.HTML;
  } else if (reportFormatStr == 'md') {
    fmt = ReportFormat.MARKDOWN;
  } else if (reportFormatStr == 'xml') {
    fmt = ReportFormat.XML;
  } else if (reportFormatStr == 'junit') {
    fmt = ReportFormat.JUNIT;
  } else if (reportFormatStr == 'xunit') {
    fmt = ReportFormat.XUNIT;
  } else if (reportFormatStr == 'json') {
    fmt = ReportFormat.JSON;
  } else if (reportFormatStr == 'none') {
    fmt = ReportFormat.NONE;
  } else if (reportFormatStr == 'all') {
    fmt = ReportFormat.ALL;
  } else {
    errSink.writeln('Unsupported output format: $reportFormatStr');
    return printUsage(parser, 2);
  }

  final ruleDocuments = argResults[rules] as List<String>;
  var isVerbose = argResults[verbose] as bool;
  final isQuiet = argResults[quiet] as bool;

  if (isQuiet) {
    isVerbose = false;
  }

  final concurrencyValue = parseConcurrency(argResults[concurrency] as String);
  if (concurrencyValue == null) {
    return handleCommandLineError(
      parser,
      'Invalid value for --concurrency: "${argResults[concurrency]}" (expected an integer >= 1 or "auto")',
    );
  }
  final stallSeconds = int.tryParse(argResults[stallTimeout] as String? ?? '');
  if (stallSeconds == null || stallSeconds <= 0) {
    return handleCommandLineError(
      parser,
      '--$stallTimeout must be a positive integer of seconds, '
      'got "${argResults[stallTimeout]}"',
    );
  }
  final stallDuration = Duration(seconds: stallSeconds);

  Shard? shardSelection;
  try {
    shardSelection = Shard.parse(argResults[shardFlag] as String?);
  } on MutationError catch (e) {
    return handleCommandLineError(parser, e.toString());
  }

  final addBuiltin =
      (ruleDocuments.isNotEmpty &&
          argResults.wasParsed(builtin) &&
          (argResults[builtin] as bool)) ||
      (ruleDocuments.isEmpty && (argResults[builtin] as bool));
  final selection = argResults[selectTests] == 'imports'
      ? TestSelection.imports
      : TestSelection.none;
  final policy = argResults[untestedPolicy] == 'skip'
      ? UntestedPolicy.skip
      : UntestedPolicy.fullSuite;
  final alwaysRun = argResults[alwaysRunTests] as List<String>;
  final useSchemata =
      (argResults[schemata] as bool) || argResults[mode] == 'schemata';
  if (useSchemata && (concurrencyValue > 1 || (argResults[sandbox] as bool))) {
    return handleCommandLineError(
      parser,
      '--schemata / --mode=schemata cannot be combined with --concurrency > 1 or --sandbox',
    );
  }
  int? survivorLimit;
  final maxSurvivorsValue = argResults[maxSurvivors] as String?;
  if (maxSurvivorsValue != null) {
    survivorLimit = int.tryParse(maxSurvivorsValue);
    if (survivorLimit == null || survivorLimit <= 0) {
      return handleCommandLineError(
        parser,
        '--$maxSurvivors must be a positive integer',
      );
    }
  } else if (argResults[bail] as bool) {
    survivorLimit = 1;
  }
  var foundAll = true;
  try {
    final mutations = MutationTest(
      argResults.rest,
      argResults[output] as String,
      isVerbose,
      argResults[dry] as bool,
      fmt,
      ruleFiles: ruleDocuments,
      builtinRules: addBuiltin,
      quiet: isQuiet,
      coverage: argResults[coverage] as String?,
      perTestCoverage: argResults[perTestCoverage] as String?,
      writePerTestCoverage: argResults[writePerTestCoverage] as String?,
      excludeStrings: argResults[excludeStrings] as bool,
      concurrency: concurrencyValue,
      stallWindow: stallDuration,
      sandbox: argResults[sandbox] as bool,
      selectTests: selection,
      untestedPolicy: policy,
      alwaysRunTests: alwaysRun,
      schemata: useSchemata,
      shard: shardSelection,
      deterministic: argResults[deterministic] as bool,
      engine: switch (argResults[engine] as String?) {
        'ast' => MutationEngine.ast,
        'ast-resolved' => MutationEngine.astResolved,
        _ => MutationEngine.regex,
      },
      engineExplicit: argResults.wasParsed(engine),
      failFastTests: argResults[failFastTests] as bool,
      maxSurvivors: survivorLimit,
      cacheDirectory: (argResults[noCache] as bool)
          ? null
          : argResults[cache] as String?,
      cacheReadOnly: argResults[cacheReadOnly] as bool,
      resumeFile: argResults[resume] as String?,
      allowLocalFull: argResults[allowLocalFull] as bool,
      changedSince: argResults[changedSince] as String?,
    );

    final signalSubscriptions = registerAbortHandlers(mutations, out: outSink);
    try {
      foundAll = await mutations.runMutationTest();
    } finally {
      // The watchers live exactly as long as the run: a cancelled run, a
      // thrown error or a completed sweep must not leak a listener (a second
      // in-process run would stack a duplicate abort notice) (MT-07).
      for (final subscription in signalSubscriptions) {
        await subscription.cancel();
      }
    }
  } on MutationStallError catch (e) {
    errSink.writeln(
      'Mutation run stalled: ${e.report.lastMutant ?? '-'} '
      '(${e.report.phase ?? '-'}); silent for ${e.report.silentFor.inSeconds}s '
      'exceeds the ${e.report.window.inSeconds}s window. Killed the run.',
    );
    return 1;
  } catch (e, stackTrace) {
    return handleProcessingError('$e\n$stackTrace');
  }
  if (argResults[dry] as bool) {
    // --dry is a read-only census: it executes no tests, so every planned
    // mutant reports Undetected by construction and foundAll is false by
    // design. A census that completes is success; the quality gate must not
    // apply to it (issue #91).
    //
    // Exit-code contract (consumed by zuraffa_mutation_gate):
    // - `--dry` census that completes exits 0 (this branch);
    // - a live run exits 1 when any mutant survived (`!foundAll`);
    // - configuration and IO errors exit 2 via handleProcessingError.
    return 0;
  }
  if (!foundAll) {
    return 1;
  }
  return 0;
}

/// Registers the signal handlers that abort [mutations].
///
/// SIGINT is always handled; SIGTERM (sent by CI runners, container
/// runtimes and process supervisors) is additionally watched on POSIX,
/// because it cannot be watched on Windows. The interrupt notice goes to
/// [out] (default: [stdout]).
List<StreamSubscription<ProcessSignal>> registerAbortHandlers(
  MutationTest mutations, {
  StringSink? out,
}) {
  final outSink = out ?? stdout;
  final subscriptions = <StreamSubscription<ProcessSignal>>[
    ProcessSignal.sigint.watch().listen((signal) {
      outSink.writeln('\nReceived system interrupt!');
      mutations.abortMutationTest();
    }),
  ];
  if (!Platform.isWindows) {
    subscriptions.add(
      ProcessSignal.sigterm.watch().listen((signal) {
        outSink.writeln('\nReceived SIGTERM!');
        mutations.abortMutationTest();
      }),
    );
  }
  return subscriptions;
}
