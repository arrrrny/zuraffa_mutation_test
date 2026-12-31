part of '../configuration.dart';

/// Parsers for the rule / command / exclusion / threshold XML elements.
///
/// Moved verbatim out of `configuration_class.dart` (pure structural split,
/// no logic change) to keep that file within the repository's 600-LOC ceiling.
/// Library-private: the extension and its members stay private to this library.
extension _ConfigurationParsers on Configuration {
  /// Parses an `<engine mode="..."/>` element and its optional `<rule>` children.
  void _parseEngine(xml.XmlElement element) {
    final mode = element.getAttribute('mode');
    if (mode == null) {
      throw MutationError(
        '<engine> needs a mode attribute ("regex", "ast" or "ast-resolved")!',
      );
    }
    if (mode == 'regex') {
      engine = MutationEngine.regex;
    } else if (mode == 'ast') {
      engine = MutationEngine.ast;
    } else if (mode == 'ast-resolved') {
      engine = MutationEngine.astResolved;
    } else {
      throw MutationError(
        'Unsupported <engine> mode "$mode"! Use "regex", "ast" or "ast-resolved".',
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
      if (!system.directoryExists(pattern.directoryBeforeFirstWildcard)) {
        throw MutationError(
          'Input directory "${pattern.directoryBeforeFirstWildcard}" not found!',
        );
      }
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
      try {
        patterns.add(RegExp(pat));
      } on FormatException catch (e) {
        throw MutationError('Invalid <matching> pattern "$pat": ${e.message}');
      }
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
    final parsedFailure = double.tryParse(failure);
    if (parsedFailure == null) {
      throw MutationError(
        'The failure attribute of <threshold> must be a number, got "$failure"!',
      );
    }
    ratings.failure = parsedFailure;

    _processXMLNode(element, 'rating', (el) {
      final lowerBound = el.getAttribute('over');
      final name = el.getAttribute('name');
      if (lowerBound == null || name == null) {
        throw MutationError(
          '<rating> needs attributes "over" and "name" - got $lowerBound, $name',
        );
      }
      final parsedOver = double.tryParse(lowerBound);
      if (parsedOver == null) {
        throw MutationError(
          'The over attribute of <rating> must be a number, got "$lowerBound"!',
        );
      }
      ratings.addRating(parsedOver, name);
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
    final beginNum = int.tryParse(begin);
    final endNum = int.tryParse(end);
    if (beginNum == null || endNum == null) {
      throw MutationError(
        'The begin/end attributes of <lines> must be integers, got "$begin" / "$end"!',
      );
    }
    if (beginNum <= 0 || endNum <= 0) {
      throw MutationError(
        'The begin/end attributes of <lines> must be positive (begin=$beginNum, end=$endNum)!',
      );
    }
    if (endNum < beginNum) {
      throw MutationError(
        'The end attribute of <lines> must not be before begin (begin=$beginNum, end=$endNum)!',
      );
    }
    return LineRange(beginNum, endNum);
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
    try {
      return RegExp(pattern, multiLine: true, dotAll: dotMatchesNewlines);
    } on FormatException catch (e) {
      throw MutationError('Invalid <regex> pattern "$pattern": ${e.message}');
    }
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
      final parsed = int.tryParse(timeout);
      if (parsed == null || parsed <= 0) {
        throw MutationError(
          'The timeout attribute of a <command> must be a positive integer, got "$timeout"!',
        );
      }
      cmd.timeout = Duration(seconds: parsed);
    } else {
      // Bound commands that omit `timeout`: leaving it null made the engine
      // wait forever for a hung test (unbounded 0-CPU stall, issue #105).
      cmd.timeout = defaultCommandTimeout;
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
