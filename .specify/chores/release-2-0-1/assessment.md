# Chore Assessment: Publish zuraffa_mutation_test 2.0.1

- **Slug**: release-2-0-1
- **Created**: 2026-12-20T16:21:17Z
- **Source**: https://github.com/arrrrny/zuraffa_mutation_test/issues/44
- **Verdict**: in scope
- **Size**: small

## Report

Package the already merged explicit local-scope behavior from PR #43 as 2.0.1 so dependent packages can migrate quickly. The operator explicitly selected the patch version despite PR #43's original major-version recommendation.

## Summary

This is release preparation, not new feature work. It updates versioned metadata, release documentation, generated license metadata, and validation evidence for behavior already reviewed and merged on master.

## Constitution Check

`.specify/memory/constitution.md` is an unconfigured template and imposes no additional constraint. `PUBLISH.md` requires a release PR before publication and a pristine-clone gate before anything ships. The operator's explicit 2.0.1 decision is recorded in issue #44 and the changelog; no runtime behavior is changed by this chore.

## Affected Paths

- `pubspec.yaml` and `lib/src/version.dart` — synchronized 2.0.1 version sources.
- `CHANGELOG.md`, `README.md`, `PUBLISH.md` — 2.0.1 notes and explicit-scope migration.
- `lib/src/oss_licenses.dart` — generated package metadata, refreshed only through `dart_pubspec_licenses`.
- `.specify/chores/release-2-0-1/` — issue, assessment, implementation and PR evidence.

## Proposed Approach

Update the two version sources and documentation, run the generator sequentially against the 2.0.1 tree, inspect its diff, then run formatting, analysis, version tests, the full suite with concurrency capped at two, compile/help/version checks, and publish dry-run. Commit and open a PR closing #44. Let the pool review and merge; publish only afterward from fresh merged master with `scripts/release.sh staging` then `production`.

**Verification to run**:
- `dart pub get --enforce-lockfile`
- `dart format --output=none --set-exit-if-changed .`
- `dart analyze`
- `dart test -j 2`
- `dart test -j 2 test/version_test.dart test/license_report_test.dart`
- `dart compile exe bin/mutation_test.dart`, then `--version` and `--help`
- `dart pub publish --dry-run`

## Risks & Considerations

- The merged scope guard is behaviorally breaking despite the operator-selected patch version; the changelog and README must state the required flags prominently.
- The current generator differs from the historical generated file and lockfile resolution; inspect the complete generated diff rather than assuming a version-only change.
- Do not publish before pool merge or bypass the clean-checkout release gate.

## Open Questions

- None for preparation. Publication remains a post-merge step.
