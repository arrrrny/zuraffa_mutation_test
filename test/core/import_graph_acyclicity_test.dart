// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';
import 'dart:isolate';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/core/import_graph.dart';

/// The package's own import graph must be acyclic at the file level (MT-18),
/// and nothing under `lib/src/core/` may import the reports layer except the
/// sanctioned run-state DTO bridge (MT-21).
///
/// An import cycle between library files is a layering defect: neither file
/// can be understood, tested or mutated in isolation, and `part` files
/// inherit the cycle of their library. This walks every `lib/src` library
/// with the package's own analyzer-backed directive parser
/// ([parseDartDirectives]) and fails on any strongly connected component
/// with more than one member, naming the files in the cycle so the fix is
/// a matter of cutting one edge. The synthetic import-graph cases live in
/// `import_graph_test.dart` and drive the production `ImportGraph` directly.
void main() {
  group('the lib/src graph (MT-18, MT-21)', () {
    late String root;

    setUpAll(() async {
      final resolved = await Isolate.resolvePackageUri(
        Uri.parse('package:zuraffa_mutation_test/mutation_test.dart'),
      );
      root = Directory(resolved!.toFilePath()).parent.parent.path;
    });

    test('has no import cycle between library files (MT-18)', () {
      final graph = _LibraryGraph(root);
      final cycles = graph
          .stronglyConnectedComponents()
          .where((component) => component.length > 1)
          .toList();

      expect(
        cycles,
        isEmpty,
        reason: cycles.isEmpty
            ? ''
            : 'import cycles found:\n'
                  '${cycles.map((c) => c.join(' <-> ')).join('\n')}',
      );
    });

    test('no core/ library imports the reports layer (MT-21)', () {
      // core/ is the engine; reports/ is a consumer of it. A core file that
      // reaches into reports/ inverts the layering. The one sanctioned bridge
      // is the run-state DTO: mutation_data.dart aggregates report_data.dart.
      const allowed = {
        'lib/src/core/mutation_data.dart': {'lib/src/reports/report_data.dart'},
      };
      final graph = _LibraryGraph(root);
      final violations = <String>[];
      for (final library in graph.librariesUnder('lib/src/core/')) {
        for (final target in graph.dependenciesOf(library)) {
          if (!target.startsWith('lib/src/reports/')) continue;
          if ((allowed[library] ?? const {}).contains(target)) continue;
          violations.add('$library -> $target');
        }
      }

      expect(
        violations,
        isEmpty,
        reason: violations.isEmpty
            ? ''
            : 'core/ files importing the reports layer (outside the '
                  'allowlist):\n${violations.join('\n')}',
      );
    });
  });
}

/// Every library under `lib/src` with its resolved project-internal edges.
/// Used by the MT-18 acyclicity and MT-21 layering assertions above.
class _LibraryGraph {
  _LibraryGraph(this.root) {
    final libSrc = p.join(root, 'lib', 'src');
    for (final file in _dartFiles(libSrc)) {
      final directives = parseDartDirectives(file.readAsStringSync());
      // A part is not a library: its edges belong to the library it extends.
      if (directives.partOfUri != null || directives.partOfName != null) {
        continue;
      }
      final library = _relative(file.path);
      final edges = <String>{};
      for (final uri in directives.dependencies) {
        final target = _resolve(uri, file.path);
        if (target != null) {
          edges.add(target);
        }
      }
      _edges[library] = edges;
    }
  }

  final String root;
  final Map<String, Set<String>> _edges = {};

  /// The sorted libraries whose path starts with [prefix].
  List<String> librariesUnder(String prefix) =>
      _edges.keys.where((l) => l.startsWith(prefix)).toList()..sort();

  /// The resolved project-internal targets [library] imports or exports.
  Set<String> dependenciesOf(String library) =>
      _edges[library] ?? const <String>{};

  /// Tarjan's algorithm: the strongly connected components of the graph.
  List<List<String>> stronglyConnectedComponents() {
    var index = 0;
    final indices = <String, int>{};
    final lowlink = <String, int>{};
    final onStack = <String>{};
    final stack = <String>[];
    final components = <List<String>>[];

    void strongConnect(String node) {
      indices[node] = index;
      lowlink[node] = index;
      index += 1;
      stack.add(node);
      onStack.add(node);

      for (final successor in _edges[node] ?? const <String>{}) {
        if (!indices.containsKey(successor)) {
          strongConnect(successor);
          final candidate = lowlink[successor]!;
          if (candidate < lowlink[node]!) {
            lowlink[node] = candidate;
          }
        } else if (onStack.contains(successor)) {
          final candidate = indices[successor]!;
          if (candidate < lowlink[node]!) {
            lowlink[node] = candidate;
          }
        }
      }

      if (lowlink[node] == indices[node]) {
        final component = <String>[];
        String member;
        do {
          member = stack.removeLast();
          onStack.remove(member);
          component.add(member);
        } while (member != node);
        components.add(component..sort());
      }
    }

    for (final node in _edges.keys) {
      if (!indices.containsKey(node)) {
        strongConnect(node);
      }
    }
    return components;
  }

  /// The project file a directive [uri] points at, repo-relative, or null
  /// when it leaves the package (`dart:`, `package:` of another package) or
  /// does not resolve to a file under `lib/`.
  String? _resolve(String uri, String fromFile) {
    const prefix = 'package:zuraffa_mutation_test/';
    String? candidate;
    if (uri.startsWith(prefix)) {
      candidate = p.join(root, 'lib', uri.substring(prefix.length));
    } else if (uri.startsWith('dart:')) {
      return null;
    } else if (!uri.contains(':')) {
      candidate = p.normalize(p.join(p.dirname(fromFile), uri));
    } else {
      return null;
    }
    if (!candidate.startsWith(p.join(root, 'lib'))) {
      return null;
    }
    return _relative(candidate);
  }

  String _relative(String path) =>
      p.relative(path, from: root).replaceAll(r'\', '/');

  static List<File> _dartFiles(String directory) =>
      Directory(directory)
          .listSync(recursive: true)
          .whereType<File>()
          .where((file) => file.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
}
