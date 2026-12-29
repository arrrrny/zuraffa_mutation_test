#!/usr/bin/env bash
# Release flow for zuraffa_mutation_test, a pub.dev package.
#
#   scripts/release.sh development   rehearsal: release gate + pub dry-run, ships nothing
#   scripts/release.sh staging       same as development (pub.dev has no staging tier)
#   scripts/release.sh production    release gate, then publish, tag, GitHub release, verify
#   scripts/release.sh production --skip
#                                    fast path: skips the gate, keeps the preflight
#                                    and publish/tag/release/verify
#
# --skip (or SKIP_LOCAL_CHECKS=1) skips the release-gate steps in production —
# the pristine clone, pub get --enforce-lockfile, format, analyze, test,
# compile, and publish --dry-run — and prints each where it would run plus a
# summary. The production preflight (clean tree, unused tag, release commit on
# the default branch) and every publish/tag/push/release/verify step still run.
# Intended for the development line only: a release without --skip runs the full
# gate exactly as today, and CI grades every commit either way.
#
# The release gate is the fleet's hard rule: a release is proven only by CI's
# clean checkout. Every gate step runs in a pristine `git clone` of the exact
# release commit with the commands of .github/workflows/dart.yml, in the same
# order, before anything is pushed or published. The script never edits the
# version: the release version and its CHANGELOG section land on master through
# a PR first, so "the release commit" is always an ancestor of master.
set -euo pipefail

ENVIRONMENT=""
PKG="$(grep -m1 '^name:' pubspec.yaml | awk '{print $2}')"
VER="$(grep -m1 '^version:' pubspec.yaml | awk '{print $2}')"
REGISTRY="${PUBLISH_REGISTRY:-https://pub.dev}"
DEFAULT_BRANCH="${DEFAULT_BRANCH:-master}"
TAG="v$VER"
# The gate re-runs ONLY the files that failed, once, in isolation. Timing and
# process-kill tests flake under load; a second failure aborts the release.
FLAKE_RETRY="${FLAKE_RETRY:-1}"

log() { printf '\n==> %s\n' "$*"; }
run() { printf '+ %s\n' "$*"; "$@"; }
milestone() { printf 'MILESTONE: %s — %s\n' "$1" "$2"; }
die() {
  GATE_FAILED=1
  printf '\nRELEASE ABORTED: %s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'USAGE'
Usage: scripts/release.sh <development|staging|production> [--skip]

  --skip   skip the release gate (pristine clone of the release commit, then
           pub get --enforce-lockfile, format, analyze, test, compile, publish
           --dry-run) and the publish-check in production. The production
           preflight (clean tree, unused tag, release commit on the default
           branch) and every publish/tag/push/release/verify step still run;
           each skipped step is printed where it would run and repeated in a
           summary.
  SKIP_LOCAL_CHECKS=1 is equivalent to --skip.

Intended for the development line only: a release without --skip runs the full
gate exactly as today, and CI grades every commit either way.
USAGE
}

# Argument parsing: one positional <environment> plus the explicit --skip flag.
# --skip is never implied; SKIP_LOCAL_CHECKS=1 is the environment equivalent.
SKIP=false
SKIP_FROM_FLAG=false
while [ $# -gt 0 ]; do
  case "$1" in
    --skip) SKIP_FROM_FLAG=true; SKIP=true; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) die "unknown option: $1 (see --help)" ;;
    *)
      [ -z "$ENVIRONMENT" ] || die "unexpected argument: $1 (see --help)"
      ENVIRONMENT="$1"; shift ;;
  esac
done
if [ "${SKIP_LOCAL_CHECKS:-0}" = "1" ]; then SKIP=true; fi

# The printed label names the mechanism that was actually used: the explicit
# --skip flag, or the SKIP_LOCAL_CHECKS=1 environment equivalent. Deriving it
# once here (review finding 1) keeps print_skipped_steps/skip_summary honest
# when only the env var is set.
if [ "$SKIP_FROM_FLAG" = true ]; then
  SKIP_LABEL="(--skip)"
  SKIP_SUMMARY_LABEL="(--skip was explicit; a release without it runs every one)"
else
  SKIP_LABEL="(SKIP_LOCAL_CHECKS=1)"
  SKIP_SUMMARY_LABEL="(SKIP_LOCAL_CHECKS=1 was set; a release without it runs every one)"
fi

