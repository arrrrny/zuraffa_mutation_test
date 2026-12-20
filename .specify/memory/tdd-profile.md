---
detected_at: 1408e0a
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
suite_baseline: red
suite_seconds: 84
---

# TDD Stack Profile

## Conventions to match

- Pure Dart package (no Flutter). Tests live under `test/` mirroring `lib/src/`
  (`test/configuration/`, `test/core/`, `test/reports/`); file names end in
  `_test.dart`.
- Assertions use `package:test` `expect` with `equals`, `throwsA`, `isTrue`.
  No mocking library — doubles are hand-written fakes in
  `test/core/mock_system_interactions.dart` (extends `SystemInteractions`),
  `test/core/mock_test_runner.dart`, `test/core/mock_platform_factory.dart`.
- `MockSystemInteractions` fakes filesystem writes and console output; reuse it
  for any test touching `SystemInteractions` rather than touching real files.
- Existing exemplars: `test/configuration/parse_xml_test.dart` (config parsing
  unit tests), `test/core/test_runner_test.dart` (real-process runner tests,
  `@Timeout`-annotated), `test/core/system_interactions_test.dart`.
- No `dart_test.yaml`; concurrency cap is by flag only (`-j 2` — fleet rule).

## Notes and constraints

- Full suite takes ~84–225 s depending on host load; per-cycle runs use
  targeted files, with a full `dart test -j 2` before each commit.
- `test/full_test.dart` and `test/example*_test.dart` run real mutation sweeps
  on the example project — they are the slow part of the suite.
- Pre-existing baseline reds (timing flakes under load, not feature-related):
  `test/reports/report_data_test.dart` "With data write command line report"
  and "no data write command line report" both assert `Elapsed: 0:00:00`.
- POSIX-only process tests must `skip` on Windows (`Platform.isWindows`).
- No mutation/property/acceptance tooling configured for this package itself;
  the audit falls back to trace checking plus deliberate mutants.
