// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/core/paths.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:path/path.dart' as p;

/// The Dart directives of a single file that matter for the import graph.
class DartDirectives {
  /// All import, export and part uris in document order.
  final List<String> dependencies = [];

  /// The part uris declared by this file. They are also in [dependencies].
  final List<String> parts = [];

  /// The library uri this file is a part of (`part of 'uri';`).
  String? partOfUri;

  /// The library name this file is a part of (`part of name;`).
  String? partOfName;

  /// The name of this library (`library name;`).
  String? libraryName;
}

/// Parses the import, export, part and part of directives of a Dart file
/// without executing it.
///
/// Comments and string literals are tokenized away first, so an `import`
/// inside a comment or a string never becomes a dependency. Conditional
/// imports (`import 'a.dart' if (dart.library.io) 'b.dart';`) contribute every
/// candidate uri. Multi-line directives are collected up to their `;`.
DartDirectives parseDartDirectives(String contents) {
  final result = DartDirectives();
  final tokens = _tokenize(contents);
  var braces = 0;
  var statementStart = true;
  var i = 0;
  bool hasNext() => i < tokens.length;
  while (hasNext()) {
    final token = tokens[i];
    if (token.type == _TokenType.punctuation) {
      if (token.text == '{') {
        braces += 1;
        statementStart = false;
      } else if (token.text == '}') {
        braces = braces > 0 ? braces - 1 : 0;
        statementStart = true;
      } else if (token.text == ';') {
        statementStart = true;
      } else if (token.text != '@') {
        statementStart = false;
      }
      i += 1;
      continue;
    }
    if (braces == 0 && token.type == _TokenType.identifier) {
      final word = token.text;
      if (word == 'import' || word == 'export') {
        i += 1;
        i = _collectUris(tokens, i, result.dependencies);
        statementStart = true;
        continue;
      }
      if (word == 'part' && statementStart) {
        i += 1;
        if (hasNext() &&
            tokens[i].type == _TokenType.identifier &&
            tokens[i].text == 'of') {
          i += 1;
          if (hasNext() && tokens[i].type == _TokenType.string) {
            result.partOfUri = tokens[i].text;
            i += 1;
          } else if (hasNext() && tokens[i].type == _TokenType.identifier) {
            result.partOfName = tokens[i].text;
            i += 1;
          }
          i = _skipToSemicolon(tokens, i);
        } else {
          final uris = <String>[];
          i = _collectUris(tokens, i, uris);
          result.parts.addAll(uris);
          result.dependencies.addAll(uris);
        }
        statementStart = true;
        continue;
      }
      if (word == 'library' && statementStart) {
        i += 1;
        if (hasNext() && tokens[i].type == _TokenType.identifier) {
          result.libraryName = tokens[i].text;
          i += 1;
        }
        i = _skipToSemicolon(tokens, i);
        statementStart = true;
        continue;
      }
    }
    statementStart = false;
    i += 1;
  }
  return result;
}

int _collectUris(List<_Token> tokens, int index, List<String> uris) {
  while (index < tokens.length) {
    final token = tokens[index];
    if (token.type == _TokenType.punctuation && token.text == ';') {
      return index + 1;
    }
    if (token.type == _TokenType.string) {
      uris.add(token.text);
    }
    index += 1;
  }
  return index;
}

int _skipToSemicolon(List<_Token> tokens, int index) {
  while (index < tokens.length) {
    final token = tokens[index];
    index += 1;
    if (token.type == _TokenType.punctuation && token.text == ';') {
      return index;
    }
  }
  return index;
}

enum _TokenType { identifier, string, punctuation }

class _Token {
  final _TokenType type;
  final String text;
  const _Token(this.type, this.text);
}

bool _isIdentifierStart(String c) {
  final code = c.codeUnitAt(0);
  return (code >= 65 && code <= 90) ||
      (code >= 97 && code <= 122) ||
      c == '_' ||
      c == r'$';
}

bool _isIdentifierPart(String c) {
  final code = c.codeUnitAt(0);
  return _isIdentifierStart(c) || (code >= 48 && code <= 57);
}

