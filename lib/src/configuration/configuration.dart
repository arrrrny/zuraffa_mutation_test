// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:xml/xml.dart' as xml;
import 'package:zuraffa_mutation_test/src/core/ast_mutation.dart';
import 'package:zuraffa_mutation_test/src/core/local_scope_policy.dart';
import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:zuraffa_mutation_test/src/reports/ratings.dart';
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';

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

  /// Removes all input source files from the target file list
  /// that were explicitly excluded in the rules file.
  void _removeExcludedSourceFiles() {
    for (final excluded in excludedPaths) {
      files.removeWhere((element) {
        if (excluded.matches(element.path)) {
          system.verboseWriteLine('Excluding file: $excluded');
          return true;
        }
        return false;
      });
    }
  }

  /// Parses an XML string with the given [contents]
  void parseXMLString(String contents) {
    topLevelFound = false;
    final document = xml.XmlDocument.parse(contents);
    for (var element in document.findAllElements('mutations')) {
      _processTopLevel(element);
    }
    if (!topLevelFound) {
      throw MutationError('Could not find xml element <mutations>');
    }
    _removeExcludedSourceFiles();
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

  void _processTopLevel(xml.XmlElement root) {
    final str = root.getAttribute('version');
    topLevelFound = true;
    if (str == null) {
      throw MutationError(
        'No version attribute found in xml element <mutations>!',
      );
    }
    final double version = double.parse(str);
    if (version != 1.0 && version != 1.1 && version != 1.2) {
      throw MutationError(
        'Configuration file version not supported! version="$str" is not one of [1.0, 1.1, 1.2]',
      );
    }
    system.verboseWriteLine('- configuration file version $str');

    _processXMLNode(root, 'files', (xml.XmlElement el) {
      _processXMLNode(el, 'file', _addFile);
    });

    _processXMLNode(root, 'directories', (xml.XmlElement el) {
      _processXMLNode(el, 'directory', _addDirectory);
    });
    system.verboseWriteLine(' ${files.length} input files');

    _processXMLNode(root, 'engine', _parseEngine);

    _processXMLNode(root, 'rules', (xml.XmlElement el) {
      _processXMLNode(el, 'literal', _addLiteralRule);
      _processXMLNode(el, 'regex', _addRegexRule);
    });
    system.verboseWriteLine(' ${mutations.length} mutation rules');

    _processXMLNode(root, 'exclude', (xml.XmlElement el) {
      _processXMLNode(el, 'token', _addTokenRange);
      _processXMLNode(el, 'lines', _addLineRange);
      _processXMLNode(el, 'regex', (el) {
        exclusions.add(RegexRange(_parseRegEx(el)));
      });
      _processXMLNode(el, 'file', (el) => _addExcludedPath(el, false));
      _processXMLNode(el, 'directory', (el) => _addExcludedPath(el, true));
    });
    system.verboseWriteLine(' ${exclusions.length} exclusion rules');

    _processXMLNode(root, 'commands', (xml.XmlElement el) {
      _processXMLNode(el, 'command', _addCommand);
    });
    system.verboseWriteLine(
      ' ${commands.length} commands will be executed to detect mutations',
    );

    _processXMLNode(root, 'threshold', _parseThreshold);
  }

  void _processXMLNode(
    xml.XmlElement root,
    String type,
    void Function(xml.XmlElement) functor,
  ) {
    for (var element in root.findAllElements(type)) {
      functor(element);
    }
  }

  /// Parses an `<engine mode="..."/>` element and its optional `<rule>` children.
  void _parseEngine(xml.XmlElement element) {
    final mode = element.getAttribute('mode');
    if (mode == null) {
      throw MutationError(
        '<engine> needs a mode attribute ("regex" or "ast")!',
      );
    }
    if (mode == 'regex') {
      engine = MutationEngine.regex;
    } else if (mode == 'ast') {
      engine = MutationEngine.ast;
    } else {
      throw MutationError(
        'Unsupported <engine> mode "$mode"! Use "regex" or "ast".',
      );
    }
    _processXMLNode(element, 'rule', _parseAstRuleToggle);
  }

  /// Parses a `<rule id="..." enabled="true|false"/>` AST rule toggle.
  void _parseAstRuleToggle(xml.XmlElement element) {
    final id = element.getAttribute('id');
    if (id == null) {
      throw MutationError(
        'Every <rule> inside <engine> needs an id attribute!',
      );
    }
    if (!astRuleDefinitions.any((rule) => rule.id == id)) {
      throw MutationError(
        'Unknown AST rule id "$id"!\n'
        'Known rules: ${astRuleDefinitions.map((rule) => rule.id).join(', ')}',
      );
    }
    final enabled = element.getAttribute('enabled');
    if (enabled == null || enabled == 'true') {
      disabledAstRules.remove(id);
    } else if (enabled == 'false') {
      disabledAstRules.add(id);
    } else {
      throw MutationError(
        'The enabled attribute of an AST <rule> must be "true" or "false", got "$enabled"!',
      );
    }
  }

  void _addFile(xml.XmlElement element) {
    final path = element.innerText.trim();
    final whitelist = <Range>[];
    _processXMLNode(element, 'lines', (el) {
      whitelist.add(_parseLineRange(el));
    });
    final pattern = PathMatcher(path, false);
    _addFilesFromPatternToTargetList(pattern, whitelist);
  }

  void _addFilesFromPatternToTargetList(
    PathMatcher pattern, [
    List<Range> whitelist = const <Range>[],
  ]) {
    if (!pattern.hasWildcards) {
      if (!system.fileExists(pattern.path)) {
        throw MutationError('Input file "${pattern.path}" not found!');
      }
      files.add(TargetFile(pattern.path, whitelist));
    } else {
      final allContents = system.listDirectoryContents(
        pattern.directoryBeforeFirstWildcard,
        true,
        [],
      );
      for (final input in allContents) {
        if (pattern.matches(input)) {
          files.add(TargetFile(pattern.normalizePath(input), whitelist));
        }
      }
    }
  }

  void _addExcludedPath(xml.XmlElement element, bool isDirectory) {
    excludedPaths.add(PathMatcher(element.innerText.trim(), isDirectory));
  }

  void _addDirectory(xml.XmlElement element) {
    final path = element.innerText.trim();
    if (!system.directoryExists(path)) {
      throw MutationError('Input directory "$path" not found!');
    }
    final recurseStr = element.getAttribute('recursive');
    final recurse = recurseStr != null && recurseStr == 'true';
    final List<RegExp> patterns = [];
    _processXMLNode(element, 'matching', (el) {
      final pat = el.getAttribute('pattern');
      if (pat == null) {
        throw MutationError(
          '<matching> tokens must have a pattern as attribute!',
        );
      }
      patterns.add(RegExp(pat));
    });
    files.addAll(
      system
          .listDirectoryContents(path, recurse, patterns)
          .map((e) => TargetFile(e, [])),
    );
  }

  void _parseThreshold(xml.XmlElement element) {
    if (ratings.initialized) {
      throw MutationError(
        'There must be only one <threshold> element in the inputs!',
      );
    }
    final failure = element.getAttribute('failure');
    if (failure == null) {
      throw MutationError('<threshold> needs attribute "failure"');
    }
    ratings.failure = double.parse(failure);

    _processXMLNode(element, 'rating', (el) {
      final lowerBound = el.getAttribute('over');
      final name = el.getAttribute('name');
      if (lowerBound == null || name == null) {
        throw MutationError(
          '<rating> needs attributes "over" and "name" - got $lowerBound, $name',
        );
      }
      ratings.addRating(double.parse(lowerBound), name);
    });

    system.verboseWriteLine(' $ratings');
  }

  void _addTokenRange(xml.XmlElement element) {
    var begin = element.getAttribute('begin');
    var end = element.getAttribute('end');
    if (begin == null || end == null) {
      throw MutationError('Every <token> needs a begin and end attribute!');
    }
    if (begin == '\\n') {
      begin = '\n';
    }
    if (end == '\\n') {
      end = '\n';
    }
    if (begin == '\\t') {
      begin = '\t';
    }
    if (end == '\\t') {
      end = '\t';
    }
    exclusions.add(TokenRange(begin, end));
  }

  LineRange _parseLineRange(xml.XmlElement element) {
    final begin = element.getAttribute('begin');
    final end = element.getAttribute('end');
    if (begin == null || end == null) {
      throw MutationError('Every <lines> needs a begin and end attribute!');
    }
    return LineRange(int.parse(begin), int.parse(end));
  }

  void _addLineRange(xml.XmlElement element) {
    exclusions.add(_parseLineRange(element));
  }

  RegExp _parseRegEx(xml.XmlElement element) {
    final pattern = element.getAttribute('pattern');
    if (pattern == null) {
      throw MutationError('Every <regex> needs a pattern!');
    }
    final tmp = element.getAttribute('dotAll');
    final dotMatchesNewlines = tmp != null && tmp == 'true';
    return RegExp(pattern, multiLine: true, dotAll: dotMatchesNewlines);
  }

  /// Parses a &lt;command&gt; token from [element] and adds it to the internal structure.
  void _addCommand(xml.XmlElement element) {
    final original = element.innerText;
    final tokens = _splitCommandLine(original);
    if (tokens.isEmpty) {
      throw MutationError('Received empty text for a <command>');
    }
    final process = tokens[0];
    final args = tokens.sublist(1);
    final cmd = Command(original, process, args);
    final group = element.getAttribute('group');
    if (group != null) {
      cmd.group = group;
    }
    final expected = _parseReturnValue(
      element.getAttribute('expected'),
      'expected',
    );
    final expectedReturn = _parseReturnValue(
      element.getAttribute('expected-return'),
      'expected-return',
    );
    if (expected != null &&
        expectedReturn != null &&
        expected != expectedReturn) {
      throw MutationError(
        'Conflicting return values in <command>: expected="$expected" and expected-return="$expectedReturn"!',
      );
    }
    final parsedExpected = expectedReturn ?? expected;
    if (parsedExpected != null) {
      cmd.expectedReturnValue = parsedExpected;
    }
    final timeout = element.getAttribute('timeout');
    if (timeout != null) {
      cmd.timeout = Duration(seconds: int.parse(timeout));
    }
    final maxMemory = element.getAttribute('max-memory-mb');
    if (maxMemory != null) {
      final parsed = int.tryParse(maxMemory);
      if (parsed == null || parsed <= 0) {
        throw MutationError(
          'The max-memory-mb attribute of a <command> must be a positive integer, got "$maxMemory"!',
        );
      }
      cmd.maxMemoryMb = parsed;
    }
    final stallTimeout = element.getAttribute('test-stall-timeout');
    if (stallTimeout != null) {
      final parsed = int.tryParse(stallTimeout);
      if (parsed == null || parsed <= 0) {
        throw MutationError(
          'The test-stall-timeout attribute of a <command> must be a positive integer, got "$stallTimeout"!',
        );
      }
      cmd.testStallTimeout = Duration(seconds: parsed);
    }
    final selectTests = element.getAttribute('select-tests');
    if (selectTests != null) {
      cmd.selectTests = _parseTestSelection(selectTests);
    }
    final failFast = element.getAttribute('fail-fast');
    if (failFast != null) {
      if (failFast == 'true') {
        cmd.failFast = true;
      } else if (failFast == 'false') {
        cmd.failFast = false;
      } else {
        throw MutationError(
          'The fail-fast attribute of a <command> must be "true" or "false", got "$failFast"!',
        );
      }
    }
    final reporter = element.getAttribute('reporter');
    if (reporter != null) {
      final trimmed = reporter.trim();
      if (trimmed.isEmpty) {
        throw MutationError(
          'The reporter attribute of a <command> must not be empty!',
        );
      }
      cmd.reporter = trimmed;
    }
    final retry = element.getAttribute('retry');
    if (retry != null) {
      final parsed = int.tryParse(retry);
      if (parsed == null || parsed < 0) {
        throw MutationError(
          'The retry attribute of a <command> must be a non negative integer, got "$retry"!',
        );
      }
      cmd.retry = parsed;
    }
    cmd.directory = element.getAttribute('working-directory');
    commands.add(cmd);
  }

  /// Parses the integer value of the return-code [attribute] and rejects
  /// non-numeric text with a [MutationError] instead of a [FormatException].
  int? _parseReturnValue(String? value, String attribute) {
    if (value == null) {
      return null;
    }
    final parsed = int.tryParse(value);
    if (parsed == null) {
      throw MutationError('Invalid $attribute="$value" in <command>!');
    }
    return parsed;
  }

  TestSelection _parseTestSelection(String value) {
    switch (value) {
      case 'none':
        return TestSelection.none;
      case 'imports':
        return TestSelection.imports;
      default:
        throw MutationError(
          'Unsupported select-tests value "$value" - expected one of [none, imports]',
        );
    }
  }

  /// Adds a literal text replacement rule from [element]
  void _addLiteralRule(xml.XmlElement element) {
    final str = element.getAttribute('text');
    if (str == null) {
      throw MutationError('Each <literal> must have a text attribute!');
    }
    final mutation = Mutation(
      mutations.length,
      str,
      id: element.getAttribute('id'),
    );
    for (var child in element.findAllElements('mutation')) {
      final replacement = child.getAttribute('text');
      if (replacement == null) {
        throw MutationError('Each <mutation> must have a text attribute!');
      }
      mutation.replacements.add(LiteralReplacement(replacement));
    }
    if (mutation.replacements.isEmpty) {
      throw MutationError(
        'Each <literal> rule must have at least one <mutation> child!',
      );
    }
    mutations.add(mutation);
  }

  /// Adds a regular expression text replacement rule from [element]
  void _addRegexRule(xml.XmlElement element) {
    final mutation = Mutation(
      mutations.length,
      _parseRegEx(element),
      id: element.getAttribute('id'),
    );
    for (var child in element.findAllElements('mutation')) {
      final replacement = child.getAttribute('text');
      if (replacement == null) {
        throw MutationError('Each <mutation> must have a text attribute!');
      }
      mutation.replacements.add(RegexReplacement(replacement));
    }
    if (mutation.replacements.isEmpty) {
      throw MutationError(
        'Each <regex> rule must have at least one <mutation> child!',
      );
    }
    mutations.add(mutation);
  }
}

