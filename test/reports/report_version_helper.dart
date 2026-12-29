// Shared helper for the report tests: every report embeds the program version
// ("mutation-test version: X"), whose length grew 28 -> 29 with the
// 2.0.9 -> 2.0.10 bump. Offsets/lengths measured against 2.0.9 are shifted by
// the current delta so a version bump can't silently break them.
import 'package:zuraffa_mutation_test/src/version.dart';

int versionOffset(int measuredWith209) =>
    measuredWith209 +
    (mutationTestVersion().length - 'mutation-test version: 2.0.9'.length);
