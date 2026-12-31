// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:test/test.dart';
import 'package:zuraffa_mutation_test/src/create_license_text.dart';
import 'package:zuraffa_mutation_test/src/oss_licenses.dart';

void main() {
  group('createLicenseText', () {
    test('starts with the BSD-3-Clause self license', () {
      final text = createLicenseText();
      expect(text, startsWith('Copyright 2022, domohuhn.'));
      expect(
        text,
        contains(
          'Redistribution and use in source and binary forms, with or without',
        ),
      );
      expect(
        text,
        contains(
          'THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS',
        ),
      );
      expect(
        text,
        contains('EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.'),
      );
    });

    test(
      'lists every dependency as a package block with version, url and license',
      () {
        final text = createLicenseText();
        for (final package in allDependencies) {
          expect(
            text,
            contains('package "${package.name}" version: ${package.version}'),
          );
          expect(text, contains('${package.homepage}\n'));
          expect(text, contains('${package.license}\n'));
        }
      },
    );

    test('separates the self license from the additional licenses', () {
      final text = createLicenseText();
      expect(
        text,
        contains(
          '\n\n-------------------------------------------------------------------------------\nAdditional licenses:\n\n',
        ),
      );
    });

    test('the dependency section starts with the first package', () {
      final text = createLicenseText();
      final marker = text.indexOf('Additional licenses:\n\n');
      expect(marker, greaterThan(0));
      final rest = text.substring(marker + 'Additional licenses:\n\n'.length);
      expect(rest, startsWith('package "${allDependencies.first.name}"'));
    });

    test('each package block ends with two newlines', () {
      final text = createLicenseText();
      expect(text, endsWith('\n\n'));
      final marker = text.indexOf('Additional licenses:\n\n');
      final rest = text.substring(marker + 'Additional licenses:\n\n'.length);
      final blocks = rest.split('\n\n');
      // the trailing split yields one empty tail after the final "\n\n"
      expect(
        blocks.where((b) => b.startsWith('package ')),
        hasLength(allDependencies.length),
      );
    });

    test('the self license ends where the dependency separator begins', () {
      // The normal path: the self license comes first and untouched, then
      // the rule + "Additional licenses:" heading introduce the package
      // blocks. The empty-dependencies early return (create_license_text.dart
      // lines 13-15) is unreachable from a test: `allDependencies` is a
      // const list with this package's real dependency tree, so no input
      // can make it empty.
      const separator =
          '\n\n--------------------------------------------------------------------------'
          '-----\nAdditional licenses:\n\n';
      final text = createLicenseText();
      expect(text, contains(separator));
      final self = text.substring(0, text.indexOf(separator));
      expect(self, startsWith('Copyright 2022, domohuhn.'));
      expect(
        self,
        endsWith('EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.'),
      );
      expect(self, isNot(contains('Additional licenses:')));
      expect(self, isNot(contains('package "')));
    });

    test('is deterministic across calls', () {
      expect(createLicenseText(), createLicenseText());
    });
  });
}
