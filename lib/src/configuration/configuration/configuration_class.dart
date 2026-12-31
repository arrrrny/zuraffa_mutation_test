part of '../configuration.dart';

/// Reads the xml configuration file
class Configuration implements TestSelectionHost {
  /// Fallback per-command timeout for `<command>` entries that omit the
  /// `timeout` attribute. Without it `cmd.timeout` stays null and the engine
  /// waits forever for a hung test — an unbounded 0-CPU stall (issue #105).
  static const Duration _defaultCommandTimeout = Duration(seconds: 600);

  /// Timeout applied to commands that omit the `timeout` attribute. Overridable
  /// via the root `default-timeout-seconds` attribute.
  Duration defaultCommandTimeout = _defaultCommandTimeout;

  /// The list of source files that will be mutated
  List<TargetFile> files;

  /// The list of path patterns that exclude files starting with the pattern
  ///
  /// May contain * to match anything in the current directory or ** to match anything.
  List<PathMatcher> excludedPaths;

  /// The mutation rules added from the rules
  List<Mutation> mutations;

  /// The commands to execute to detect mutations
  @override
  List<Command> commands;

  /// The default test selection for commands without their own attribute.
  @override
  TestSelection selectTests = TestSelection.none;

  /// What to do when no test statically depends on a mutated file.
  @override
  UntestedPolicy untestedPolicy = UntestedPolicy.fullSuite;

  /// Test files that are always run, regardless of the import graph.
  @override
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

  /// When set (and not `.`), [inferCommandsIfEmpty] reads `pubspec.yaml` under
  /// this root instead of the working directory. Null or `.` keeps the
  /// historical CWD-relative behavior untouched.
  String? projectRoot;

  Configuration(this.system, this.dry, {this.projectRoot})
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

  /// `pubspec.yaml` under [projectRoot] when one is set, else the CWD-relative
  /// default. The separator is `/` to match [canonicalPath] and the native
  /// file APIs, which accept `/` on every platform.
  String get _pubspecPath {
    final root = projectRoot;
    if (root == null || root == '.') return 'pubspec.yaml';
    final base = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
    return '$base/pubspec.yaml';
  }

  /// Where [_pubspecPath] lives, for the not-found message.
  String get _location => (projectRoot == null || projectRoot == '.')
      ? 'the current working directory'
      : 'the project root';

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
    final path = _pubspecPath;
    if (!system.fileExists(path)) {
      system.writeLine(
        'Failed to detect test commands: no "$path" found in $_location!',
      );
      return;
    }
    final pubSpec = system.readFile(path);
    // Infer if we should use flutter test by checking for the strings "flutter:" and "sdk: flutter"
    // see https://docs.flutter.dev/tools/pubspec
    // Commented-out lines (`# flutter:` / `#   sdk: flutter`) are stripped
    // first: a pubspec that merely mentions Flutter in a comment is a Dart
    // project, and `flutter` would then fail on a non-Flutter checkout.
    final uncommented = pubSpec
        .split('\n')
        .map((line) => line.replaceFirst(RegExp(r'#.*$'), ''))
        .join('\n');
    if (RegExp(r'^\s*flutter:[ \t]*$', multiLine: true).hasMatch(uncommented) &&
        RegExp(
          r'^\s*sdk:[ \t]*flutter\b',
          multiLine: true,
        ).hasMatch(uncommented)) {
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
    cmd.timeout = defaultCommandTimeout;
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
    final version = double.tryParse(str);
    if (version == null) {
      throw MutationError('Configuration file version "$str" is not a number!');
    }
    if (version != 1.0 && version != 1.1 && version != 1.2) {
      throw MutationError(
        'Configuration file version not supported! version="$str" is not one of [1.0, 1.1, 1.2]',
      );
    }
    system.verboseWriteLine('- configuration file version $str');

    final defaultTimeout = root.getAttribute('default-timeout-seconds');
    if (defaultTimeout != null) {
      final parsed = int.tryParse(defaultTimeout);
      if (parsed == null || parsed <= 0) {
        throw MutationError(
          'The default-timeout-seconds attribute of <mutations> must be a '
          'positive integer, got "$defaultTimeout"!',
        );
      }
      defaultCommandTimeout = Duration(seconds: parsed);
    }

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
    for (var element in root.findElements(type)) {
      functor(element);
    }
  }
}