print_skipped_steps() {
  printf '  SKIPPED %s: pristine clone of %s\n' "$SKIP_LABEL" "$RELEASE_COMMIT"
  printf '  SKIPPED %s: dart pub get --enforce-lockfile\n' "$SKIP_LABEL"
  printf '  SKIPPED %s: dart format --output=none --set-exit-if-changed .\n' "$SKIP_LABEL"
  printf '  SKIPPED %s: dart analyze --fatal-infos\n' "$SKIP_LABEL"
  printf '  SKIPPED %s: dart test (full suite + flake retry)\n' "$SKIP_LABEL"
  printf '  SKIPPED %s: dart compile exe (both binaries) + --version/--help\n' "$SKIP_LABEL"
  printf '  SKIPPED %s: dart pub publish --dry-run\n' "$SKIP_LABEL"
}
skip_summary() {
  printf '\nsummary:\n'
  printf '  SKIPPED CHECKS %s:\n' "$SKIP_SUMMARY_LABEL"
  print_skipped_steps
}

case "$ENVIRONMENT" in
  development | staging | production) ;;
  *) die "usage: scripts/release.sh <development|staging|production>" ;;
esac
[ -n "$PKG" ] && [ -n "$VER" ] || die "cannot read name/version from pubspec.yaml"
case "$(uname -s)" in
  Darwin) PUB_CRED_DIR="$HOME/Library/Application Support/dart" ;;
  *) PUB_CRED_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/dart" ;;
esac

# ---------------------------------------------------------------------------
# Preflight: the release commit must be exactly what the gate tests.
# ---------------------------------------------------------------------------
log "Preflight: $PKG $VER → $ENVIRONMENT"
git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "run this from a git checkout of the package"
REPO_ROOT="$(git rev-parse --show-toplevel)"
cd "$REPO_ROOT"
[ -z "$(git status --porcelain)" ] || die "working tree is dirty; commit or restore before releasing"
RELEASE_COMMIT="$(git rev-parse HEAD)"
printf 'release commit: %s\n' "$RELEASE_COMMIT"

if [ "$ENVIRONMENT" = production ]; then
  git fetch --quiet origin "$DEFAULT_BRANCH"
  git merge-base --is-ancestor "$RELEASE_COMMIT" "origin/$DEFAULT_BRANCH" \
    || die "release commit is not on origin/$DEFAULT_BRANCH; land it through a PR first (the pool owns merges)"
fi

registry_versions() {
  curl -fsS "$REGISTRY/api/packages/$PKG" 2>/dev/null \
    | python3 -c 'import sys, json; print("\n".join(v["version"] for v in json.load(sys.stdin)["versions"]))' \
    || true
}
if registry_versions | grep -qx "$VER"; then
  ALREADY_PUBLISHED=1
  log "$PKG $VER is already listed on $REGISTRY: resuming (tag/release/verify only, pub versions are immutable)"
else
  ALREADY_PUBLISHED=0
fi

git fetch --quiet --tags origin 2>/dev/null || true
TAG_LOCAL=0; git rev-parse --quiet --verify "refs/tags/$TAG" >/dev/null 2>&1 && TAG_LOCAL=1
TAG_REMOTE=0; [ -n "$(git ls-remote --tags origin "refs/tags/$TAG" 2>/dev/null)" ] && TAG_REMOTE=1

# With --skip the release is a fast path: the tag must still be unused.
if [ "$SKIP" = true ] && [ "$ENVIRONMENT" = production ] && { [ "$TAG_LOCAL" = 1 ] || [ "$TAG_REMOTE" = 1 ]; }; then
  die "tag $TAG already exists (local=$TAG_LOCAL remote=$TAG_REMOTE); --skip requires an unused tag"
fi

if [ "$ENVIRONMENT" = production ] && [ "$ALREADY_PUBLISHED" = 0 ]; then
  [ -s "$PUB_CRED_DIR/pub-credentials.json" ] \
    || die "no pub credentials at $PUB_CRED_DIR/pub-credentials.json — request DART_PUB_TOKEN from the pool, or run 'dart pub login' on a workstation and copy the file"
  python3 -m json.tool "$PUB_CRED_DIR/pub-credentials.json" >/dev/null \
    || die "$PUB_CRED_DIR/pub-credentials.json is not valid JSON"
fi