List<_Token> _tokenize(String source) {
  final tokens = <_Token>[];
  var i = 0;
  final length = source.length;
  while (i < length) {
    final c = source[i];
    if (c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == '\f') {
      i += 1;
      continue;
    }
    if (c == '/' && i + 1 < length && source[i + 1] == '/') {
      final end = source.indexOf('\n', i);
      i = end < 0 ? length : end;
      continue;
    }
    if (c == '/' && i + 1 < length && source[i + 1] == '*') {
      var depth = 1;
      i += 2;
      while (i < length && depth > 0) {
        if (source.startsWith('/*', i)) {
          depth += 1;
          i += 2;
        } else if (source.startsWith('*/', i)) {
          depth -= 1;
          i += 2;
        } else {
          i += 1;
        }
      }
      continue;
    }
    final raw =
        c == 'r' &&
        i + 1 < length &&
        (source[i + 1] == "'" || source[i + 1] == '"');
    if (c == "'" || c == '"' || raw) {
      final start = raw ? i + 1 : i;
      final quote = source[start];
      final triple = source.startsWith(quote * 3, start);
      final delimiter = triple ? quote * 3 : quote;
      var j = start + delimiter.length;
      final buffer = StringBuffer();
      while (j < length) {
        if (!raw && source[j] == r'\' && j + 1 < length) {
          buffer.write(source[j + 1]);
          j += 2;
          continue;
        }
        if (source.startsWith(delimiter, j)) {
          j += delimiter.length;
          break;
        }
        buffer.write(source[j]);
        j += 1;
      }
      tokens.add(_Token(_TokenType.string, buffer.toString()));
      i = j;
      continue;
    }
    if (_isIdentifierStart(c)) {
      final start = i;
      i += 1;
      while (i < length && _isIdentifierPart(source[i])) {
        i += 1;
      }
      tokens.add(_Token(_TokenType.identifier, source.substring(start, i)));
      continue;
    }
    tokens.add(_Token(_TokenType.punctuation, c));
    i += 1;
  }
  return tokens;
}

/// A static import graph of a Dart package.
///
/// Nodes are normalized file paths relative to the working directory. Edges
/// point from a file to everything it imports, exports or includes as a part.
/// The graph is built once and answers reverse transitive queries
/// ([impactedTests]) for every mutation target.
class ImportGraph {
  ImportGraph(this.system, {this.packageName = '', this.projectRoot});

  final SystemInteractions system;

  /// The name of the package under test, used to resolve `package:` uris.
  final String packageName;

  /// When set (and not `.`), `lib` and every `package:` target resolve under
  /// this root instead of the working directory. Null or `.` keeps the
  /// historical CWD-relative behavior untouched.
  final String? projectRoot;

  /// The `lib` directory [build] scans and `_resolveUri` resolves `package:`
  /// URIs against: the project root when set, else the working directory.
  String get _libRoot {
    final root = projectRoot;
    return (root == null || root == '.') ? 'lib' : p.join(root, 'lib');
  }

  final List<String> _testRoots = [];
  final Set<String> _testFiles = {};
  final Map<String, Set<String>> _dependencies = {};
  final Map<String, Set<String>> _dependents = {};
  final Set<String> _parsed = {};

  /// Resolved import targets that do not exist as files (missing generated
  /// files, unknown uris). A file whose closure touches one of them cannot
  /// be proven complete.
  final Set<String> _missing = {};
  final Map<String, List<String>> _librariesByName = {};
  final Map<String, List<String>> _partsByLibraryName = {};
  bool _built = false;

  /// All test files found under the registered test roots.
  List<String> get testFiles => _testFiles.toList()..sort();

  /// Registers a directory or file that contains tests.
  void addTestRoot(String path) {
    _testRoots.add(_normalize(path));
  }

  /// Scans the registered roots and parses every reachable Dart file.
  ///
  /// Doing this once up front means every later [impactedTests] query is a
  /// plain reverse graph walk.
  void build() {
    if (_built) {
      return;
    }
    _built = true;
    final initial = <String>[];
    final libRoot = _libRoot;
    if (_isDirectory(libRoot)) {
      initial.addAll(
        system.listDirectoryContents(libRoot, true, [RegExp(r'\.dart$')]),
      );
    }
    for (final root in _testRoots) {
      if (_isFile(root)) {
        initial.add(root);
        if (root.endsWith('_test.dart')) {
          _testFiles.add(root);
        }
      } else if (_isDirectory(root)) {
        final files = system.listDirectoryContents(root, true, [
          RegExp(r'\.dart$'),
        ]);
        initial.addAll(files);
        _testFiles.addAll(files.where((file) => file.endsWith('_test.dart')));
      }
    }
    _parseAll(initial);
    _resolveNamedParts();
  }

