// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:xml/xml.dart' as xml;
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/local_scope_policy.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/reports/ratings.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
part 'xml_parser.dart';

/// A structure holding the information about the mutation input.
class TargetFile {
  final String path;
  final List<Range> whitelist;
  TargetFile(this.path, List<Range> whitelist)
    : whitelist = List.unmodifiable(whitelist);
}

/// Reads the xml configuration file
class Configuration {
  /// The list of source files that will be mutated
  List<TargetFile> files;

  /// The list of path patterns that exclude files starting with the pattern
  ///
  /// May contain * to match anything in the current directory or ** to match anything.
  List<PathMatcher> excludedPaths;

  /// The mutation rules added from the rules
  List<Mutation> mutations;

  /// The commands to execute to detect mutations
  List<Command> commands;

  /// The default test selection for commands without their own attribute.
  TestSelection selectTests = TestSelection.none;

  /// What to do when no test statically depends on a mutated file.
  UntestedPolicy untestedPolicy = UntestedPolicy.fullSuite;

  /// Test files that are always run, regardless of the import graph.
  List<PathMatcher> alwaysRunTests = [];

  /// Enables test level early termination for all commands that do not
  /// override it. Set from the command line.
  bool failFastTests = false;

  /// Lists the excluded sections in files
  List<Range> exclusions;

  /// The mutation engine selected for Dart source files.
  MutationEngine engine = MutationEngine.regex;

  /// The scope authorization shared by primary and sandbox test runners.
  MutationScopeDecision? scopeDecision;

  /// The AST mutation rules, populated when the AST engine is active.
  List<Mutation> astMutations = [];

  /// AST rule ids disabled through `<engine>` elements.
  final Set<String> disabledAstRules = {};

  /// Adds the builtin AST rules that were not disabled.
  void addAstBuiltinRules() {
    astMutations.addAll(
      createAstMutations(
        firstIndex: astMutations.length,
        disabledRules: disabledAstRules,
      ),
    );
  }

  Ratings ratings;
  bool dry;
  bool topLevelFound = false;
  SystemInteractions system;

  Configuration(this.system, this.dry)
    : files = [],
      excludedPaths = [],
      mutations = [],
      commands = [],
      exclusions = [],
      ratings = Ratings();

  /// Constructs the configuration from an xml file in [path]
  Configuration.fromFile(String path, this.system, this.dry)
    : files = [],
      excludedPaths = [],
      mutations = [],
      commands = [],
      exclusions = [],
      ratings = Ratings() {
    addRulesFromFile(path);
  }

  /// Add all rules from [path]
  void addRulesFromFile(String path) {
    system.verboseWriteLine('Processing $path');
    final contents = system.readFile(path);
    parseXMLString(contents);
  }

  /// Parses an XML string with the given [contents]
  void parseXMLString(String contents) {
    topLevelFound = false;
    final document = xml.XmlDocument.parse(contents);
    for (var element in document.findAllElements('mutations')) {
      _processTopLevel(this, element);
    }
    if (!topLevelFound) {
      throw MutationError('Could not find xml element <mutations>');
    }
    _removeExcludedSourceFiles(this);
  }

  /// Tries to infer validation commands if no commands are present.
  ///
  /// The method will check if a pubspec.yaml file is found in the current directory.
  /// If there is one, it will check if flutter test or dart test should be used by
  /// checking if the file contains .
  void inferCommandsIfEmpty() {
    if (commands.isNotEmpty) {
      return;
    }
    system.verboseWriteLine('Trying to detect test commands...');
    const path = 'pubspec.yaml';
    if (!system.fileExists(path)) {
      system.writeLine(
        'Failed to detect test commands: no "$path" found in the current working directory!',
      );
      return;
    }
    final pubSpec = system.readFile(path);
    // Infer if we should use flutter test by checking for the strings "flutter:" and "sdk: flutter"
    // see https://docs.flutter.dev/tools/pubspec
    if (pubSpec.contains('flutter:') &&
        pubSpec.contains(RegExp(r'sdk:[ \t]*flutter'))) {
      system.verboseWriteLine(
        'Assuming a flutter project based on the contents of "$path". Using "flutter test".',
      );
      _addInferredCommand('flutter test', 'flutter', ['test']);
    } else {
      system.verboseWriteLine(
        'Assuming a dart project based on the contents of "$path". Using "dart test".',
      );
      _addInferredCommand('dart test', 'dart', ['test']);
    }
  }

  void _addInferredCommand(String text, String program, List<String> args) {
    final cmd = Command(text, program, args);
    cmd.expectedReturnValue = 0;
    cmd.group = 'test';
    cmd.timeout = Duration(seconds: 60);
    cmd.directory = '.';
    commands.add(cmd);
  }

  /// Checks if the configuration is valid.
  /// That means at least one input file, one test command and
  /// one mutation rule.
  void validate() {
    if ((files.isEmpty) ||
        (mutations.isEmpty && astMutations.isEmpty) ||
        commands.isEmpty) {
      throw MutationError(
        'At least one entry in the configuration for each of the following elements is needed:\n'
        'files: ${files.length} mutation rules: ${mutations.length + astMutations.length} verification commands: ${commands.length}',
      );
    }
    ratings.sanitize();
  }
}