# ---------------------------------------------------------------------------
# Release gate: CI's clean checkout of the exact release commit.
# With --skip / SKIP_LOCAL_CHECKS=1 the gate is skipped — each step is printed
# where it would run — and the production preflight plus the publish/tag/
# push/release/verify steps still run. Without --skip this block is unchanged.
# ---------------------------------------------------------------------------
# NOTES_FILE is declared before the gate so the EXIT trap below can never read
# it unbound on a skip-mode preflight abort (review finding 2).
NOTES_FILE=""
if [ "$SKIP" = true ]; then
  log "Release gate: SKIPPED (--skip / SKIP_LOCAL_CHECKS=1)"
  print_skipped_steps
  milestone gate skipped "--skip; pristine-clone gate not run"
else
  GATE_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/${PKG}-gate.XXXXXX")"
  GATE="$GATE_ROOT/src"
  # Any failing step (explicit die() or a set -e exit) keeps the gate tree.
  GATE_FAILED=0
  trap 'GATE_FAILED=1' ERR
  trap 'if [ "$GATE_FAILED" = 0 ]; then rm -rf "$GATE_ROOT"; else printf "gate tree kept for inspection: %s\n" "$GATE_ROOT" >&2; fi' EXIT

  log "Release gate: pristine clone of $RELEASE_COMMIT"
  git clone --quiet --no-hardlinks "$REPO_ROOT" "$GATE"
  git -C "$GATE" checkout --quiet --detach "$RELEASE_COMMIT"
  [ "$(git -C "$GATE" rev-parse HEAD)" = "$RELEASE_COMMIT" ] || die "gate clone is not at the release commit"
  [ -z "$(git -C "$GATE" status --porcelain)" ] || die "gate clone is not pristine"
  [ ! -e "$GATE/pubspec_overrides.yaml" ] || die "pubspec_overrides.yaml is tracked; CI never sees it"
  cd "$GATE"

  # The steps and their order are .github/workflows/dart.yml's.
  run dart pub get --enforce-lockfile
  run dart format --output=none --set-exit-if-changed .
  run dart analyze --fatal-infos

  log "Running the full test suite (this is the long step)"
  set +e
  dart test --file-reporter "json:$GATE_ROOT/test.json"
  TEST_STATUS=$?
  set -e
  if [ "$TEST_STATUS" -ne 0 ] && [ "$FLAKE_RETRY" = 1 ] && [ -s "$GATE_ROOT/test.json" ]; then
    FAILED_FILES="$(python3 - "$GATE_ROOT/test.json" <<'PY'
import json, sys
suites, tests, failed = {}, {}, set()
with open(sys.argv[1]) as fh:
    for line in fh:
        try:
            event = json.loads(line)
        except ValueError:
            continue
        kind = event.get('type')
        if kind == 'suite':
            suites[event['suite']['id']] = event['suite'].get('path')
        elif kind == 'testStart':
            tests[event['test']['id']] = event['test'].get('suiteID')
        elif kind == 'testDone' and event.get('result') in ('error', 'failure'):
            path = suites.get(tests.get(event['testID']))
            if path:
                failed.add(path)
for path in sorted(failed):
    print(path)
PY
)"
    if [ -n "$FAILED_FILES" ]; then
      log "Test run failed; re-running only the failing files once, in isolation:"
      printf '    %s\n' $FAILED_FILES
      set +e
      # shellcheck disable=SC2086
      dart test $FAILED_FILES
      RETRY_STATUS=$?
      set -e
      if [ "$RETRY_STATUS" -eq 0 ]; then
        printf 'FLAKY: the files above failed in the full run and passed in isolation (host load); release continues.\n'
        TEST_STATUS=0
        GATE_FAILED=0
      fi
    fi
  fi
  [ "$TEST_STATUS" -eq 0 ] || die "the test suite is red on the release commit"

  mkdir -p "$GATE_ROOT/out"
  run dart compile exe -o "$GATE_ROOT/out/mutation_test" bin/mutation_test.dart
  run "$GATE_ROOT/out/mutation_test" --version
  "$GATE_ROOT/out/mutation_test" --help >/dev/null || die "compiled binary does not answer --help"
  # The published zuraffa_mutation_test alias executable must compile and run too.
  run dart compile exe -o "$GATE_ROOT/out/zuraffa_mutation_test" bin/zuraffa_mutation_test.dart
  run "$GATE_ROOT/out/zuraffa_mutation_test" --version
  "$GATE_ROOT/out/zuraffa_mutation_test" --help >/dev/null || die "compiled alias binary does not answer --help"

  log "pub.dev dry run from the pristine tree"
  run dart pub publish --dry-run
  milestone gate done "pristine clone of $RELEASE_COMMIT: pub get --enforce-lockfile, format, analyze, test, compile, publish --dry-run"