  /// The sorted test files that transitively depend on [target].
  ///
  /// [alwaysRun] patterns are unioned into every result so integration tests
  /// with indirect coupling can opt out of the selection.
  List<String> impactedTests(
    String target, {
    List<PathMatcher> alwaysRun = const [],
  }) {
    build();
    final result = <String>{};
    final visited = <String>{};
    final queue = <String>[_normalize(target)];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      if (!visited.add(current)) {
        continue;
      }
      if (_testFiles.contains(current)) {
        result.add(current);
      }
      queue.addAll(_dependents[current] ?? const <String>{});
    }
    for (final matcher in alwaysRun) {
      result.addAll(_testFiles.where(matcher.matches));
    }
    final sorted = result.toList()..sort();
    return sorted;
  }

  /// The sorted project files that [target] imports, exports or parts,
  /// transitively, without [target] itself.
  List<String> transitiveDependencies(String target) {
    build();
    final start = _normalize(target);
    final visited = <String>{};
    final queue = <String>[start];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      if (!visited.add(current)) {
        continue;
      }
      queue.addAll(_dependencies[current] ?? const <String>{});
    }
    visited.remove(start);
    final sorted = visited.toList()..sort();
    return sorted;
  }

  /// True when [target] is not part of the graph, or when it or any file in
  /// its closure imports a file that does not exist - the closure is then
  /// not provably complete.
  bool hasUnresolvedDependencies(String target) {
    build();
    final start = _normalize(target);
    // A parsed file can still be a missing import target: the parser queued it
    // before discovering that no file exists, so it has no edges - but its
    // closure is just as unprovable as an unknown target's.
    if (!_parsed.contains(start) || _missing.contains(start)) {
      return true;
    }
    final visited = <String>{};
    final queue = <String>[start];
    while (queue.isNotEmpty) {
      final current = queue.removeLast();
      if (!visited.add(current)) {
        continue;
      }
      final edges = _dependencies[current];
      if (edges != null) {
        if (edges.any(_missing.contains)) {
          return true;
        }
        queue.addAll(edges);
      }
    }
    return false;
  }

  void _parseAll(List<String> initial) {
    final queue = List<String>.from(initial.map(_normalize));
    while (queue.isNotEmpty) {
      final file = queue.removeLast();
      if (!_parsed.add(file)) {
        continue;
      }
      if (!_isFile(file)) {
        continue;
      }
      final directives = parseDartDirectives(system.readFile(file));
      if (directives.libraryName != null) {
        _librariesByName
            .putIfAbsent(directives.libraryName!, () => [])
            .add(file);
      }
      if (directives.partOfName != null) {
        _partsByLibraryName
            .putIfAbsent(directives.partOfName!, () => [])
            .add(file);
      }
      if (directives.partOfUri != null) {
        final library = _resolveUri(directives.partOfUri!, file);
        if (library != null) {
          _addDependency(library, file, queue);
        }
      }
      for (final uri in directives.dependencies) {
        final dependency = _resolveUri(uri, file);
        if (dependency != null) {
          _addDependency(file, dependency, queue);
        }
      }
    }
  }

  void _resolveNamedParts() {
    for (final entry in _partsByLibraryName.entries) {
      final libraries = _librariesByName[entry.key];
      if (libraries == null) {
        continue;
      }
      for (final library in libraries) {
        for (final part in entry.value) {
          _addEdge(library, part);
        }
      }
    }
  }

  void _addDependency(String from, String to, List<String> queue) {
    _addEdge(from, to);
    if (!_isFile(to)) {
      _missing.add(to);
    }
    if (!_parsed.contains(to)) {
      queue.add(to);
    }
  }

  void _addEdge(String from, String to) {
    _dependencies.putIfAbsent(from, () => {}).add(to);
    _dependents.putIfAbsent(to, () => {}).add(from);
  }

  String? _resolveUri(String uri, String fromFile) {
    final trimmed = uri.trim();
    if (trimmed.isEmpty || trimmed.startsWith('dart:')) {
      return null;
    }
    if (trimmed.startsWith('package:')) {
      final rest = trimmed.substring('package:'.length);
      final slash = rest.indexOf('/');
      if (slash < 0) {
        return null;
      }
      final name = rest.substring(0, slash);
      if (name != packageName) {
        return null;
      }
      return _normalize(p.join(_libRoot, rest.substring(slash + 1)));
    }
    if (trimmed.contains(':')) {
      return null;
    }
    return _normalize(p.join(p.dirname(fromFile), trimmed));
  }

  String _normalize(String path) => canonicalPath(path);

  bool _isFile(String path) => system.fileExists(path);

  bool _isDirectory(String path) => system.directoryExists(path);
}
