// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:zuraffa_mutation_test/src/core/worker_workspace.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory project;
  late Directory sandboxBase;

  setUp(() {
    project = Directory.systemTemp.createTempSync('workspace_project_');
    sandboxBase = Directory.systemTemp.createTempSync('workspace_sandbox_');
    Directory(p.join(project.path, 'lib', 'src')).createSync(recursive: true);
    File(p.join(project.path, 'lib', 'a.dart')).writeAsStringSync('aaa');
    File(p.join(project.path, 'lib', 'b.dart')).writeAsStringSync('bbb');
    File(p.join(project.path, 'lib', 'src', 'deep.dart'))
        .writeAsStringSync('deep');
    File(p.join(project.path, 'pubspec.yaml'))
        .writeAsStringSync('name: fixture');
    Directory(p.join(project.path, '.dart_tool')).createSync();
    File(p.join(project.path, '.dart_tool', 'package_config.json'))
        .writeAsStringSync(
          jsonEncode({
            'configVersion': 2,
            'packages': [
              {
                'name': 'fixture',
                'rootUri': '../',
                'packageUri': 'lib/',
                'languageVersion': '3.0',
              },
              {
                'name': 'hosted',
                'rootUri': 'file:///opt/vendor/hosted/',
                'packageUri': 'lib/',
                'languageVersion': '3.0',
              },
              {
                'name': 'shared',
                'rootUri': '../../shared/',
                'packageUri': 'lib/',
                'languageVersion': '3.0',
              },
            ],
          }),
        );
    File(p.join(project.path, '.dart_tool', 'cache.txt'))
        .writeAsStringSync('c');
  });

  tearDown(() {
    if (project.existsSync()) {
      project.deleteSync(recursive: true);
    }
    if (sandboxBase.existsSync()) {
      sandboxBase.deleteSync(recursive: true);
    }
  });

  Future<WorkerWorkspace> create({bool useCopyOnWrite = false}) {
    return WorkerWorkspace.create(
      projectRoot: project.path,
      sandboxBase: sandboxBase.path,
      index: 0,
      targetFiles: ['lib/a.dart', 'lib/src/deep.dart'],
      useCopyOnWrite: useCopyOnWrite,
    );
  }

  void expectIsolated(WorkerWorkspace workspace) {
    final root = workspace.root;
    expect(File(p.join(root, 'lib', 'a.dart')).existsSync(), true);
    expect(
      FileSystemEntity.typeSync(p.join(root, 'lib', 'a.dart')),
      FileSystemEntityType.file,
    );
    expect(
      FileSystemEntity.typeSync(p.join(root, 'lib', 'src', 'deep.dart')),
      FileSystemEntityType.file,
    );
    // Non-target files are present in the sandbox. The overlay path links
    // them; a copy-on-write clone materializes them as real files. Both
    // satisfy the isolation contract asserted below (writes never reach the
    // primary tree), so the entity type is deliberately not pinned here.
    expect(File(p.join(root, 'lib', 'b.dart')).existsSync(), true);
    expect(File(p.join(root, 'pubspec.yaml')).existsSync(), true);

    // Writing the mutated file must never reach the primary working tree.
    File(p.join(root, 'lib', 'a.dart')).writeAsStringSync('mutated');
    expect(
      File(p.join(project.path, 'lib', 'a.dart')).readAsStringSync(),
      'aaa',
    );
    File(p.join(root, 'lib', 'src', 'deep.dart')).writeAsStringSync('changed');
    expect(
      File(p.join(project.path, 'lib', 'src', 'deep.dart')).readAsStringSync(),
      'deep',
    );

    final config = jsonDecode(
      File(p.join(root, '.dart_tool', 'package_config.json'))
          .readAsStringSync(),
    ) as Map<String, dynamic>;
    final packages = config['packages'] as List;
    final fixture = packages.firstWhere((e) => e['name'] == 'fixture') as Map;
    final resolved = p.normalize(
      p.join(root, '.dart_tool', fixture['rootUri'] as String),
    );
    expect(p.equals(resolved, p.normalize(root)), true);
    final hosted = packages.firstWhere((e) => e['name'] == 'hosted') as Map;
    expect(hosted['rootUri'], 'file:///opt/vendor/hosted/');
    // A relative package path that escapes the project must point at the real
    // package, not at a path that only exists inside the sandbox base.
    final shared = packages.firstWhere((e) => e['name'] == 'shared') as Map;
    final sharedUri = shared['rootUri'] as String;
    expect(sharedUri.startsWith('file://'), true, reason: sharedUri);
    expect(
      p.normalize(p.fromUri(Uri.parse(sharedUri))),
      p.normalize(p.join(project.path, '..', 'shared')),
    );

    // The test cache below .dart_tool is materialized per worker: writes must
    // not travel through a link into the primary tree.
    final cache = File(p.join(root, '.dart_tool', 'cache.txt'));
    expect(
      FileSystemEntity.typeSync(cache.path, followLinks: false),
      FileSystemEntityType.file,
    );
    cache.writeAsStringSync('changed');
    expect(
      File(p.join(project.path, '.dart_tool', 'cache.txt')).readAsStringSync(),
      'c',
    );
  }

  test('overlay workspace isolates written files', () async {
    final workspace = await create();
    expectIsolated(workspace);
    // The portable overlay links non-target files instead of copying them.
    final root = workspace.root;
    expect(
      FileSystemEntity.typeSync(
        p.join(root, 'lib', 'b.dart'),
        followLinks: false,
      ),
      FileSystemEntityType.link,
    );
    expect(
      FileSystemEntity.typeSync(
        p.join(root, 'pubspec.yaml'),
        followLinks: false,
      ),
      FileSystemEntityType.link,
    );
    workspace.dispose();
    expect(Directory(workspace.root).existsSync(), false);
  });

  test(
    'copy on write workspace (or its fallback) isolates written files',
    () async {
      final workspace = await create(useCopyOnWrite: true);
      expectIsolated(workspace);
      workspace.dispose();
    },
  );

  test('maps files and working directories into the sandbox', () async {
    final workspace = await create();
    final root = workspace.root;
    expect(workspace.mapPath('lib/a.dart'), p.join(root, 'lib', 'a.dart'));
    expect(
      workspace.mapPath(p.join(project.path, 'lib', 'b.dart')),
      p.join(root, 'lib', 'b.dart'),
    );
    expect(workspace.mapPath('lib/a.dart'), isNot('lib/a.dart'));
    expect(workspace.mapDirectory(null), root);
    expect(workspace.mapDirectory('.'), root);
    expect(workspace.mapDirectory('sub'), p.join(root, 'sub'));
    expect(
      workspace.mapDirectory(p.join(project.path, 'sub')),
      p.join(root, 'sub'),
    );
    workspace.dispose();
  });

  test('rejects paths outside the project', () async {
    final workspace = await create();
    final outside = p.join(project.path, '..', 'other', 'x.dart');
    expect(() => workspace.mapPath(outside), throwsArgumentError);
    expect(
      () => workspace.mapDirectory(p.join(project.path, '..')),
      throwsArgumentError,
    );
    workspace.dispose();
  });

  test('copy on write with sandboxBase inside projectRoot does not nest the sandbox', () async {
    final nestedBase = p.join(project.path, '.sandboxes');
    final workspace = await WorkerWorkspace.create(
      projectRoot: project.path,
      sandboxBase: nestedBase,
      index: 0,
      targetFiles: ['lib/a.dart', 'lib/src/deep.dart'],
      useCopyOnWrite: true,
    );
    // With the fix, copy-on-write is disabled when sandboxBase is inside
    // projectRoot and the overlay skips `base`, so the nested sandboxBase
    // must not be copied into the workspace root (no self-recursion).
    expect(
      Directory(p.join(workspace.root, '.sandboxes')).existsSync(),
      false,
      reason:
          'sandboxBase inside projectRoot must not be copied into the clone',
    );
    // Pin the contract beyond absence: the overlay must be usable and
    // isolated, not just free of a nested .sandboxes directory.
    expectIsolated(workspace);
    workspace.dispose();
  });

  test('rejects sandboxBase equal to projectRoot', () async {
    // Neither copy-on-write (recursion) nor the skipping overlay (empty
    // workspace) can build a valid workspace when the base is the project, so
    // create() must fail loudly instead of returning an empty one.
    for (final useCopyOnWrite in [true, false]) {
      await expectLater(
        WorkerWorkspace.create(
          projectRoot: project.path,
          sandboxBase: project.path,
          index: 0,
          targetFiles: ['lib/a.dart'],
          useCopyOnWrite: useCopyOnWrite,
        ),
        throwsArgumentError,
      );
    }
  });

  test('dispose tolerates a cleanup failure (FileSystemException)', () async {
    final workspace = await create();
    final root = Directory(workspace.root);
    try {
      // Make the workspace root non-writable so deleteSync(recursive: true)
      // fails with FileSystemException; dispose() must not propagate it.
      Process.runSync('chmod', ['0555', root.path]);
      expect(() => workspace.dispose(), returnsNormally);
    } finally {
      Process.runSync('chmod', ['0755', root.path]);
    }
  });

  test(
    'directory copy fallback preserves relative and dangling symlink targets',
    () async {
      final assets = Directory(p.join(project.path, 'assets'))..createSync();
      File(p.join(assets.path, 'real.txt')).writeAsStringSync('ok');
      Link(p.join(assets.path, 'rel_link')).createSync('real.txt');
      Link(p.join(assets.path, 'dangling_link')).createSync('missing.txt');

      // Pre-create w0/assets so Link(destination).createSync(source) throws
      // FileSystemException and exercises _copyDirectory without new API.
      Directory(p.join(sandboxBase.path, 'w0', 'assets'))
          .createSync(recursive: true);

      final workspace = await create(useCopyOnWrite: false);
      try {
        final copiedRel = Link(p.join(workspace.root, 'assets', 'rel_link'));
        final copiedDangling = Link(
          p.join(workspace.root, 'assets', 'dangling_link'),
        );
        expect(
          FileSystemEntity.typeSync(copiedRel.path, followLinks: false),
          FileSystemEntityType.link,
        );
        expect(copiedRel.targetSync(), 'real.txt');
        expect(copiedDangling.targetSync(), 'missing.txt');
      } finally {
        workspace.dispose();
      }
    },
    skip: Platform.isWindows
        ? 'Windows runners may lack symlink creation privilege'
        : null,
  );
}
