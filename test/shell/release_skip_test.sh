#!/usr/bin/env bash
# Tests for scripts/release.sh --skip / SKIP_LOCAL_CHECKS (issue #86).
#
# Hermetic: the real scripts/release.sh runs against a throwaway git repo whose
# origin is a local bare remote, with dart/gh/curl stubbed on PATH. The stubs
# log every invocation, so the assertions are about the step sequence the script
# chooses — which steps run, which print SKIPPED, and which preflight aborts.
# No network, no pub.dev, no full Dart suite: the gate steps are stubbed, the
# script under test is the real one.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$HERE/../.." && pwd)"          # the zuraffa_mutation_test checkout
REAL_RELEASE="$REPO_ROOT/scripts/release.sh"
VERSION="3.3.3"

PASS=0; FAIL=0
ok() { PASS=$((PASS + 1)); printf 'ok   %s\n' "$1"; }
ng() { FAIL=$((FAIL + 1)); printf 'FAIL %s\n' "$1"; shift; printf '     %s\n' "$@"; }
has() { # logfile pattern label
  if grep -qF -- "$2" "$1"; then ok "$3"; else ng "$3" "log lacks: $2"; fi
}
lacks() { # logfile pattern label
  if grep -qF -- "$2" "$1"; then ng "$3" "log unexpectedly has: $2"; else ok "$3"; fi
}
out_has() { # pattern label
  if grep -qF -- "$1" "$WORK/out.log"; then ok "$2"; else ng "$2" "stdout/stderr lacks: $1"; fi
}
out_lacks() { # pattern label
  if grep -qF -- "$1" "$WORK/out.log"; then ng "$2" "stdout/stderr unexpectedly has: $1"; else ok "$2"; fi
}

WORK="$(mktemp -d "${TMPDIR:-/tmp}/release-skip-test.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

build="$WORK/build"; wt="$WORK/wt"; origin="$WORK/origin.git"
stub="$WORK/stub"; CALLS="$WORK/calls.log"

setup_fixture() {
  rm -rf "$build" "$wt" "$origin" "$CALLS" "$CALLS.curln" "$WORK/out.log"
  mkdir -p "$build/scripts" "$build/bin"
  cat > "$build/pubspec.yaml" <<YAML
name: zuraffa_mutation_test
version: $VERSION
YAML
  cat > "$build/CHANGELOG.md" <<MD
# Changelog

## $VERSION

- test fixture
MD
  cp "$REAL_RELEASE" "$build/scripts/release.sh"
  : > "$build/bin/mutation_test.dart"
  : > "$build/bin/zuraffa_mutation_test.dart"

  git init --bare -q "$origin"
  git init -q "$build"
  cd "$build"
  git config user.email test@example.com
  git config user.name test
  git add -A
  git commit -qm "fixture"
  git branch -M master
  git remote add origin "$origin"
  git push -q -u origin master
  git clone -q "$origin" "$wt"
  git -C "$wt" config user.email test@example.com
  git -C "$wt" config user.name test

  mkdir -p "$stub"
  cat > "$stub/dart" <<'EOS'
#!/usr/bin/env bash
printf 'dart %s\n' "$*" >> "$CALLS"
# `dart compile exe -o <path> …`: create an executable stub binary so the
# script's post-compile executions (--version/--help) succeed.
if [ "${1:-}" = "compile" ] && [ "${2:-}" = "exe" ]; then
  prev=""
  for a in "$@"; do
    if [ "$prev" = "-o" ]; then
      printf '#!/usr/bin/env bash\necho stub-binary\n' > "$a"
      chmod +x "$a"
    fi
    prev="$a"
  done
fi
exit 0
EOS
  cat > "$stub/gh" <<'EOS'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "$CALLS"
case "$1" in
  repo) echo "arrrrny/zuraffa_mutation_test" ;;
  release)
    if [ "${2:-}" = "view" ]; then exit 0; fi   # no existing release -> create path
    if [ "${2:-}" = "create" ]; then echo "https://example.test/release"; fi
    ;;
esac
exit 0
EOS
  # curl: call 1 = preflight (version NOT listed -> publish path); call 2+ =
  # post-publish verify (version listed). Placeholder substituted below.
  cat > "$stub/curl" <<'EOS'
#!/usr/bin/env bash
printf 'curl %s\n' "$*" >> "$CALLS"
n=$(cat "$CALLS.curln" 2>/dev/null || echo 0); n=$((n+1)); echo "$n" > "$CALLS.curln"
if [ "$n" -ge 2 ]; then printf '{"versions":[{"version":"@VERSION@"}]}\n'; else printf '{"versions":[]}\n'; fi
exit 0
EOS
  sed -i "s/@VERSION@/$VERSION/" "$stub/curl"
  chmod +x "$stub/dart" "$stub/gh" "$stub/curl"

  # valid pub credentials at \$XDG_CONFIG_HOME/dart (the production preflight)
  mkdir -p "$WORK/config/dart"
  printf '{"refreshToken":"test"}\n' > "$WORK/config/dart/pub-credentials.json"
  : > "$CALLS"
}

# run_prod [env assignments...] -- <script args...>
run_prod() {
  local envs=() args=() sep=0 a
  for a in "$@"; do
    if [ "$a" = "--" ]; then sep=1; continue; fi
    if [ "$sep" = 0 ]; then envs+=("$a"); else args+=("$a"); fi
  done
  ( cd "$wt" && env PATH="$stub:$PATH" CALLS="$CALLS" XDG_CONFIG_HOME="$WORK/config" \
      "${envs[@]}" bash "$REAL_RELEASE" "${args[@]}" ) >"$WORK/out.log" 2>&1
}

