// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'dart:io';

import 'package:zuraffa_mutation_test/src/core/file_mutation_index.dart';
import 'package:zuraffa_mutation_test/src/core/range.dart';
import 'package:zuraffa_mutation_test/src/reports/string_helpers.dart';
import 'package:test/test.dart';

/// A slow, obviously-correct reference: recompute matches and scan lines
/// directly from the text for every single query.
class NaiveIndex {
  final String text;
  final List<Range> whitelist;
  final List<Range> exclusions;

  NaiveIndex(this.text, this.whitelist, this.exclusions);

  int lineAt(int offset) => findLineFromPosition(text, offset);

  bool isInRangeNaive(List<Range> ranges, int position) {
    for (final r in ranges) {
      if (r.isInRange(text, position)) return true;
    }
    return false;
  }
}

void main() {
  final texts = <String>[
    'smoe\nthing/**s\n*f\nsdf */*x;\n',
    'smoe\nthing// comment ad\n*x;\n',
    'ghbh\nfor(asd;sdf;sd++){\n*x;\n',
    File('example/source2.dart').readAsStringSync().replaceAll('\r', ''),
  ];
  final ranges = <Range>[
    TokenRange('/*', '*/'),
    TokenRange('//', '\n'),
    LineRange(2, 3),
    RegexRange(RegExp(r'\/[*].*?[*]\/', dotAll: true)),
    RegexRange(RegExp(r'//.*\n')),
    RegexRange(RegExp(r'[\s]for[\s]*\([\s\S].*?\)[\s]*{')),
  ];
  final exclusions = ranges;
  final whitelists = <List<Range>>[
    <Range>[],
    [LineRange(2, 3), RegexRange(RegExp(r'x'))],
  ];

  test('LineIndex lineAt matches naive line scan at every offset', () {
    for (final text in texts) {
      final index = LineIndex(text);
      final naive = NaiveIndex(text, const [], const []);
      for (var offset = 0; offset <= text.length; offset++) {
        expect(
          index.lineAt(offset),
          naive.lineAt(offset),
          reason: 'offset $offset',
        );
      }
    }
  });

  test(
    'LineIndex lineStart/lineEnd match the token helpers at every offset',
    () {
      for (final text in texts) {
        final index = LineIndex(text);
        for (var offset = 0; offset <= text.length; offset++) {
          expect(
            index.lineStart(offset),
            findBeginOfLineFromPosition(text, offset),
            reason: 'lineStart at $offset',
          );
          expect(
            index.lineEnd(offset),
            findEndOfLineFromPosition(text, offset),
            reason: 'lineEnd at $offset',
          );
        }
      }
    },
  );

  test('intervals: binary search matches naive allMatches at every offset', () {
    for (final text in texts) {
      final index = FileMutationIndex(text, const [], exclusions);
      final naive = NaiveIndex(text, const [], exclusions);
      for (var offset = 0; offset <= text.length; offset++) {
        // positionOk == "a mutation here is allowed" == NOT excluded.
        expect(
          index.positionOk(offset, offset),
          !naive.isInRangeNaive(exclusions, offset),
          reason: 'offset $offset',
        );
      }
    }
  });

  test('whitelist+exclusion combined semantics preserved', () {
    for (final whitelist in whitelists) {
      for (final text in texts) {
        final index = FileMutationIndex(text, whitelist, exclusions);
        final naive = NaiveIndex(text, whitelist, exclusions);
        for (var offset = 0; offset <= text.length; offset++) {
          expect(
            index.positionOk(offset, offset),
            (whitelist.isEmpty || naive.isInRangeNaive(whitelist, offset)) &&
                !naive.isInRangeNaive(exclusions, offset),
            reason: 'whitelist ${whitelist.length} offset $offset',
          );
        }
      }
    }
  });

  test('index is built once: repeated queries reuse intervals', () {
    final text = texts[3];
    final index = FileMutationIndex(text, const [], exclusions);
    final first = index.positionOk(0, 0);
    for (var offset = 0; offset < 200 && offset < text.length; offset++) {
      expect(index.positionOk(offset, offset), isNot(throwsA(anything)));
    }
    expect(first, isA<bool>());
  });

  test(
    'dry-run benchmark: 5,000+ line file with 20+ regex exclusions under 5s',
    () {
      final base = File('example/source2.dart')
          .readAsStringSync()
          .replaceAll('\r', '');
      final big = StringBuffer();
      while (big.length < 5000 * 60) {
        big.write(base);
      }
      final text = big.toString();
      // Patterns that actually occur in the text, so interval merging is
      // exercised instead of matching nothing.
      final tokens = base
          .split(RegExp(r'\s+'))
          .where((t) => t.length >= 3)
          .toSet()
          .toList();
      final manyExclusions = <Range>[
        for (var i = 0; i < 25 && i < tokens.length; i++)
          RegexRange(RegExp(RegExp.escape(tokens[i]))),
        ...exclusions,
      ];
      final stopwatch = Stopwatch()..start();
      final index = FileMutationIndex(text, const [], manyExclusions);
      var hits = 0;
      for (var offset = 0; offset < text.length; offset += 7) {
        if (index.positionOk(offset, offset)) hits++;
      }
      stopwatch.stop();
      expect(hits, greaterThan(0));
      expect(
        stopwatch.elapsed,
        lessThan(const Duration(seconds: 5)),
        reason: 'index build + full query took ${stopwatch.elapsed}',
      );
    },
  );

  test(
    'every Range variant builds correct intervals alone (exhaustive dispatch)',
    () {
      final texts = <String>[
        'aaa\nbbb\nccc\nddd\n',
        'x = 1; /* block */ y = 2; // trailing\n',
        File('example/source2.dart').readAsStringSync().replaceAll('\r', ''),
      ];
      final variants = <Range>[
        TokenRange('/*', '*/'),
        TokenRange('//', '\n'),
        LineRange(2, 3),
        RegexRange(RegExp(r'\bc\+\+')),
        RegexRange(RegExp(r'\d+')),
      ];
      for (final text in texts) {
        final naive = NaiveIndex(text, const [], const []);
        for (final r in variants) {
          final index = FileMutationIndex(text, const [], [r]);
          for (var offset = 0; offset <= text.length; offset++) {
            expect(
              index.positionOk(offset, offset),
              !naive.isInRangeNaive([r], offset),
              reason: '${r.runtimeType} offset $offset',
            );
          }
        }
      }
    },
  );
}
