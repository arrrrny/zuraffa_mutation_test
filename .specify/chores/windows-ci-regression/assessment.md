# Chore Assessment: Restore Windows CI Matrix

- **Slug**: windows-ci-regression
- **Created**: 2026-12-31
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/actions/runs/52819156360/job/163500171141
- **Tracking issue**: https://github.com/arrrrny/zuraffa_mutation_test/issues/229
- **Verdict**: in scope
- **Size**: medium

## Report (verbatim or summarized)

Source URL:
- https://github.com/arrrrny/zuraffa_mutation_test/actions/runs/52819156360/job/163500171141
- Host: github.com
- URL policy: allowlisted

GitHub Actions job `163500171141` on commit `35c1f4e6aac6782601a4cfed405a558c6c298443` failed only on `windows-latest`. The `Run tests` step ran `dart test` and ended with 11 failing test groups. Formatting and analysis had already passed.

## Summary

This chore fixes Windows CI coverage that accidentally executes POSIX-only process tests and corrects canonical path handling in monorepo project-root selection. It is maintenance of test and CI behavior, not a new runtime feature.

## Constitution Check

No `.specify/constitution.md` exists in this checkout, so no additional repository constitution constraints were found. Existing conventions require platform guards for POSIX process tests, canonical forward-slash paths for cross-platform comparisons, and a clean analysis/format/test gate.

## Affected Paths

- `test/core/issue99_timeout_sweep_b_test.dart:105` — process-tree acceptance tests call POSIX `ps`, `pgrep`, `pkill`, `sh`, and `kill` without a Windows skip.
- `test/core/issue99_timeout_sweep_c_test.dart:231` — the U105/U142/U143 process suites are not guarded on Windows.
- `test/core/test_runner_drain_test.dart:29` — drain/reset reuse cases use POSIX shell scripts and `pgrep`/`pkill` without a Windows guard.
- `test/core/test_runner_runaway_test.dart:188` — in-flight `_start` process test uses `sh`, `pgrep`, and `pkill` without a Windows guard.
- `test/core/test_selection_project_root_test.dart:63` — monorepo subdirectory resolution is the one Windows-native assertion outside the POSIX integration cluster.
- `lib/src/core/test_selection.dart:380` — `_effectivePackageRoot()` checks a generated pubspec path with native `p.join`, so mixed separators can miss the canonical mock key on Windows.
- `lib/src/core/import_graph.dart:100` — `_libRoot` is canonicalized at the build boundary, but remaining path construction should remain canonical and matrix-tested.

## Proposed Approach

**Preferred**:

1. Apply the repository's established POSIX-only test convention to every plain `test(...)` that requires POSIX executables or shell scripts. Keep tests that are platform-neutral on Windows.
2. Canonicalize the monorepo pubspec lookup and any adjacent path checks in `TestSelectionEngine` so all mock and real-system keys use forward slashes while native file APIs remain supported.
3. Add or strengthen a red test for a Windows-style backslash/mixed-separator pubspec key, then make the smallest production change to pass it.
4. Run the focused project-root and POSIX test files first, then formatting, analysis, and the full suite.

**Alternatives**:

- Skip the entire four process-test files on Windows. This would stop the current CI failures but would unnecessarily remove platform-neutral coverage and is weaker than guarding only POSIX-only cases.
- Convert every process test to Windows-native `taskkill`/PowerShell behavior. That broadens scope and duplicates existing process-tree coverage instead of restoring the intended matrix split.

**Paths likely to change**:

- `test/core/issue99_timeout_sweep_b_test.dart`
- `test/core/issue99_timeout_sweep_c_test.dart`
- `test/core/test_runner_drain_test.dart`
- `test/core/test_runner_runaway_test.dart`
- `test/core/test_selection_project_root_test.dart`
- `lib/src/core/test_selection.dart`

**Verification to run**:

- Focused `dart test` runs for project-root, process-drain, process-runaway, and process timeout suites.
- `dart format --output=none --set-exit-if-changed .`
- `dart analyze --fatal-infos`
- `dart test`
- A subsequent GitHub Actions matrix run for ubuntu, macOS, and Windows.

## Risks & Considerations

- Adding skips too broadly could conceal genuine cross-platform runner defects.
- Applying native separators as keys would break mock/file lookups and violate `canonicalPath` conventions.
- The POSIX suites are expensive and some spawned processes need tear-down cleanup even when a test is skipped.
- CI itself must show that Windows can pass without relying on local macOS assumptions.

## Open Questions

- [NEEDS CLARIFICATION: None; the failing job and affected paths are concrete.]
