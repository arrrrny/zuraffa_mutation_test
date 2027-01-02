// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:zuraffa_mutation_test/src/configuration/path_matcher.dart';
import 'package:zuraffa_mutation_test/src/core/import_graph.dart';
import 'package:zuraffa_mutation_test/src/core/paths.dart';
import 'package:zuraffa_mutation_test/src/core/system_interactions.dart';
import 'package:test/test.dart';

import 'mock_system_interactions.dart';

ImportGraph _graph({
  Map<String, String> files = const {},
  Map<String, List<String>> directories = const {},
  List<String> testRoots = const ['test'],
  String packageName = 'pkg',
}) {
  final mock = MockSystemInteractions()..useRealFileSystem = false;
  mock.rvFileContents.addAll(files);
  mock.rvDirectoryContents.addAll(directories);
  mock.rvDirectories.addAll(directories.keys);
  final graph = ImportGraph(mock, packageName: packageName);
  for (final root in testRoots) {
    graph.addTestRoot(root);
  }
  graph.build();
  return graph;
}

void main() {
  group('directive parser', () {
    test('ignores import lines inside comments and strings', () {
      final directives = parseDartDirectives('''
// import 'fake1.dart';
/* import 'fake2.dart'; */
/* nested /* import 'fake3.dart'; */ still a comment */
final text = "import 'fake4.dart';";
final raw = r'part of nope;';
final part = 'part';
''');
      expect(directives.dependencies, isEmpty);
      expect(directives.parts, isEmpty);
      expect(directives.partOfUri, isNull);
      expect(directives.partOfName, isNull);
    });

    test('parses multi-line directives and conditional imports', () {
      final directives = parseDartDirectives('''
import
  'a.dart'
  if (dart.library.io)
  'b.dart'
  show X;
export 'c.dart';
''');
      expect(directives.dependencies, ['a.dart', 'b.dart', 'c.dart']);
    });

    test('parses part and part of with uris', () {
      final library = parseDartDirectives("part 'src/a.dart';\npart 'b.dart';");
      expect(library.parts, ['src/a.dart', 'b.dart']);
      expect(library.dependencies, ['src/a.dart', 'b.dart']);

      final part = parseDartDirectives("part of 'src/a.dart';");
      expect(part.partOfUri, 'src/a.dart');
      expect(part.partOfName, isNull);
    });

    test('parses part of and library by name', () {
      final part = parseDartDirectives('part of my_library;');
      expect(part.partOfName, 'my_library');
      expect(part.partOfUri, isNull);

      final library = parseDartDirectives('library my_library;');
      expect(library.libraryName, 'my_library');
    });
  });

  group('import graph', () {
    test('direct import', () {
      final graph = _graph(
        files: {
          'lib/b.dart': 'int b = 1;',
          'test/b_test.dart': "import 'package:pkg/b.dart';",
        },
        directories: {
          'lib': ['lib/b.dart'],
          'test': ['test/b_test.dart'],
        },
      );
      expect(graph.testFiles, ['test/b_test.dart']);
      expect(graph.impactedTests('lib/b.dart'), ['test/b_test.dart']);
      expect(graph.impactedTests('lib/unrelated.dart'), isEmpty);
    });

    test('transitive import', () {
      final graph = _graph(
        files: {
          'lib/a.dart': "import 'b.dart';",
          'lib/b.dart': "import 'c.dart';",
          'lib/c.dart': 'int c = 1;',
          'test/c_test.dart': "import 'package:pkg/a.dart';",
        },
        directories: {
          'lib': ['lib/a.dart', 'lib/b.dart', 'lib/c.dart'],
          'test': ['test/c_test.dart'],
        },
      );
      expect(graph.impactedTests('lib/c.dart'), ['test/c_test.dart']);
    });

    test('barrel export', () {
      final graph = _graph(
        files: {
          'lib/pkg.dart': "export 'src/foo.dart';",
          'lib/src/foo.dart': 'int foo = 1;',
          'test/foo_test.dart': "import 'package:pkg/pkg.dart';",
        },
        directories: {
          'lib': ['lib/pkg.dart', 'lib/src/foo.dart'],
          'test': ['test/foo_test.dart'],
        },
      );
      expect(graph.impactedTests('lib/src/foo.dart'), ['test/foo_test.dart']);
    });

    test('part of by uri maps mutations to the owning library tests', () {
      final graph = _graph(
        files: {
          'lib/foo.dart': "part 'foo_part.dart';",
          'lib/foo_part.dart': "part of 'foo.dart';",
          'test/foo_test.dart': "import 'package:pkg/foo.dart';",
        },
        directories: {
          'lib': ['lib/foo.dart', 'lib/foo_part.dart'],
          'test': ['test/foo_test.dart'],
        },
      );
      expect(graph.impactedTests('lib/foo_part.dart'), ['test/foo_test.dart']);
      expect(graph.impactedTests('lib/foo.dart'), ['test/foo_test.dart']);
    });

    test(
      'part of by library name maps mutations to the owning library tests',
      () {
        final graph = _graph(
          files: {
            'lib/foo.dart': "library foo;\npart 'foo_part.dart';",
            'lib/foo_part.dart': 'part of foo;',
            'test/foo_test.dart': "import 'package:pkg/foo.dart';",
          },
          directories: {
            'lib': ['lib/foo.dart', 'lib/foo_part.dart'],
            'test': ['test/foo_test.dart'],
          },
        );
        expect(graph.impactedTests('lib/foo_part.dart'), [
          'test/foo_test.dart',
        ]);
      },
    );

    test('conditional import includes every candidate', () {
      final graph = _graph(
        files: {
          'lib/a.dart':
              "import 'b.dart' if (dart.library.io) 'c.dart';\nint a = 1;",
          'lib/b.dart': 'int b = 1;',
          'lib/c.dart': 'int c = 1;',
          'test/a_test.dart': "import 'package:pkg/a.dart';",
        },
        directories: {
          'lib': ['lib/a.dart', 'lib/b.dart', 'lib/c.dart'],
          'test': ['test/a_test.dart'],
        },
      );
      expect(graph.impactedTests('lib/b.dart'), ['test/a_test.dart']);
      expect(graph.impactedTests('lib/c.dart'), ['test/a_test.dart']);
    });

    test('cyclic imports terminate', () {
      final graph = _graph(
        files: {
          'lib/a.dart': "import 'b.dart';",
          'lib/b.dart': "import 'a.dart';",
          'test/a_test.dart': "import 'package:pkg/a.dart';",
        },
        directories: {
          'lib': ['lib/a.dart', 'lib/b.dart'],
          'test': ['test/a_test.dart'],
        },
      );
      expect(graph.impactedTests('lib/a.dart'), ['test/a_test.dart']);
      expect(graph.impactedTests('lib/b.dart'), ['test/a_test.dart']);
    });

    test('fake import lines in comments and strings add no edges', () {
      final graph = _graph(
        files: {
          'lib/a.dart':
              "// import 'b.dart';\n"
              "final s = \"import 'c.dart';\";\n"
              'int a = 1;',
          'lib/b.dart': 'int b = 1;',
          'lib/c.dart': 'int c = 1;',
          'test/a_test.dart': "import 'package:pkg/a.dart';",
        },
        directories: {
          'lib': ['lib/a.dart', 'lib/b.dart', 'lib/c.dart'],
          'test': ['test/a_test.dart'],
        },
      );
      expect(graph.impactedTests('lib/b.dart'), isEmpty);
      expect(graph.impactedTests('lib/c.dart'), isEmpty);
      expect(graph.impactedTests('lib/a.dart'), ['test/a_test.dart']);
    });

    test('imports of other packages are ignored', () {
      final graph = _graph(
        files: {
          'lib/a.dart': "import 'package:other/x.dart';\nint a = 1;",
          'test/a_test.dart': "import 'package:pkg/a.dart';",
        },
        directories: {
          'lib': ['lib/a.dart'],
          'test': ['test/a_test.dart'],
        },
      );
      expect(graph.impactedTests('lib/a.dart'), ['test/a_test.dart']);
    });

    test('always run tests are added to every selection', () {
      final graph = _graph(
        files: {
          'lib/a.dart': 'int a = 1;',
          'test/a_test.dart': "import 'package:pkg/a.dart';",
          'test/integration/e2e_test.dart': 'void main() {}',
        },
        directories: {
          'lib': ['lib/a.dart'],
          'test': ['test/a_test.dart', 'test/integration/e2e_test.dart'],
        },
      );
      expect(graph.impactedTests('lib/unrelated.dart'), isEmpty);
      expect(
        graph.impactedTests(
          'lib/unrelated.dart',
          alwaysRun: [PathMatcher('test/integration/**', false)],
        ),
        ['test/integration/e2e_test.dart'],
      );
    });
  });

  group('cache scope queries', () {
    test(
      'transitiveDependencies is the sorted forward closure minus the target',
      () {
        final graph = _graph(
          files: {
            'lib/a.dart': "import 'b.dart';\nexport 'c.dart';",
            'lib/b.dart': "import 'c.dart';",
            'lib/c.dart': 'int c = 1;',
            'lib/d.dart': 'int d = 1;',
          },
          directories: {
            'lib': ['lib/a.dart', 'lib/b.dart', 'lib/c.dart', 'lib/d.dart'],
            'test': [],
          },
        );
        expect(graph.transitiveDependencies('lib/a.dart'), [
          'lib/b.dart',
          'lib/c.dart',
        ]);
        expect(graph.transitiveDependencies('lib/c.dart'), isEmpty);
        expect(graph.transitiveDependencies('lib/d.dart'), isEmpty);
      },
    );

    test('part transitive dependencies include the owning library imports', () {
      final graph = _graph(
        files: {
          'lib/a.dart': "import 'package:pkg/x.dart';\npart 'a_part.dart';",
          'lib/a_part.dart': "part of 'a.dart';",
          'lib/x.dart': 'int x = 1;',
          'test/a_test.dart': "import 'package:pkg/a.dart';",
        },
        directories: {
          'lib': ['lib/a.dart', 'lib/a_part.dart', 'lib/x.dart'],
          'test': ['test/a_test.dart'],
        },
      );
      // A part's closure must include its library and everything the library
      // imports, so a library import change invalidates the part's mutants.
      expect(graph.transitiveDependencies('lib/a_part.dart'), [
        'lib/a.dart',
        'lib/x.dart',
      ]);
      // negative control: the reverse query is unchanged (no duplicate/self)
      expect(graph.impactedTests('lib/a.dart'), ['test/a_test.dart']);
      expect(graph.impactedTests('lib/a_part.dart'), ['test/a_test.dart']);
    });

    test('part of by name: transitive dependencies include the owning library imports', () {
      final graph = _graph(
        files: {
          'lib/a.dart':
              "library a;\nimport 'package:pkg/x.dart';\npart 'a_part.dart';",
          'lib/a_part.dart': 'part of a;',
          'lib/x.dart': 'int x = 1;',
          'test/a_test.dart': "import 'package:pkg/a.dart';",
        },
        directories: {
          'lib': ['lib/a.dart', 'lib/a_part.dart', 'lib/x.dart'],
          'test': ['test/a_test.dart'],
        },
      );
      expect(graph.transitiveDependencies('lib/a_part.dart'), [
        'lib/a.dart',
        'lib/x.dart',
      ]);
      expect(graph.impactedTests('lib/a.dart'), ['test/a_test.dart']);
    });

    test(
      'hasUnresolvedDependencies flags missing imports and unknown targets',
      () {
        final graph = _graph(
          files: {
            'lib/a.dart': "import 'b.dart';",
            'lib/b.dart': "import 'generated.dart';",
            'test/a_test.dart': "import 'package:pkg/a.dart';",
          },
          directories: {
            'lib': ['lib/a.dart', 'lib/b.dart'],
            'test': ['test/a_test.dart'],
          },
        );
        expect(graph.hasUnresolvedDependencies('lib/a.dart'), isTrue);
        expect(graph.hasUnresolvedDependencies('lib/b.dart'), isTrue);
        expect(graph.hasUnresolvedDependencies('lib/nowhere.dart'), isTrue);
        // Parsed (queued as an import) but missing on disk: still unprovable.
        expect(graph.hasUnresolvedDependencies('lib/generated.dart'), isTrue);

        final clean = _graph(
          files: {'lib/a.dart': "import 'b.dart';", 'lib/b.dart': 'int b = 1;'},
          directories: {
            'lib': ['lib/a.dart', 'lib/b.dart'],
            'test': [],
          },
        );
        expect(clean.hasUnresolvedDependencies('lib/a.dart'), isFalse);
      },
    );
  });

  group('projectRoot resolution', () {
    test('reads lib/test under projectRoot, not the CWD-relative defaults', () {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      mock.rvFileContents.addAll({
        'proj/pubspec.yaml': 'name: pkg\n',
        'proj/lib/a.dart': "import 'b.dart';",
        'proj/lib/b.dart': 'int b = 1;',
        'proj/test/a_test.dart': "import 'package:pkg/a.dart';",
        // CWD-relative decoys the unfixed code would read instead
        'pubspec.yaml': 'name: decoy\n',
        'lib/decoy.dart': 'int decoy() => 0;',
        'test/decoy_test.dart': 'void main() {}',
      });
      mock.rvDirectories.addAll({
        'proj',
        'proj/lib',
        'proj/test',
        'lib',
        'test',
      });
      mock.rvDirectoryContents.addAll({
        'proj/lib': ['proj/lib/a.dart', 'proj/lib/b.dart'],
        'proj/test': ['proj/test/a_test.dart'],
        'lib': ['lib/decoy.dart'],
        'test': ['test/decoy_test.dart'],
      });
      final graph = ImportGraph(mock, packageName: 'pkg', projectRoot: 'proj');
      graph.addTestRoot('proj/test');
      graph.build();
      expect(graph.testFiles, ['proj/test/a_test.dart']);
      expect(graph.impactedTests('proj/lib/a.dart'), ['proj/test/a_test.dart']);
      expect(graph.testFiles, isNot(contains('test/decoy_test.dart')));
      expect(graph.testFiles, isNot(contains('lib/decoy.dart')));
    });

    test('a foreign Directory.current outside projectRoot is not read', () {
      final project = Directory.systemTemp.createTempSync('zmt-ig-project-');
      addTearDown(() {
        if (project.existsSync()) {
          project.deleteSync(recursive: true);
        }
      });
      final decoy = Directory.systemTemp.createTempSync('zmt-ig-decoy-');
      addTearDown(() {
        if (decoy.existsSync()) {
          decoy.deleteSync(recursive: true);
        }
      });
      _writeFile('${project.path}/pubspec.yaml', 'name: pkg\n');
      _writeFile(
        '${project.path}/lib/a.dart',
        "import 'b.dart';\nint a() => 1;",
      );
      _writeFile('${project.path}/lib/b.dart', 'int b() => 2;');
      _writeFile(
        '${project.path}/test/a_test.dart',
        "import 'package:pkg/a.dart';\nvoid main() {}",
      );
      _writeFile('${decoy.path}/pubspec.yaml', 'name: decoy\n');
      _writeFile('${decoy.path}/lib/decoy.dart', 'int decoy() => 0;');
      _writeFile('${decoy.path}/test/decoy_test.dart', 'void main() {}');
      final original = Directory.current.path;
      // Registered last so LIFO runs it before the temp dirs are deleted.
      addTearDown(() => Directory.current = original);
      Directory.current = decoy;
      final system = SystemInteractions(false, false);
      final graph = ImportGraph(
        system,
        packageName: 'pkg',
        projectRoot: project.path,
      );
      graph.addTestRoot(p.join(project.path, 'test'));
      graph.build();
      expect(graph.testFiles, [
        canonicalPath(p.join(project.path, 'test/a_test.dart')),
      ]);
      expect(
        graph.impactedTests(canonicalPath(p.join(project.path, 'lib/a.dart'))),
        [canonicalPath(p.join(project.path, 'test/a_test.dart'))],
      );
      expect(
        graph.testFiles,
        isNot(
          contains(canonicalPath(p.join(decoy.path, 'test/decoy_test.dart'))),
        ),
      );
    });
  });

  group('regression: analyzer directive parsing (issue 124)', () {
    test('conditional import drops the comparison literal', () {
      final directives = parseDartDirectives(
        "import 'a.dart' if (dart.library.io == 'true') 'b.dart';\n",
      );
      expect(directives.dependencies, ['a.dart', 'b.dart']);
    });

    test(
      'annotation with nested interpolation quotes invents no directives',
      () {
        final directives = parseDartDirectives(
          "@Meta('\${'import 'fake.dart''}');\nimport 'real.dart';\n",
        );
        expect(directives.dependencies, ['real.dart']);
      },
    );

    test('annotation with nested interpolation quotes drops no directives', () {
      final directives = parseDartDirectives(
        "@Meta('\${foo('bar')}')\npart 'p.dart';\n",
      );
      expect(directives.parts, ['p.dart']);
      expect(directives.dependencies, ['p.dart']);
    });

    test('non-directive import inside an interpolation yields no edge', () {
      final directives = parseDartDirectives(
        "final s = '\${foo('import \\'fake.dart\\'')}';\n",
      );
      expect(directives.dependencies, isEmpty);
    });
  });

  group('wave 2: non-self package URIs (E8)', () {
    test('a local path-dep import marks the file as having unresolved dependencies', () {
      final graph = _graph(
        packageName: 'pkg',
        directories: const {
          'lib': ['lib/a.dart'],
          'test': ['test/a_test.dart'],
        },
        files: const {
          'lib/a.dart':
              "import 'package:other_local_pkg/helper.dart';\nint f() => 1;\n",
          'test/a_test.dart': "import 'package:pkg/a.dart';\nvoid main() {}\n",
        },
      );
      expect(
        graph.hasUnresolvedDependencies('lib/a.dart'),
        isTrue,
        reason:
            'a non-self package: URI (monorepo path: dep) must make the '
            'closure unprovable so scoped cache entries invalidate',
      );
    });
    test('relative and self-package URIs escaping root mark unresolved and add no edge', () {
      final graph = _graph(
        packageName: 'pkg',
        directories: const {
          'lib': ['lib/a.dart'],
          'test': ['test/a_test.dart'],
        },
        files: const {
          'lib/a.dart':
              "import '../../outside.dart';\n"
              "import 'package:pkg/../escape.dart';\n"
              'int f() => 1;\n',
          'test/a_test.dart': "import 'package:pkg/a.dart';\nvoid main() {}\n",
        },
      );
      expect(graph.hasUnresolvedDependencies('lib/a.dart'), isTrue);
      expect(graph.impactedTests('../outside.dart'), isEmpty);
      expect(graph.impactedTests('escape.dart'), isEmpty);
    });

    test('relative escape is rejected when projectRoot is explicit', () {
      final mock = MockSystemInteractions()..useRealFileSystem = false;
      mock.rvDirectories.addAll(['/ws/pkg/lib', '/ws/pkg/test']);
      mock.rvDirectoryContents['/ws/pkg/lib'] = ['/ws/pkg/lib/a.dart'];
      mock.rvDirectoryContents['/ws/pkg/test'] = ['/ws/pkg/test/a_test.dart'];
      mock.rvFileContents['/ws/pkg/lib/a.dart'] =
          "import '../../outside.dart';\n"
          "import 'package:pkg/../escape.dart';\n";
      mock.rvFileContents['/ws/pkg/test/a_test.dart'] =
          "import 'package:pkg/a.dart';\n";

      final graph = ImportGraph(
        mock,
        packageName: 'pkg',
        projectRoot: '/ws/pkg',
      )..addTestRoot('/ws/pkg/test');
      graph.build();

      expect(graph.hasUnresolvedDependencies('/ws/pkg/lib/a.dart'), isTrue);
      expect(graph.impactedTests('/ws/outside.dart'), isEmpty);
      expect(graph.impactedTests('/ws/pkg/escape.dart'), isEmpty);
    });
  });
}

void _writeFile(String path, String text) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(text);
}
