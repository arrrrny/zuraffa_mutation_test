// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/core/paths.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';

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
/// Delegates to `package:analyzer`'s `parseString`, so string literals and
/// their `${...}` interpolation nesting are handled by the real Dart parser:
/// an `import` inside a comment, a string or an annotation never becomes a
/// dependency, and a conditional import contributes only its candidate uris,
/// never the comparison literal in its `if` condition.
DartDirectives parseDartDirectives(String contents) {
  final result = DartDirectives();
  final unit = parseString(content: contents, throwIfDiagnostics: false).unit;
  for (final directive in unit.directives) {
    if (directive is ImportDirective) {
      _addNamespaceUris(directive, result.dependencies);
    } else if (directive is ExportDirective) {
      _addNamespaceUris(directive, result.dependencies);
    } else if (directive is LibraryDirective) {
      result.libraryName = directive.name?.toSource();
    } else if (directive is PartDirective) {
      final uri = directive.uri.stringValue;
      if (uri != null) {
        result.parts.add(uri);
        result.dependencies.add(uri);
      }
    } else if (directive is PartOfDirective) {
      result.partOfUri = directive.uri?.stringValue;
      result.partOfName = directive.libraryName?.toSource();
    }
  }
  return result;
}

/// Adds the uri of [directive] and every conditional-import/export candidate
/// uri to [dependencies]. The comparison literal in a condition
/// (`Configuration.value`) is deliberately never collected.
void _addNamespaceUris(
  NamespaceDirective directive,
  List<String> dependencies,
) {
  final uri = directive.uri.stringValue;
  if (uri != null) {
    dependencies.add(uri);
  }
  for (final config in directive.configurations) {
    final configUri = config.uri.stringValue;
    if (configUri != null) {
      dependencies.add(configUri);
    }
  }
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

  /// Uri-based parts mapped to their resolved library file.
  final Map<String, String> _uriPartLibraries = {};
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
    // Canonicalize every root and listed file to the forward-slash form so a
    // Windows checkout (native backslashes) can't produce mixed-separator
    // nodes that miss the normalized target lookups (issue #198, Windows CI).
    final libRoot = canonicalPath(_libRoot);
    if (_isDirectory(libRoot)) {
      initial.addAll(
        system
            .listDirectoryContents(libRoot, true, [RegExp(r'\.dart$')])
            .map(_normalize),
      );
    }
    for (final rawRoot in _testRoots) {
      final root = canonicalPath(rawRoot);
      if (_isFile(root)) {
        initial.add(root);
        if (root.endsWith('_test.dart')) {
          _testFiles.add(_normalize(root));
        }
      } else if (_isDirectory(root)) {
        final files = system
            .listDirectoryContents(root, true, [RegExp(r'\.dart$')])
            .map(_normalize)
            .toList();
        initial.addAll(files);
        // Store canonical (forward-slash) paths so lookups, which normalize the
        // target, match on Windows where listings return native separators.
        _testFiles.addAll(
          files.map(_normalize).where((file) => file.endsWith('_test.dart')),
        );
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
          _uriPartLibraries[file] = library;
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
    // Reverse edges: a part's transitive closure must include its library's
    // imports, otherwise a change to a library import never invalidates the
    // mutants cached for its part files (issue #156).
    for (final entry in _partsByLibraryName.entries) {
      final libraries = _librariesByName[entry.key];
      if (libraries == null) {
        continue;
      }
      for (final library in libraries) {
        for (final part in entry.value) {
          _addEdge(library, part);
          _addEdge(part, library);
        }
      }
    }
    for (final entry in _uriPartLibraries.entries) {
      _addEdge(entry.key, entry.value);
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
        // A non-self package: URI (a local monorepo path: dep) resolves to
        // nothing here: mark the importer so its closure is unprovable and
        // scoped cache entries invalidate when the dependency changes.
        _missing.add(fromFile);
        return null;
      }
      final resolved = _normalize(p.join(_libRoot, rest.substring(slash + 1)));
      if (!_isContainedIn(_libRoot, resolved)) {
        _missing.add(fromFile);
        return null;
      }
      return resolved;
    }
    if (trimmed.contains(':')) {
      return null;
    }
    final resolved = _normalize(p.join(p.dirname(fromFile), trimmed));
    final rootBound = (projectRoot == null || projectRoot == '.')
        ? '.'
        : projectRoot!;
    if (!_isContainedIn(rootBound, resolved)) {
      _missing.add(fromFile);
      return null;
    }
    return resolved;
  }

  bool _isContainedIn(String root, String candidate) {
    final rel = p.posix.relative(candidate, from: _normalize(root));
    return rel != '..' && !rel.startsWith('../') && !p.posix.isAbsolute(rel);
  }

  String _normalize(String path) => canonicalPath(path);

  bool _isFile(String path) => system.fileExists(path);

  bool _isDirectory(String path) => system.directoryExists(path);
}
