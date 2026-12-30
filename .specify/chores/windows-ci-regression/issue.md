# Chore Issue: Restore Windows CI Matrix

- **Slug**: windows-ci-regression
- **Fetched**: 2026-12-31T00:00:00Z
- **Issue**: 229
- **URL**: https://github.com/arrrrny/zuraffa_mutation_test/issues/229
- **State**: open
- **Author**: arrrrny
- **Labels**: bug

## Body

The Windows `dart test` matrix run fails because POSIX-only process integration tests execute on `windows-latest`, and monorepo `projectRoot` selection misses one canonical pubspec path on Windows.

## Scope

- Guard POSIX-only process tests with the repository's Windows skip convention.
- Canonicalize the monorepo pubspec lookup in `TestSelectionEngine`.
- Verify focused tests, formatting, analysis, and the full suite.

## Acceptance criteria

- [ ] No POSIX-only process test executes on Windows.
- [ ] The monorepo `projectRoot` test passes on Windows.
- [ ] `dart format --output=none --set-exit-if-changed .` passes.
- [ ] `dart analyze --fatal-infos` passes.
- [ ] `dart test` passes locally and in the GitHub Actions matrix.

## Comments

None.
