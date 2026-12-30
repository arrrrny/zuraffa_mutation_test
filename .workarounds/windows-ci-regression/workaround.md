# Windows CI Regression Workaround

## Why

GitHub Actions job [163500171141](https://github.com/arrrrny/zuraffa_mutation_test/actions/runs/52819156360/job/163500171141) failed on `windows-latest` at commit `35c1f4e6aac6782601a4cfed405a558c3c298443`.

Formatting and analysis passed, but `dart test` failed in POSIX-only process integration tests and in monorepo `projectRoot` selection. The repository misfire is tracked by issue [#229](https://github.com/arrrrny/zuraffa_mutation_test/issues/229).

## What

Files and changes are to be recorded in `implement.md` after implementation.

Temporary compensation applied:

- `lib/src/core/test_selection.dart:389-390`: canonicalize the monorepo pubspec lookup with `canonicalPath(p.join(candidate, 'pubspec.yaml'))`.
- `test/core/test_selection_project_root_test.dart:114-162`: pin Windows-style project-root and canonical monorepo package resolution.
- `test/core/issue99_timeout_sweep_b_test.dart:15,141,239,352`: guard U99b/U99i/U99j with `_posixOnly` on Windows.
- `test/core/issue99_timeout_sweep_c_test.dart:15,324,367,406`: guard U105/U142/U143 with `_posixOnly` on Windows.
- `test/core/test_runner_drain_test.dart:15,92,141,196`: guard POSIX shell/pgrep/pkill drain tests on Windows.
- `test/core/test_runner_runaway_test.dart:16,233`: guard the POSIX in-flight `_start` test on Windows.

## Opened issue

- https://github.com/arrrrny/zuraffa_mutation_test/issues/229

## Proper implementation plan

1. Add failing-first Windows/path assertions.
2. Add platform guards to POSIX-only test wrappers.
3. Canonicalize `_effectivePackageRoot()` path construction and add matrix coverage.
4. Run formatting, analysis, focused tests, and the full suite.
5. Open and verify a PR on the GitHub Actions matrix.

## Exit criteria

- Issue #229 is closed by a PR whose Windows matrix is green.
- No POSIX-only process test relies on `sh`/`ps`/`pgrep`/`pkill` while running on Windows.
- The monorepo `projectRoot` resolution test passes on Windows.
- The workaround ledger and temporary workaround comments are removed or explicitly superseded after the issue is resolved.
