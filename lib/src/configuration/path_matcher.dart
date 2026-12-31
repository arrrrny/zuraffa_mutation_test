// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/src/core/errors.dart';

/// This class matches a string against a pattern with wildcards * and **.
class PathMatcher {
  final bool _isDirectory;
  bool get isDirectory => _isDirectory;
  bool get isFile => !isDirectory;
  bool get hasWildcards => patternParts.any((e) => e == '*' || e == '**');
  final String path;
  String get directoryBeforeFirstWildcard {
    if (patternParts.isEmpty || patternParts[0].contains('*')) {
      return '.';
    }
    final end = patternParts[0].lastIndexOf('/');
    if (end < 0) {
      return '.';
    }
    return patternParts[0].substring(0, end);
  }

  String get normalizedPath => normalizePath(path);

  List<String> patternParts = [];

  PathMatcher(this.path, this._isDirectory) {
    int lastTokenStart = 0;
    var lastWasWildcard = false;
    final normalized = normalizedPath;
    if (normalized.isEmpty || _containsParentTraversal(normalized)) {
      throw MutationError(
        'Paths must not be empty or contain "/.." - got "$path"',
      );
    }
    for (final unit in normalized.codeUnits.indexed) {
      if (unit.$2 == 42) {
        if (lastWasWildcard) {
          patternParts.last = '**';
        } else {
          final previous = normalized.substring(lastTokenStart, unit.$1);
          if (previous.isNotEmpty) {
            patternParts.add(previous);
          }
          patternParts.add('*');
        }
        lastTokenStart = unit.$1 + 1;
        lastWasWildcard = true;
      } else {
        lastWasWildcard = false;
      }
    }
    if (lastTokenStart < normalized.length) {
      patternParts.add(normalized.substring(lastTokenStart));
    }
  }

  String normalizePath(String text) {
    var normalized = Platform.isWindows ? text.replaceAll('\\', '/') : text;
    while (normalized.contains('//')) {
      normalized = normalized.replaceAll('//', '/');
    }
    return normalized;
  }

  // Matches [patternParts] against [normalized] with backtracking.
  // '*', '*' matches any run of characters inside one path segment.
  // '**', matches any run of characters including '/'.
  // A trailing wildcard matches the remainder (directories always, files only
  // when no '/' remains for '*').
  bool matches(String path) {
    final normalized = normalizePath(path);
    final memo = <int, bool>{};
    bool visit(int part, int offset) {
      final key = part * (normalized.length + 1) + offset;
      final cached = memo[key];
      if (cached != null) {
        return cached;
      }
      var result = false;
      if (part >= patternParts.length) {
        result = _isDirectory || offset == normalized.length;
      } else {
        final compare = patternParts[part];
        if (compare == '*') {
          final isLast = part + 1 >= patternParts.length;
          if (isLast && _isDirectory) {
            result = true;
          } else {
            result = false;
            var next = offset;
            while (true) {
              if (visit(part + 1, next)) {
                result = true;
                break;
              }
              if (next >= normalized.length || normalized[next] == '/') {
                break;
              }
              next += 1;
            }
          }
        } else if (compare == '**') {
          final isLast = part + 1 >= patternParts.length;
          if (isLast) {
            result = true;
          } else {
            result = false;
            for (var next = offset; next <= normalized.length; next += 1) {
              if (visit(part + 1, next)) {
                result = true;
                break;
              }
            }
          }
        } else if (normalized.startsWith(compare, offset)) {
          result = visit(part + 1, offset + compare.length);
        } else {
          result = false;
        }
      }
      memo[key] = result;
      return result;
    }

    return visit(0, 0);
  }
}

/// Checks whether any path segment is '..'.
bool _containsParentTraversal(String normalized) {
  for (final segment in normalized.split('/')) {
    if (segment == '..') {
      return true;
    }
  }
  return false;
}
