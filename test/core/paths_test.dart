// Copyright 2026, arrrrny.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/paths.dart';
import 'package:test/test.dart';

void main() {
  group('canonicalPath', () {
    test('keeps a relative POSIX path unchanged', () {
      expect(
        canonicalPath('test/domain/x_test.dart'),
        'test/domain/x_test.dart',
      );
    });

    test('converts Windows separators to the canonical separator', () {
      expect(
        canonicalPath(r'test\domain\x_test.dart'),
        'test/domain/x_test.dart',
      );
      expect(
        canonicalPath(r'C:\work\pkg\lib\a.dart'),
        'C:/work/pkg/lib/a.dart',
      );
    });

    test('collapses redundant separators and dot segments', () {
      expect(canonicalPath('a//b/./c/../d.dart'), 'a/b/d.dart');
    });

    test('collapses dot segments in a backslash path on every host', () {
      expect(canonicalPath(r'.\lib\..\test\x_test.dart'), 'test/x_test.dart');
    });

    test('strips a leading dot segment', () {
      expect(canonicalPath('./lib/a.dart'), 'lib/a.dart');
      expect(canonicalPath(r'.\lib\a.dart'), 'lib/a.dart');
    });
  });
}
