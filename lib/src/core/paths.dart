// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:path/path.dart' as p;

/// The canonical, host independent form of a project path.
///
/// Paths reach the mutation test from sources that disagree on the
/// separator: configuration files, git output and the dart test json events
/// use `/`, while the file system reports the native separator (`\` on
/// Windows). Every path that is compared, keyed or stored goes through this
/// function so the behavior is identical on every platform - the native file
/// APIs accept `/` on Windows as well.
String canonicalPath(String path) {
  var normalized = p.posix.normalize(path.replaceAll('\\', '/'));
  while (normalized.startsWith('./')) {
    normalized = normalized.substring(2);
  }
  return normalized;
}
