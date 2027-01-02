---
slug: "schemata-e2e-timeout"
status: active
created: "2027-01-02"
reverted_at: ""
severity: medium
owner_repo: "arrrrny/zuraffa_mutation_test"
issue_url: "https://github.com/arrrrny/zuraffa_mutation_test/issues/273"
issue_number: 273
files:
  - "test/schemata_e2e_test.dart:137"
  - "test/schemata_e2e_test.dart:179"
markers:
  - "WORKAROUND(schemata-e2e-timeout)"
---

# Workaround: schemata E2E timeout under full-suite load

## Why

- **Misfire symptom**: `test/schemata_e2e_test.dart: schemata matches classic verdicts and compiles once per batch` failed with `TimeoutException after 0:00:30.000000` during the full `dart test -j 2` run.
- **Command that failed**: `dart test -j 2` on branch `fix/wave-1-mt-g1-g5` at base `f5187eb245b9723e1c969da04ae22b0eec30fbb1` with the Wave 1 changes.
- **Root cause**: the E2E test is close to the default 30-second per-test timeout. It passes in isolation in 28 seconds but exceeds the default budget when the full suite runs under parallel load.
- **Why blocked now**: the proper fix requires a separate E2E test/fixture optimization and is outside the Wave 1 G1/G3/G4/G5 implementation scope.

## What

- `test/schemata_e2e_test.dart:137`: added the required inline workaround marker.
- `test/schemata_e2e_test.dart:179`: raised this test's timeout from the default 30 seconds to 60 seconds. No assertion was skipped or relaxed.

Inline marker:

```text
WORKAROUND(schemata-e2e-timeout): https://github.com/arrrrny/zuraffa_mutation_test/issues/273 — .workarounds/schemata-e2e-timeout/workaround.md
```

## Upstream / Tracking Issue

- **Issue**: https://github.com/arrrrny/zuraffa_mutation_test/issues/273
- **Owner repo**: `arrrrny/zuraffa_mutation_test`
- **Release / condition to unblock**: after the E2E test is optimized to fit its timeout budget reliably and the tracking issue is closed.

## Proper Implementation Plan

1. Remove the temporary 60-second timeout and inline marker from `test/schemata_e2e_test.dart`.
2. Optimize the schemata E2E fixture or its compile/run path so the complete test fits comfortably within the default timeout under full-suite load.
3. Keep the existing verdict and compile-count assertions unchanged and verify the test in isolation and in the full `dart test -j 2` suite.

## Exit Criteria

- [ ] Upstream/tracking issue #273 is closed or the proper fix is verified available locally.
- [ ] Zero `WORKAROUND(schemata-e2e-timeout)` markers remain anywhere in the repository.
- [ ] The temporary timeout override is removed.
- [ ] The proper implementation passes unit/integration tests and analyzer/linter.
- [ ] TDD verification (`speckit.tdd.verify`, plus `zfa tdd verify` on Dart/Flutter repos) passes.