SKIP_GATE_DARTS=("dart pub get --enforce-lockfile" "dart format --output=none"
  "dart analyze --fatal-infos" "dart test" "dart compile exe" "dart pub publish --dry-run")
PROD_STEPS=("dart pub publish --force" "gh release create" "dart pub cache add zuraffa_mutation_test --version $VERSION")

tag_on_remote() { git --git-dir="$origin" rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; }
check_prod_steps() {
  for pat in "${PROD_STEPS[@]}"; do has "$CALLS" "$pat" "publish step ran: $pat"; done
  if tag_on_remote; then ok "tag pushed to origin"; else ng "tag pushed to origin" "origin lacks v$VERSION"; fi
}

echo "== 1. production --skip publishes/tags/pushes/releases/verifies, skipping the gate =="
setup_fixture
rc=0
run_prod -- production --skip || rc=$?
if [ "$rc" -eq 0 ]; then ok "exit 0"; else ng "exit 0" "exit $rc"; cat "$WORK/out.log"; fi
for pat in "${SKIP_GATE_DARTS[@]}"; do lacks "$CALLS" "$pat" "gate step skipped: $pat"; done
check_prod_steps
out_has "SKIPPED" "prints SKIPPED where steps would run"
out_has "SKIPPED CHECKS" "summary repeats the skipped checks"
out_has "SKIPPED (--skip): pristine clone of" "flag run labels the skip mechanism (--skip)"

echo "== 2. without --skip the full gate runs exactly as today =="
setup_fixture
rc=0
run_prod -- production || rc=$?
if [ "$rc" -eq 0 ]; then ok "exit 0"; else ng "exit 0" "exit $rc"; cat "$WORK/out.log"; fi
for pat in "${SKIP_GATE_DARTS[@]}"; do has "$CALLS" "$pat" "gate step ran: $pat"; done
check_prod_steps
out_lacks "SKIPPED CHECKS" "no skip summary without --skip"

echo "== 3. SKIP_LOCAL_CHECKS=1 behaves like --skip =="
setup_fixture
rc=0
run_prod SKIP_LOCAL_CHECKS=1 -- production || rc=$?
if [ "$rc" -eq 0 ]; then ok "exit 0"; else ng "exit 0" "exit $rc"; cat "$WORK/out.log"; fi
for pat in "${SKIP_GATE_DARTS[@]}"; do lacks "$CALLS" "$pat" "gate step skipped: $pat"; done
check_prod_steps
out_has "SKIPPED (SKIP_LOCAL_CHECKS=1): pristine clone of" "env-only run labels the skip mechanism (SKIP_LOCAL_CHECKS=1)"
out_has "SKIPPED CHECKS (SKIP_LOCAL_CHECKS=1 was set" "env-only summary labels the mechanism"

echo "== 4. preflight: dirty tree still aborts under --skip =="
setup_fixture
( cd "$wt" && echo dirty > dirty.txt )
rc=0
run_prod -- production --skip || rc=$?
if [ "$rc" -ne 0 ]; then ok "aborts on dirty tree"; else ng "aborts on dirty tree" "exit 0"; fi
out_has "working tree is dirty" "dirty-tree message"
lacks "$CALLS" "dart pub publish --force" "no publish after dirty-tree abort"
out_lacks "unbound variable" "no unbound-variable noise on the skip-mode preflight abort"

echo "== 5. preflight: existing tag still aborts under --skip (unused tag enforced) =="
setup_fixture
( cd "$wt" && git tag -a "v$VERSION" -m pre && git push -q origin "refs/tags/v$VERSION" )
rc=0
run_prod -- production --skip || rc=$?
if [ "$rc" -ne 0 ]; then ok "aborts on existing tag"; else ng "aborts on existing tag" "exit 0"; fi
out_has "already exists" "unused-tag message"
lacks "$CALLS" "dart pub publish --force" "no publish after tag abort"

echo "== 6. development --skip: gate skipped, nothing shipped =="
setup_fixture
rc=0
run_prod -- development --skip || rc=$?
if [ "$rc" -eq 0 ]; then ok "exit 0"; else ng "exit 0" "exit $rc"; cat "$WORK/out.log"; fi
for pat in "${SKIP_GATE_DARTS[@]}"; do lacks "$CALLS" "$pat" "gate step skipped: $pat"; done
lacks "$CALLS" "dart pub publish --force" "nothing shipped in rehearsal"
out_has "SKIPPED CHECKS" "summary printed"

echo "== 7. development without --skip: gate runs, nothing shipped =="
setup_fixture
rc=0
run_prod -- development || rc=$?
if [ "$rc" -eq 0 ]; then ok "exit 0"; else ng "exit 0" "exit $rc"; cat "$WORK/out.log"; fi
for pat in "${SKIP_GATE_DARTS[@]}"; do has "$CALLS" "$pat" "gate step ran: $pat"; done
lacks "$CALLS" "dart pub publish --force" "nothing shipped in rehearsal"

echo "== 8. --help documents the flag =="
rc=0
bash "$REAL_RELEASE" --help >"$WORK/help.log" 2>&1 || rc=$?
if [ "$rc" -eq 0 ]; then ok "--help exits 0"; else ng "--help exits 0" "exit $rc"; fi
if grep -qF -- "--skip" "$WORK/help.log"; then ok "--help mentions --skip"; else ng "--help mentions --skip" "help output lacks: --skip"; fi

echo
printf '%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ]
