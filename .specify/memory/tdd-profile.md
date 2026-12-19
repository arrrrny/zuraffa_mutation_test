---
detected_at: 47674ad
ecosystems: [dart]
default: dart
stacks:
  dart:
    cwd: .
    runner: dart test
    single: dart test {file} -n "{name}"
    file: dart test {file}
    suite: dart test -j 2
    watch: null
    coverage: dart test --coverage=coverage -j 2
    mutation: null
    acceptance: null
    property: null
    approval: null
    contract: null
    test_glob: "test/**/*_test.dart"
    exemplar:
      unit: test/configuration/parse_xml_test.dart
      integration: test/core/test_runner_test.dart
    helpers:
      - test/core/mock_system_interactions.dart
      - test/core/mock_test_runner.dart
      - test/core/mock_platform_factory.dart
verified: [single, file, suite]
suite_baseline: green
suite_seconds: 84
---

# TDD Stack Profile

## Conventions to match

- Pure Dart package (no Flutter). Tests live under `test/` mirroring `lib/src/`;
  file names end in `_test.dart`.
- Assertions use `package:test` `expect`. Doubles are hand-written fakes in
  `test/core/mock_system_interactions.dart` / `mock_test_runner.dart` /
  `mock_platform_factory.dart`.
- No `dart_test.yaml`; concurrency is capped by flag only (`-j 2`, fleet rule).

## Notes and constraints

- Full suite ~85-225 s under pool-host load; use targeted files per cycle.
- POSIX-only process tests `skip` on Windows.
- Pre-existing `report_data_test.dart` timing flakes (assert `Elapsed:
  0:00:00`) are host-load sensitive; recorded red at baselines.
- No mutation/property/acceptance tooling configured for this package itself;
  the audit falls back to trace checking plus deliberate mutants.
