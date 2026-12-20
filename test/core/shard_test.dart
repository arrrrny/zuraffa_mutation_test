// Copyright 2026, domohuhn.
// License: BSD-3-Clause
// See LICENSE for the full text of the license

import 'package:zuraffa_mutation_test/src/core/core.dart';
import 'package:test/test.dart';

void main() {
  group('Shard.parse', () {
    test('U1: accepts 1/4', () {
      final shard = Shard.parse('1/4')!;
      expect(shard.index, 1);
      expect(shard.total, 4);
    });

    test('U2: rejects out-of-range and malformed specs', () {
      for (final bad in ['0/4', '3/2', '1/0', 'a/b', '1', '', '-1/4', '2/2x']) {
        expect(
          () => Shard.parse(bad),
          throwsA(isA<MutationError>()),
          reason: '"$bad" must be rejected',
        );
      }
      expect(() => Shard.parse('5/4'), throwsA(isA<MutationError>()));
    });
  });

  group('Shard partition', () {
    test('U3: M=10 over 4 shards gives sizes 3,3,2,2, disjoint, complete', () {
      final sizes = [
        Shard(1, 4).sliceLength(10),
        Shard(2, 4).sliceLength(10),
        Shard(3, 4).sliceLength(10),
        Shard(4, 4).sliceLength(10),
      ];
      expect(sizes, [3, 3, 2, 2]);
      final seen = <int>{};
      for (final i in [1, 2, 3, 4]) {
        final (start, end) = Shard(i, 4).sliceBounds(10);
        for (var k = start; k < end; k++) {
          expect(seen.add(k), isTrue, reason: 'index $k must not repeat');
        }
      }
      expect(seen.length, 10);
      expect(seen, containsAllInOrder([0, 3, 6, 8]));
    });

    test('U4: M=0 yields empty slices without crash', () {
      final (start, end) = Shard(1, 4).sliceBounds(0);
      expect(start, 0);
      expect(end, 0);
    });

    test('U5: M=3 over 5 shards fills 3, leaves 2 empty', () {
      final sizes = [for (var i = 1; i <= 5; i++) Shard(i, 5).sliceLength(3)];
      expect(sizes, [1, 1, 1, 0, 0]);
    });

    test('U6: Shard(1,1) covers everything', () {
      final (start, end) = Shard(1, 1).sliceBounds(7);
      expect(start, 0);
      expect(end, 7);
    });

    test('U6b: sliceBoundsAt restricts the shard slice to one file', () {
      // Plan of 10 across two files: A holds mutants 0..5, B holds 6..9.
      expect(Shard(1, 2).sliceBoundsAt(6, 0, 10), (0, 5));
      expect(Shard(2, 2).sliceBoundsAt(6, 0, 10), (5, 6));
      expect(Shard(1, 2).sliceBoundsAt(4, 6, 10), (0, 0));
      expect(Shard(2, 2).sliceBoundsAt(4, 6, 10), (0, 4));
    });
  });
}
