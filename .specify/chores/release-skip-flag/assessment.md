# Chore Assessment: release.sh --skip / SKIP_LOCAL_CHECKS fast path

- **Slug**: release-skip-flag
- **Created**: 2026-12-26T17:30:00Z
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/86
- **Verdict**: in scope
- **Size**: small

## Report (verbatim or summarized)

Issue #86: `zuraffa_mutation_test/scripts/release.sh` has no `--skip` /
`SKIP_LOCAL_CHECKS` support, so a fast release (version/CHANGELOG/cross-dependency
bump) pays the full pristine-clone gate every time (`pub get --enforce-lockfile`,
format, `analyze --fatal-infos`, the full test suite, compile, `pub publish
--dry-run`). Observed: `scripts/release.sh production --skip` ran the whole gate
(10+ minutes) and did not publish any faster — the flag was silently ignored.
Mirror the contract in `zuraffa_ci/scripts/release.sh` (`--skip` parsing and the
skipped-step block).

## Summary

Add an explicit `--skip` flag (and `SKIP_LOCAL_CHECKS=1`) to
`scripts/release.sh` that skips the release-gate steps in production while still
enforcing the production preflight and running every publish/tag/push/release/
verify step. A chore (tooling/ops change), not a bug or feature.

## Constitution Check

No `.specify/constitution.md` in the repo; nothing to violate. The change stays
within the issue: `scripts/release.sh` + its docs (`PUBLISH.md`), no refactors.

## Affected Paths

- `scripts/release.sh` — add `--skip` / `SKIP_LOCAL_CHECKS=1`; skip the gate
  steps (printing each where it would run + a summary); keep the production
  preflight (clean tree, unused tag, release commit on the default branch) and
  the publish/tag/push/release/verify steps; document in the header.
- `PUBLISH.md` — document the flag (release flows are documented there).

## Proposed Approach

**Preferred**: mirror `zuraffa_ci/scripts/release.sh`.

1. Parse `--skip` (positional environment unchanged) and honor
   `SKIP_LOCAL_CHECKS=1`; never imply `--skip` — it must be explicit.
2. With skip: print each gate step as `SKIPPED (--skip): …` where it would run,
   skip the pristine-clone gate, and take the production path straight through
   to `dart pub publish --force`, tag, push-tag, GitHub release, and the
   post-publish resolve verification. Repeat the skipped steps in a summary.
3. Keep the production preflight intact with skip: clean tree, unused tag (die
   if the tag already exists — `--skip` requires a fresh tag), release commit on
   `origin/master`, pub credentials. Without `--skip`, behavior is unchanged.
4. Document the flag in the script header and `PUBLISH.md`; note it is for the
   development line and CI still grades every commit. The repo has no separate
   publish-check step — its gate's `dart pub publish --dry-run` is the analog.

**Verification to run**: a hermetic bash test (`test/shell/release_skip_test.sh`)
that runs the real script against a throwaway git repo with stubbed `dart`/`gh`/
`curl` and asserts: with `--skip` the gate commands are absent and the publish
steps present; without `--skip` the full gate still runs; `SKIP_LOCAL_CHECKS=1`
matches `--skip`; preflight (dirty tree, existing tag) still aborts under
`--skip`. Red first (current script ignores the flag), then green. `bash -n` /
shellcheck on the script.

## Risks & Considerations

- The release section writes the GitHub-release notes from the gate's scratch
  tree; when the gate is skipped that tree does not exist, so the notes file
  must fall back to a temp file (otherwise the skip path dies on an unbound
  `$GATE_ROOT`).
- `--skip` must never imply skipping the preflight or the publish steps; the
  test asserts both the skipped and the surviving steps explicitly.
- A real `production --skip` was not run against pub.dev (it would upload the
  package); the step sequence is proven under stubs. The non-`--skip` path is
  unchanged and proven by the stub test asserting the full gate still runs.

## Open Questions

- [NEEDS CLARIFICATION: none — the issue body is complete and unambiguous; the
  acceptance checklist has 4 items, all implementable as above.]
