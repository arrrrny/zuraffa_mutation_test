# Chore Issue: Publish zuraffa_mutation_test 2.0.1

- **Slug**: release-2-0-1
- **Fetched**: 2026-12-20T16:21:17Z
- **Issue**: 44
- **URL**: https://github.com/arrrrny/zuraffa_mutation_test/issues/44
- **State**: open
- **Author**: arrrrny
- **Labels**: chore, high

## Body

Prepare and publish `zuraffa_mutation_test` 2.0.1 from merged master `e0c0217`, packaging the explicit local-scope behavior merged in PR #43.

The operator explicitly selected the 2.0.1 patch release to unblock the fleet dependency migration quickly. This release does not introduce additional runtime behavior beyond the already reviewed and merged PR #43.

## Scope

- Bump `pubspec.yaml` and `lib/src/version.dart` to 2.0.1.
- Move the two Unreleased changelog entries into the 2.0.1 section and update README/PUBLISH migration wording.
- Regenerate generated license metadata with the repository's generator.
- Resolve and validate the committed lockfile, formatting, analysis, tests, compile, and publish dry-run.
- Open a pool-reviewed PR; publish manually only after the pool merges it.

## Acceptance criteria

- [ ] The release PR contains only release metadata, generated metadata, documentation, and evidence.
- [ ] `mutationTestVersion()` and `--version` report 2.0.1.
- [ ] The clean-checkout release gate passes.
- [ ] After pool merge, `scripts/release.sh staging` and `scripts/release.sh production` publish 2.0.1 and verify the registry, tag, and GitHub release.

## Process note

The earlier PR #43 documentation recommended a new major version because unattended local full runs now refuse by default. The operator has explicitly overridden that versioning recommendation for this release; the breaking behavior and migration are called out in the 2.0.1 changelog and README.

## Comments

None.