fi

# Release-notes scratch: the gate's tree when the gate ran; a temp file when it
# was skipped (no scratch tree exists then — otherwise the release step would
# die on an unbound $GATE_ROOT).
if [ -n "${GATE_ROOT:-}" ]; then
  NOTES_FILE="$GATE_ROOT/notes.md"
else
  NOTES_FILE="$(mktemp "${TMPDIR:-/tmp}/release-notes.XXXXXX")"
  trap 'rm -f "${NOTES_FILE:-}"' EXIT
fi

if [ "$ENVIRONMENT" != production ]; then
  printf '\n%s is a rehearsal for a pub.dev package (pub.dev has no staging tier): nothing was pushed or published.\n' "$ENVIRONMENT"
  milestone publish skipped "rehearsal ($ENVIRONMENT); $PKG $VER is $( [ "$ALREADY_PUBLISHED" = 1 ] && echo listed || echo 'not yet listed' ) on $REGISTRY"
  if [ "$SKIP" = true ]; then skip_summary; fi
  exit 0
fi

# ---------------------------------------------------------------------------
# Production: publish, tag, GitHub release, verify. Each step is idempotent.
# ---------------------------------------------------------------------------
if [ "$ALREADY_PUBLISHED" = 0 ]; then
  log "Publishing $PKG $VER to $REGISTRY"
  run dart pub publish --force
  milestone publish done "$PKG $VER uploaded to $REGISTRY from $RELEASE_COMMIT"
else
  milestone publish skipped "$VER was already listed on $REGISTRY"
fi

cd "$REPO_ROOT"
if [ "$TAG_LOCAL" = 0 ]; then
  run git tag -a "$TAG" -m "$PKG $VER" "$RELEASE_COMMIT"
  milestone tag done "$TAG at $RELEASE_COMMIT"
else
  TAGGED_COMMIT="$(git rev-parse "$TAG^{commit}")"
  [ "$TAGGED_COMMIT" = "$RELEASE_COMMIT" ] \
    || die "$TAG already points at $TAGGED_COMMIT, not the release commit $RELEASE_COMMIT"
  milestone tag done "$TAG already existed at $RELEASE_COMMIT"
fi
if [ "$TAG_REMOTE" = 0 ]; then
  run git push origin "refs/tags/$TAG"
  milestone push-tag done "origin has $TAG"
else
  milestone push-tag done "origin already had $TAG"
fi

REPO_SLUG="$(gh repo view --json nameWithOwner -q .nameWithOwner)"
RELEASE_URL="$(gh release view "$TAG" -R "$REPO_SLUG" --json url -q .url 2>/dev/null || true)"
if [ -z "$RELEASE_URL" ]; then
  awk -v ver="$VER" '/^## /{ if (found) exit; found = ($2 == ver) } found' CHANGELOG.md > "$NOTES_FILE"
  [ -s "$NOTES_FILE" ] || die "CHANGELOG.md has no '## $VER' section to use as release notes"
  RELEASE_URL="$(gh release create "$TAG" -R "$REPO_SLUG" --verify-tag --title "$PKG $VER" --notes-file "$NOTES_FILE")"
  milestone release done "$RELEASE_URL"
else
  milestone release done "$RELEASE_URL (already existed)"
fi

log "Verifying the published artifact (a fresh consumer resolve)"
resolved=0
for _ in 1 2 3 4 5 6 7 8 9; do
  if dart pub cache add "$PKG" --version "$VER"; then resolved=1; break; fi
  sleep 10
done
[ "$resolved" = 1 ] || die "$PKG $VER is not resolvable from $REGISTRY after publishing"
registry_versions | grep -qx "$VER" || die "$REGISTRY does not list $VER"
milestone verify done "dart pub cache add $PKG --version $VER resolved from $REGISTRY; registry lists $VER"
if [ "$SKIP" = true ]; then skip_summary; fi

printf '\nReleased %s %s from %s\n  %s\n' "$PKG" "$VER" "$RELEASE_COMMIT" "$RELEASE_URL"