/// Splits the text of a &lt;command&gt; element into process and arguments.
///
/// Single quotes, double quotes and backslash escapes keep whitespace inside
/// one token; all other whitespace separates tokens and collapses.
List<String> _splitCommandLine(String input) {
  final tokens = <String>[];
  final current = StringBuffer();
  var inSingleQuotes = false;
  var inDoubleQuotes = false;
  var hasToken = false;
  for (var i = 0; i < input.length; i++) {
    final char = input[i];
    if (inSingleQuotes) {
      if (char == "'") {
        inSingleQuotes = false;
      } else {
        current.write(char);
      }
      continue;
    }
    if (inDoubleQuotes) {
      if (char == '"') {
        inDoubleQuotes = false;
      } else if (char == '\\' &&
          i + 1 < input.length &&
          _doubleQuoteEscapes.contains(input[i + 1])) {
        i++;
        current.write(input[i]);
      } else {
        current.write(char);
      }
      continue;
    }
    if (char == '\\' &&
        i + 1 < input.length &&
        _isBareEscapable(input[i + 1])) {
      i++;
      current.write(input[i]);
      hasToken = true;
    } else if (char == "'") {
      inSingleQuotes = true;
      hasToken = true;
    } else if (char == '"') {
      inDoubleQuotes = true;
      hasToken = true;
    } else if (char.trim().isEmpty) {
      if (hasToken) {
        tokens.add(current.toString());
        current.clear();
        hasToken = false;
      }
    } else {
      current.write(char);
      hasToken = true;
    }
  }
  if (inSingleQuotes || inDoubleQuotes) {
    throw MutationError('Unterminated quote in <command>');
  }
  if (hasToken) {
    tokens.add(current.toString());
  }
  return tokens;
}

/// The characters a bare backslash escapes outside quotes.
///
/// Only whitespace and quotes need escaping to keep an argument together.
/// Everything else stays literal after the backslash, so a Windows path such
/// as `C:\Users\runner\dart.exe` survives the split unchanged (a POSIX shell
/// would eat those backslashes, and with them the path).
bool _isBareEscapable(String char) =>
    char.trim().isEmpty || char == '"' || char == "'";

/// The characters a backslash escapes inside double quotes, mirroring a
/// POSIX shell: before anything else the backslash stays literal, so a
/// quoted regex such as `"matches \d+"` keeps its backslash.
const _doubleQuoteEscapes = {'"', '\\', r'$', '`', '\n'};
