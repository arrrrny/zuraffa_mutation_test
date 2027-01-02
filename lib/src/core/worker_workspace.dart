// Copyright 2023, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// An isolated copy of the project used by one parallel mutation test worker.
///
/// The worker mutates files below [root] only, so the primary working tree
/// ([projectRoot]) is never modified by a parallel run. The workspace is
/// either a copy-on-write clone of the project (when the platform and the file
/// system support it) or a portable symlink overlay: directories are linked,
/// and only the files a worker writes to - the mutation targets and the
/// contents of `.dart_tool` - are materialized as real copies. Anything a test
/// command writes outside of those (for example a coverage output configured
/// somewhere else, or generated sources) still travels through the links into
/// the primary tree, so such outputs must be configured per worker.
class WorkerWorkspace {
  WorkerWorkspace._(this.root, this.projectRoot);

  /// The directory of the isolated workspace.
  final String root;

  /// The directory of the primary project.
  final String projectRoot;

  static const String _packageConfigPath = 'package_config.json';

  /// Creates workspace number [index] below [sandboxBase].
  ///
  /// [targetFiles] are the files the worker will mutate; they are copied into
  /// the overlay instead of being linked. [useCopyOnWrite] enables the fast
  /// clone strategies (APFS `cp -cR`, Linux `cp --reflink=always`); when they
  /// are unsupported the portable overlay is used.
  static Future<WorkerWorkspace> create({
    required String projectRoot,
    required String sandboxBase,
    required int index,
    List<String> targetFiles = const [],
    bool useCopyOnWrite = true,
  }) async {
    final project = p.normalize(p.absolute(projectRoot));
    final base = p.normalize(p.absolute(sandboxBase));
    // The degenerate case is invalid for every strategy: copy-on-write would
    // recurse into the base and the skipping overlay would yield an empty
    // workspace, so fail loudly instead of returning an empty workspace.
    if (p.equals(project, base)) {
      throw ArgumentError('sandboxBase must differ from projectRoot');
    }
    final root = p.join(base, 'w$index');
    Directory(root).createSync(recursive: true);
    var cloned = false;
    if (useCopyOnWrite && !p.isWithin(project, base)) {
      cloned = await _cloneWithCopyOnWrite(project, root);
      if (!cloned) {
        Directory(root).deleteSync(recursive: true);
        Directory(root).createSync(recursive: true);
      }
    }
    if (!cloned) {
      final targets = <String>{
        for (final file in targetFiles)
          p.normalize(p.isAbsolute(file) ? file : p.join(project, file)),
        p.join(project, '.dart_tool', _packageConfigPath),
      };
      // The test command writes its caches below `.dart_tool`; materialize the
      // whole directory per worker instead of sharing one linked directory.
      _createOverlay(
        project,
        root,
        targets,
        base,
        materialized: {p.join(project, '.dart_tool')},
      );
    }
    _rewritePackageConfig(root, project);
    return WorkerWorkspace._(root, project);
  }

  /// Maps a file [path] of the primary project into this workspace.
  ///
  /// Paths outside the project are rejected: the overlay only mirrors
  /// [projectRoot], so a mutation of an outside file would run in the primary
  /// working tree instead of this workspace.
  String mapPath(String path) {
    final absolute = p.normalize(
      p.isAbsolute(path) ? path : p.join(projectRoot, path),
    );
    if (p.equals(absolute, projectRoot)) {
      return root;
    }
    if (p.isWithin(projectRoot, absolute)) {
      return p.join(root, p.relative(absolute, from: projectRoot));
    }
    throw ArgumentError.value(
      path,
      'path',
      'must be inside the project ($projectRoot) when running in a sandbox',
    );
  }

  /// Maps the working directory of a test command into this workspace.
  String? mapDirectory(String? directory) {
    if (directory == null || directory.isEmpty || directory == '.') {
      return root;
    }
    return mapPath(directory);
  }

  /// Removes the workspace from the file system.
  void dispose() {
    final directory = Directory(root);
    if (directory.existsSync()) {
      try {
        directory.deleteSync(recursive: true);
      } on FileSystemException {
        // Best effort cleanup: a workspace whose contents are locked or
        // unreadable must not throw when a worker is torn down.
      }
    }
  }

  static Future<bool> _cloneWithCopyOnWrite(
    String source,
    String destination,
  ) async {
    if (!Platform.isMacOS && !Platform.isLinux) {
      return false;
    }
    // macOS APFS clones with `cp -c`. On Linux `--reflink=auto` silently
    // degrades to a full copy on ext4, so require a reflink to succeed and
    // fall back to the overlay when the file system cannot do one.
    final arguments = Platform.isMacOS
        ? ['-cR', '$source/.', '$destination/']
        : ['-a', '--reflink=always', '$source/.', '$destination/'];
    try {
      final result = await Process.run('cp', arguments);
      return result.exitCode == 0;
    } on ProcessException {
      return false;
    }
  }

