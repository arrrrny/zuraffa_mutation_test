# Chore Implementation: Restore Windows CI Matrix

- **Slug**: windows-ci-regression
- **Implemented**: 2026-12-31
- **Assessment**: ./assessment.md
- **Status**: applied

## Summary

Added Windows guards to POSIX-only process integration tests and canonicalized the monorepo pubspec lookup used by test selection. The change keeps POSIX process coverage on POSIX hosts and prevents Windows path separators from breaking project-root resolution.

## Changes

| File | Change | Notes |
|------|--------|-------|
| `lib/src/core/test_selection.dart` | Modified | Canonicalizes the monorepo pubspec lookup before filesystem checks. |
| `test/core/test_selection_project_root_test.dart` | Modified | Adds Windows-style `projectRoot` coverage for monorepo subdir package resolution. |
| `test/core/issue99_timeout_sweep_b_test.dart` | Modified | Skips U99b/U99i/U99j on Windows. |
| `test/core/issue99_timeout_sweep_c_test.dart` | Modified | Skips U105/U142/U143 on Windows. |
| `test/core/test_runner_drain_test.dart` | Modified | Skips POSIX shell/pgrep/pkill drain tests on Windows. |
| `test/core/test_runner_runaway_test.dart` | Modified | Skips the POSIX in-flight `_start` test on Windows. |
| `.specify/chores/windows-ci-regression/*` | Added | Chore assessment, issue record, implementation draft, and issue draft. |
| `.workarounds/windows-ci-regression/workaround.md` | Added | Records the repo misfire and remediation. |

## Diff Highlights

- `_effectivePackageRoot()` now uses `canonicalPath(p.join(candidate, 'pubspec.yaml'))`.
- The POSIX timeout, drain, and runaway suites use `Platform.isWindows ? 'POSIX-only process test' : null` skips.
- The project-root test includes a Windows-style absolute root and canonical forward-slash mock keys.

## Verification

- `dart format ...` on changed Dart files → passed; 4 test files reformatted.
- `dart format --output=none --set-exit-if-changed .` → passed; 173 files, 0 changed.
- `dart analyze --fatal-infos` → passed; no issues.
- `dart test test/core/test_selection_project_root_test.dart test/core/test_runner_drain_test.dart test/core/test_runner_runaway_test.dart` → passed; all 16 tests.
- `dart test test/core/issue99_timeout_sweep_b_test.dart test/core/issue99_timeout_sweep_c_test.dart` → passed; all 6 tests.
- `git diff --check` → passed.
- `dart test -j 2` → passed; all 823 tests passed in 18:28.

## Deviations from Assessment

None.

## Follow-ups

- Verify the PR matrix on Windows, macOS, and Ubuntu.
- Close issue #229 after the matrix is green and the PR merges.
- Revisit/remove the workaround record and inline workaround comments when issue #229 is resolved.
