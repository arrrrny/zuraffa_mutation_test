// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

part of 'configuration.dart';

/// Removes all input source files from the target file list
/// that were explicitly excluded in the rules file.
void _removeExcludedSourceFiles(Configuration config) {
  for (final excluded in config.excludedPaths) {
    config.files.removeWhere((element) {
      if (excluded.matches(element.path)) {
        config.system.verboseWriteLine('Excluding file: $excluded');
        return true;
      }
      return false;
    });
  }
}

void _processTopLevel(Configuration config, xml.XmlElement root) {
  final str = root.getAttribute('version');
  config.topLevelFound = true;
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
  config.system.verboseWriteLine('- configuration file version $str');

  _processXMLNode(root, 'files', (xml.XmlElement el) {
    _processXMLNode(
      el,
      'file',
      (xml.XmlElement fileEl) => _addFile(config, fileEl),
    );
  });

  _processXMLNode(root, 'directories', (xml.XmlElement el) {
    _processXMLNode(
      el,
      'directory',
      (xml.XmlElement dirEl) => _addDirectory(config, dirEl),
    );
  });
  config.system.verboseWriteLine(' ${config.files.length} input files');

  _processXMLNode(
    root,
    'engine',
    (xml.XmlElement el) => _parseEngine(config, el),
  );

  _processXMLNode(root, 'rules', (xml.XmlElement el) {
    _processXMLNode(
      el,
      'literal',
      (xml.XmlElement el2) => _addLiteralRule(config, el2),
    );
    _processXMLNode(
      el,
      'regex',
      (xml.XmlElement el2) => _addRegexRule(config, el2),
    );
  });
  config.system.verboseWriteLine(' ${config.mutations.length} mutation rules');

  _processXMLNode(root, 'exclude', (xml.XmlElement el) {
    _processXMLNode(
      el,
      'token',
      (xml.XmlElement el2) => _addTokenRange(config, el2),
    );
    _processXMLNode(
      el,
      'lines',
      (xml.XmlElement el2) => _addLineRange(config, el2),
    );
    _processXMLNode(el, 'regex', (xml.XmlElement el2) {
      config.exclusions.add(RegexRange(_parseRegEx(el2)));
    });
    _processXMLNode(
      el,
      'file',
      (xml.XmlElement el2) => _addExcludedPath(config, el2, false),
    );
    _processXMLNode(
      el,
      'directory',
      (xml.XmlElement el2) => _addExcludedPath(config, el2, true),
    );
  });
  config.system.verboseWriteLine(
    ' ${config.exclusions.length} exclusion rules',
  );

  _processXMLNode(root, 'commands', (xml.XmlElement el) {
    _processXMLNode(
      el,
      'command',
      (xml.XmlElement el2) => _addCommand(config, el2),
    );
  });
  config.system.verboseWriteLine(
    ' ${config.commands.length} commands will be executed to detect mutations',
  );

  _processXMLNode(
    root,
    'threshold',
    (xml.XmlElement el) => _parseThreshold(config, el),
  );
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
void _parseEngine(Configuration config, xml.XmlElement element) {
  final mode = element.getAttribute('mode');
  if (mode == null) {
    throw MutationError('<engine> needs a mode attribute ("regex" or "ast")!');
  }
  if (mode == 'regex') {
    config.engine = MutationEngine.regex;
  } else if (mode == 'ast') {
    config.engine = MutationEngine.ast;
  } else {
    throw MutationError(
      'Unsupported <engine> mode "$mode"! Use "regex" or "ast".',
    );
  }
  _processXMLNode(
    element,
    'rule',
    (xml.XmlElement el) => _parseAstRuleToggle(config, el),
  );
}

/// Parses a `<rule id="..." enabled="true|false"/>` AST rule toggle.
void _parseAstRuleToggle(Configuration config, xml.XmlElement element) {
  final id = element.getAttribute('id');
  if (id == null) {
    throw MutationError('Every <rule> inside <engine> needs an id attribute!');
  }
  if (!astRuleDefinitions.any((rule) => rule.id == id)) {
    throw MutationError(
      'Unknown AST rule id "$id"!\n'
      'Known rules: ${astRuleDefinitions.map((rule) => rule.id).join(', ')}',
    );
  }
  final enabled = element.getAttribute('enabled');
  if (enabled == null || enabled == 'true') {
    config.disabledAstRules.remove(id);
  } else if (enabled == 'false') {
    config.disabledAstRules.add(id);
  } else {
    throw MutationError(
      'The enabled attribute of an AST <rule> must be "true" or "false", got "$enabled"!',
    );
  }
}

void _addFile(Configuration config, xml.XmlElement element) {
  final path = element.innerText.trim();
  final whitelist = <Range>[];
  _processXMLNode(element, 'lines', (el) {
    whitelist.add(_parseLineRange(el));
  });
  final pattern = PathMatcher(path, false);
  _addFilesFromPatternToTargetList(config, pattern, whitelist);
}

void _addFilesFromPatternToTargetList(
  Configuration config,
  PathMatcher pattern, [
  List<Range> whitelist = const <Range>[],
]) {
  if (!pattern.hasWildcards) {
    if (!config.system.fileExists(pattern.path)) {
      throw MutationError('Input file "${pattern.path}" not found!');
    }
    config.files.add(TargetFile(pattern.path, whitelist));
  } else {
    final allContents = config.system.listDirectoryContents(
      pattern.directoryBeforeFirstWildcard,
      true,
      [],
    );
    for (final input in allContents) {
      if (pattern.matches(input)) {
        config.files.add(TargetFile(pattern.normalizePath(input), whitelist));
      }
    }
  }
}

void _addExcludedPath(
  Configuration config,
  xml.XmlElement element,
  bool isDirectory,
) {
  config.excludedPaths.add(PathMatcher(element.innerText.trim(), isDirectory));
}

void _addDirectory(Configuration config, xml.XmlElement element) {
  final path = element.innerText.trim();
  if (!config.system.directoryExists(path)) {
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
  config.files.addAll(
    config.system
        .listDirectoryContents(path, recurse, patterns)
        .map((e) => TargetFile(e, [])),
  );
}

void _parseThreshold(Configuration config, xml.XmlElement element) {
  if (config.ratings.initialized) {
    throw MutationError(
      'There must be only one <threshold> element in the inputs!',
    );
  }
  final failure = element.getAttribute('failure');
  if (failure == null) {
    throw MutationError('<threshold> needs attribute "failure"');
  }
  config.ratings.failure = double.parse(failure);

  _processXMLNode(element, 'rating', (el) {
    final lowerBound = el.getAttribute('over');
    final name = el.getAttribute('name');
    if (lowerBound == null || name == null) {
      throw MutationError(
        '<rating> needs attributes "over" and "name" - got $lowerBound, $name',
      );
    }
    config.ratings.addRating(double.parse(lowerBound), name);
  });

  config.system.verboseWriteLine(' ${config.ratings}');
}

void _addTokenRange(Configuration config, xml.XmlElement element) {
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
  config.exclusions.add(TokenRange(begin, end));
}

LineRange _parseLineRange(xml.XmlElement element) {
  final begin = element.getAttribute('begin');
  final end = element.getAttribute('end');
  if (begin == null || end == null) {
    throw MutationError('Every <lines> needs a begin and end attribute!');
  }
  return LineRange(int.parse(begin), int.parse(end));
}

void _addLineRange(Configuration config, xml.XmlElement element) {
  config.exclusions.add(_parseLineRange(element));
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
void _addCommand(Configuration config, xml.XmlElement element) {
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
  config.commands.add(cmd);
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
void _addLiteralRule(Configuration config, xml.XmlElement element) {
  final str = element.getAttribute('text');
  if (str == null) {
    throw MutationError('Each <literal> must have a text attribute!');
  }
  final mutation = Mutation(
    config.mutations.length,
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
  config.mutations.add(mutation);
}

/// Adds a regular expression text replacement rule from [element]
void _addRegexRule(Configuration config, xml.XmlElement element) {
  final mutation = Mutation(
    config.mutations.length,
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
  config.mutations.add(mutation);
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
