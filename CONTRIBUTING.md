## Contribution workflow

You can contribute to this repository using the github workflow:

- Create a new branch and apply your changes.
- Make sure that all tests pass and that there are no conflicts with main.
- Open a pull request. Describe your changes in the PR. Also explain why you think that your change is useful or how it improves the code.
- Wait for a review of your PR. In case there are any open tasks, apply the requested changes.
- Once approved, your PR will be merged to the main branch.

## PR scope and CI-hotfix commits

Record of a scope deviation, for future intake (follow-up to PR #178 / #155):

- Issue #155's in-scope list for its fix was only
  `lib/src/core/ast_mutation.dart` and `test/core/ast_mutation_test.dart`.
- PR #178 (`fix/issue-155`) also touched
  `lib/src/reports/html_report/html_body.dart`,
  `lib/src/reports/string_helpers.dart`, and
  `test/core/issue99_timeout_sweep_test.dart` (commit `7dbb7db`, a
  windows-latest CI hotfix: absolute report paths + POSIX-only test
  scoping). The #155 argument-swap fix is complete and independently
  useful; the three windows files are additive CI repair that was bundled
  to keep the windows-latest job green, and they stay because they are
  required for windows-latest CI green.

Recommendation: keep CI-hotfix commits and their files out of issue-fix
PRs in future, so an issue-fix PR's diff stays within its in-scope files.
When a CI-hotfix commit must ride along to keep a job green, say so in the
PR body and let a follow-up record the deviation rather than hiding it.

A second scope deviation, for future intake (follow-up to PR #176 / #154):

- Issue #154's in-scope list for its fix was only
  `lib/src/core/ast_mutation.dart` and `test/core/ast_mutation_test.dart`.
- PR #176 (`fix/issue-154`, merge `f15245c`) landed with 3 files, +25/−3
  (`git diff --numstat <merge>^1 <merge>`):
  - `lib/src/core/ast_mutation.dart` +5/−2 — the #154 awaited-call unwrap (in scope).
  - `test/core/ast_mutation_test.dart` +17/−0 — the #154 tests (in scope).
  - `lib/src/core/test_selection.dart` +3/−1 — `canonicalPath` on the returned
    roots/root (a Windows path-canonicalization fix, OUT of #154's scope). It
    stayed: windows-latest CI needs it.
- The larger Windows fix (7 files, commit `1d89e6f`) was NOT part of PR #176's
  merge — it landed as a separate master commit. `490d6472` reverted 3 of its
  files (`lib/src/reports/string_helpers.dart`,
  `test/core/issue99_timeout_sweep_test.dart`, `test/core/test_runner_test.dart`)
  because 1d89e6f's versions did not compile against the locked test package;
  master's versions of those 3 files (via `1e1d697`, PR #149) already carry
  equivalent Windows fixes (`basename` fallback + absolute-path handling in
  string_helpers.dart; `_posixOnly` skips in the two test files). The Windows
  fix is therefore complete on master; only the record was missing.

Decision: split out. The Windows CI fix is a separate lane; only
`test_selection.dart` strayed into PR #176's merge, and it stays because
windows-latest needs it. Keep CI-hotfix commits and their files out of
issue-fix PRs in future (same recommendation as the #178/#210 entry above);
when a CI-hotfix commit must ride along to keep a job green, say so in the
PR body and let a follow-up record the deviation rather than hiding it.

## Full test suite

Run the whole suite with `dart test -j 2` (concurrency capped at 2 on shared
hosts). It must stay fully green; a clean full-suite run is the evidence for
acceptance items that require it.

Verified 2026-12-26 on master: `dart test -j 2` → 568 passed, 0 failed, exit 0
(~35 min; the CLI/e2e tests spawn real processes and dominate wall time).

## Contributor License Agreement

By contributing to this repository (e.g. by submitting a pull request):
- You warrant that you have the right to contribute the material.
- You confirm that your work is licensed under the same license as the other code in this repository (see LICENSE).
- You agree to future changes to the licensing.
