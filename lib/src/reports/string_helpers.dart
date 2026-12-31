// Copyright 2021, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license
import 'package:path/path.dart' as p;

// The pure helpers live in core/text_helpers.dart (MT-21 layer inversion);
// this file re-exports them so existing reports/ callers keep working.
export 'package:zuraffa_mutation_test/src/core/text_helpers.dart';

/// Whether [path] is absolute: POSIX (`/...`) or Windows (`C:/...`).
bool isAbsoluteReportPath(String path) {
  if (path.startsWith('/')) {
    return true;
  }
  return RegExp(r'^[A-Za-z]:[\\/]').hasMatch(path);
}

/// Returns [path] relative to the filesystem root with forward slashes, so it
/// can be appended under an output directory and matched by report links on
/// every platform. An absolute path loses its root/drive; a relative path is
/// returned with separators normalized.
String reportRelativePath(String path) {
  final stripped = path.replaceFirst(RegExp(r'^[A-Za-z]:[\\/]'), '');
  return stripped.replaceFirst(RegExp(r'^[\\/]+'), '').replaceAll('\\', '/');
}

/// Creates a report file name from the [input] file in directory [outPath]
/// with the given file [ext].
String createReportFileName(
  String input,
  String outPath,
  String ext, {
  bool appendReport = true,
  bool removePathsFromInput = true,
  bool removeInputExt = true,
}) {
  final fixed = removePathsFromInput
      ? basename(input)
      : _reportRelativePath(input, outPath);
  var end = -1;
  if (removeInputExt) {
    end = fixed.lastIndexOf('.');
  }
  if (end == -1) {
    end = fixed.length;
  }
  var base = fixed.substring(0, end);
  // An absolute source path must be mirrored under [outPath], not appended as
  // its own absolute path: `'$outPath/$absolute'` builds an invalid Windows
  // path like `<outPath>/C:\...`. Relative inputs are left untouched, and an
  // absolute POSIX input yields the same effective path as before (the prior
  // double slash was just a separator).
  if (isAbsoluteReportPath(base)) {
    base = reportRelativePath(base);
  }
  var name = '$outPath/$base';
  if (appendReport) {
    name += '-report';
  }
  name += '.$ext';
  return name;
}

/// Per-file report path for [input] under [outPath].
///
/// When [input] is absolute (Windows report keys are absolute paths) it is
/// mirrored relative to the report root ([outPath]'s parent) instead of being
/// appended after [outPath], which would produce an invalid path like
/// `out/C:\.../lib/a.dart`. Files outside the report root fall back to their
/// basename.
String _reportRelativePath(String input, String outPath) {
  if (!p.isAbsolute(input) || !p.isAbsolute(outPath)) {
    return input;
  }
  final relative = p.relative(input, from: p.dirname(outPath));
  return relative.startsWith('..') ? p.basename(input) : relative;
}

/// Removes the directories from a file name and returns just the basename.
String basename(String path) {
  var start = 0;
  if (path.contains('/')) {
    start = path.lastIndexOf('/') + 1;
  }
  if (path.contains('\\')) {
    final start2 = path.lastIndexOf('\\') + 1;
    if (start2 > start) {
      start = start2;
    }
  }
  return path.substring(start);
}

String defaultReportName() {
  return 'mutation-test';
}

/// Escapes characters for xml
String convertToXML(String input) {
  return input
      .replaceAll('&', '&amp;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');
}

/// Creates the prefix for a link back to the top.
String createParentLinkPrefix(String path) {
  if (path.contains('/') || path.contains('\\')) {
    var rv = '';
    var previous = false;
    for (int i = 0; i < path.length; ++i) {
      if (path[i] == '/' || path[i] == '\\') {
        if (!previous) {
          rv += '../';
        }
        previous = true;
      } else {
        previous = false;
      }
    }
    return rv;
  }
  return './';
}