  static void _createOverlay(
    String source,
    String destination,
    Set<String> targets,
    String skip, {
    Set<String> materialized = const {},
  }) {
    for (final entity in Directory(source).listSync(followLinks: false)) {
      final path = p.normalize(entity.path);
      if (p.equals(path, skip) || p.isWithin(skip, path)) {
        continue;
      }
      final target = p.join(destination, p.basename(path));
      final materialize = materialized.any(
        (directory) => p.equals(path, directory) || p.isWithin(directory, path),
      );
      if (entity is Link) {
        _linkOrCopy(
          path,
          target,
          isDirectory: FileSystemEntity.isDirectorySync(path),
          skip: skip,
        );
      } else if (entity is Directory) {
        if (targets.any((file) => p.isWithin(path, file)) || materialize) {
          Directory(target).createSync(recursive: true);
          _createOverlay(
            path,
            target,
            targets,
            skip,
            materialized: materialized,
          );
        } else {
          _linkOrCopy(path, target, isDirectory: true, skip: skip);
        }
      } else if (entity is File) {
        if (targets.contains(path) || materialize) {
          entity.copySync(target);
        } else {
          _linkOrCopy(path, target, isDirectory: false, skip: skip);
        }
      }
    }
  }

  /// Links [source] to [destination], or copies it when links are unavailable
  /// (e.g. on Windows without symlink privileges).
  static void _linkOrCopy(
    String source,
    String destination, {
    required bool isDirectory,
    String skip = '',
  }) {
    try {
      Link(destination).createSync(source);
    } on FileSystemException {
      if (isDirectory) {
        _copyDirectory(source, destination, skip);
      } else {
        File(source).copySync(destination);
      }
    }
  }

  static void _copyDirectory(String source, String destination, String skip) {
    Directory(destination).createSync(recursive: true);
    for (final entity in Directory(source).listSync(followLinks: false)) {
      final path = entity.path;
      if (p.equals(path, skip) || p.isWithin(skip, path)) {
        continue;
      }
      final target = p.join(destination, p.basename(path));
      final type = FileSystemEntity.typeSync(path, followLinks: false);
      if (type == FileSystemEntityType.link) {
        // Recreate symlinks as links without following them, so symlink cycles
        // and dangling links neither recurse into nor crash the copy.
        try {
          Link(target).createSync(Link(path).targetSync());
        } on FileSystemException {
          continue;
        }
      } else if (type == FileSystemEntityType.directory) {
        _copyDirectory(path, target, skip);
      } else {
        File(path).copySync(target);
      }
    }
  }

  /// Points every package of the copied `package_config.json` that lives
  /// below the primary project at its counterpart in the workspace.
  static void _rewritePackageConfig(String root, String projectRoot) {
    final configFile = File(p.join(root, '.dart_tool', _packageConfigPath));
    if (!configFile.existsSync()) {
      return;
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(configFile.readAsStringSync());
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) {
      return;
    }
    final packages = decoded['packages'];
    if (packages is! List) {
      return;
    }
    final toolDirectory = p.join(root, '.dart_tool');
    // Relative rootUris are relative to the directory the package config was
    // written in: the primary `.dart_tool`, never the workspace copy.
    final primaryToolDirectory = p.join(projectRoot, '.dart_tool');
    var changed = false;
    for (final entry in packages) {
      if (entry is! Map) {
        continue;
      }
      final rootUri = entry['rootUri'];
      if (rootUri is! String) {
        continue;
      }
      final resolved = _resolveRootUri(primaryToolDirectory, rootUri);
      if (resolved == null) {
        continue;
      }
      final String rewritten;
      if (p.equals(resolved, projectRoot) ||
          p.isWithin(projectRoot, resolved)) {
        final mapped = p.join(root, p.relative(resolved, from: projectRoot));
        rewritten = p.relative(mapped, from: toolDirectory);
      } else if (_isRelative(rootUri)) {
        // A relative package path that escapes the project (for example a
        // path dependency `../shared`): the overlay does not mirror it, so
        // point at the real package instead of a path that resolves inside
        // the sandbox base.
        rewritten = p.toUri(resolved).toString();
      } else {
        continue;
      }
      entry['rootUri'] = rootUri.endsWith('/') && !rewritten.endsWith('/')
          ? '$rewritten/'
          : rewritten;
      changed = true;
    }
    if (changed) {
      configFile.writeAsStringSync(jsonEncode(decoded));
    }
  }

  /// Whether [rootUri] is a relative reference: no scheme and no absolute
  /// path.
  static bool _isRelative(String rootUri) {
    final uri = Uri.tryParse(rootUri);
    return (uri == null || !uri.hasScheme) && !p.isAbsolute(rootUri);
  }

  static String? _resolveRootUri(String toolDirectory, String rootUri) {
    final uri = Uri.tryParse(rootUri);
    if (uri != null && uri.hasScheme) {
      if (!uri.isScheme('file')) {
        return null;
      }
      return p.normalize(p.fromUri(uri));
    }
    if (p.isAbsolute(rootUri)) {
      return p.normalize(rootUri);
    }
    return p.normalize(p.join(toolDirectory, rootUri));
  }
}
