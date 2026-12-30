## Summary

Fix the Windows CI failure in GitHub Actions job 163500171141 by skipping POSIX-only process tests on Windows and canonicalizing monorepo `projectRoot` pubspec lookups.

## Changes

| File | Change |
|------|--------|
| `lib/src/core/test_selection.dart` | Canonicalize the monorepo pubspec lookup before filesystem checks. |
| `test/core/test_selection_project_root_test.dart` | Add Windows-style `projectRoot` monorepo coverage. |
| `test/core/issue99_timeout_sweep_b_test.dart` | Skip U99b/U99i/U99j on Windows. |
| `test/core/issue99_timeout_sweep_c_test.dart` | Skip U105/U142/U143 on Windows. |
| `test/core/test_runner_drain_test.dart` | Skip POSIX shell/pgrep/pkill drain tests on Windows. |
| `test/core/test_runner_runaway_test.dart` | Skip the POSIX in-flight `_start` test on Windows. |

## Verification

- `dart format --output=none --set-exit-if-changed .` — passed, 173 files with 0 changes.
- `dart analyze --fatal-infos` — passed, no issues.
- Focused project-root/drain/runaway tests — passed, 16 tests.
- Focused POSIX timeout suites — passed, 6 tests.
- `dart test -j 2` — passed, all 823 tests in 18:28.
- `git diff --check` — passed.
- `zfa tdd verify --branch` — `PASS_WITH_GAPS` (same-commit test and behavior for `test/core/test_selection_project_root_test.dart`); test-after waiver recorded below.

## TDD record

Test-after waiver: 2026-12-31 — the Windows-only failure was observed in GitHub Actions run [52819156360](https://github.com/arrrrny/zuraffa_mutation_test/actions/runs/52819156360/job/163500171141), before the fix. The local macOS environment cannot reproduce `windows-latest`; the project-root Windows-style regression test and POSIX Windows skips are included in this commit.

## Skills

skill sync: n/a

Assessment: [.specify/chores/windows-ci-regression/assessment.md](.specify/chores/windows-ci-regression/assessment.md)

Closes #229
