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
