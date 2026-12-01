#!/usr/bin/env bash
# Fixture tests for scripts/ci/fix-windows-doc-refs.sh.
# Bash 3.2 compatible; builds a temp tree and never touches real runner files.

set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FIXER="$SCRIPT_DIR/fix-windows-doc-refs.sh"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

if [ ! -f "$FIXER" ]; then
    printf 'FAIL: missing %s\n' "$FIXER" >&2
    exit 1
fi

TMP="$(mktemp -d "${TMPDIR:-/tmp}/morrow-doc-refs.XXXXXX")" || exit 1
trap 'rm -rf "$TMP"' EXIT

PASS=0
FAIL=0
pass() { printf 'PASS  %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf 'FAIL  %s\n' "$1" >&2; FAIL=$((FAIL + 1)); }

expect_status() {
    if [ "$2" -eq "$1" ]; then
        pass "$3 (exit $2)"
    else
        fail "$3: expected exit $1, got $2"
    fi
}

contains() {
    case "$1" in
        *"$2"*) pass "$3" ;;
        *) fail "$3 (missing: $2)" ;;
    esac
}

expect_file() {
    if printf '%s' "$2" | cmp -s - "$1"; then
        pass "$3"
    else
        fail "$3: unexpected content in $1"
    fi
}

snapshot_fixture() {
    cksum "$1/windows/ci/e2e2.ps1" "$1/windows/ci/check.sh" \
        "$1/windows/ci/sub/nested.txt" "$1/windows/ci/clean.txt" \
        "$1/windows/ci/no-trailing.txt" "$1/docs/plan-windows-linux.md" \
        "$1/outside.txt"
}

real_before="$(cksum "$REPO_ROOT/windows/ci/e2e2.ps1" "$REPO_ROOT/windows/ci/check.sh")"

make_fixture() {
    mkdir -p "$1/windows/ci/sub" "$1/docs"
    printf '# Gate (docs/plan-windows-linux.md section 7)\n' >"$1/windows/ci/e2e2.ps1"
    printf '# Windows compile lane\n# step docs/plan-windows-linux.md section 8.1\n' \
        >"$1/windows/ci/check.sh"
    printf 'two docs/plan-windows-linux.md refs and docs/plan-windows-linux.md again\n' \
        >"$1/windows/ci/sub/nested.txt"
    printf '# clean\n' >"$1/windows/ci/clean.txt"
    printf 'last docs/plan-windows-linux.md' >"$1/windows/ci/no-trailing.txt"
    printf '# outside docs/plan-windows-linux.md\n' >"$1/docs/plan-windows-linux.md"
    printf '# link docs/plan-windows-linux.md\n' >"$1/outside.txt"
    ln -s "$1/outside.txt" "$1/windows/ci/link-outside.sh"
}

run_fixer() {
    local root="$1"
    shift
    "$FIXER" --root "$root" "$@"
}

echo '==> Building fixture trees under '"$TMP"
A="$TMP/a"
B="$TMP/b"
C="$TMP/c"
D="$TMP/d"
make_fixture "$A"
make_fixture "$B"
mkdir -p "$C/docs"
printf '# outside docs/plan-windows-linux.md\n' >"$C/docs/plan-windows-linux.md"
mkdir -p "$D/windows" "$D/docs"
printf '# outside docs/plan-windows-linux.md\n' >"$D/docs/plan-windows-linux.md"

A_BEFORE="$(snapshot_fixture "$A")"

echo '==> --check reports exact file and line locations, edits nothing'
out="$(run_fixer "$A" --check 2>&1)"
status=$?
expect_status 1 "$status" 'check exits 1 on stale refs'
contains "$out" 'STALE windows/ci/e2e2.ps1:1: 1 occurrence(s): docs/plan-windows-linux.md -> docs/build-windows-linux.md' 'check reports e2e2.ps1:1'
contains "$out" 'STALE windows/ci/check.sh:2: 1 occurrence(s): docs/plan-windows-linux.md -> docs/build-windows-linux.md' 'check reports check.sh:2'
contains "$out" 'STALE windows/ci/sub/nested.txt:1: 2 occurrence(s): docs/plan-windows-linux.md -> docs/build-windows-linux.md' 'check reports nested.txt:1 with two occurrences'
contains "$out" 'STALE windows/ci/no-trailing.txt:1: 1 occurrence(s): docs/plan-windows-linux.md -> docs/build-windows-linux.md' 'check reports final line without newline'
contains "$out" 'Found 5 reference(s) on 4 line(s) in 4 file(s).' 'check summary counts refs, lines and files'
if [ "$(snapshot_fixture "$A")" = "$A_BEFORE" ]; then
    pass 'check left every fixture file byte-identical'
else
    fail 'check modified a fixture file'
fi

echo '==> default mode is check'
out="$(run_fixer "$B" 2>&1)"
status=$?
expect_status 1 "$status" 'no mode flag behaves as check'
contains "$out" 'STALE windows/ci/check.sh:2:' 'default check still reports lines'

echo '==> --apply rewrites only the references under windows/'
out="$(run_fixer "$A" --apply 2>&1)"
status=$?
expect_status 0 "$status" 'apply exits 0'
contains "$out" 'CHANGED windows/ci/e2e2.ps1:1:' 'apply reports e2e2.ps1:1'
contains "$out" 'Applied: docs/plan-windows-linux.md -> docs/build-windows-linux.md in 4 file(s).' 'apply summary'
expect_file "$A/windows/ci/e2e2.ps1" $'# Gate (docs/build-windows-linux.md section 7)\n' 'e2e2.ps1 rewritten'
expect_file "$A/windows/ci/check.sh" $'# Windows compile lane\n# step docs/build-windows-linux.md section 8.1\n' 'check.sh rewritten'
expect_file "$A/windows/ci/sub/nested.txt" $'two docs/build-windows-linux.md refs and docs/build-windows-linux.md again\n' 'both occurrences on nested.txt:1 rewritten'
expect_file "$A/windows/ci/no-trailing.txt" 'last docs/build-windows-linux.md' 'no-trailing file kept without newline'
expect_file "$A/windows/ci/clean.txt" $'# clean\n' 'clean file untouched'
expect_file "$A/docs/plan-windows-linux.md" $'# outside docs/plan-windows-linux.md\n' 'docs/ outside windows/ untouched'
expect_file "$A/outside.txt" $'# link docs/plan-windows-linux.md\n' 'symlink target outside windows/ untouched'
if [ -L "$A/windows/ci/link-outside.sh" ]; then
    pass 'symlink under windows/ was not followed or replaced'
else
    fail 'symlink under windows/ was replaced'
fi
leftover=0
for temp in "$A"/windows/ci/*.morrow-doc-refs.*; do
    [ -e "$temp" ] && leftover=1
done
if [ "$leftover" -eq 0 ]; then
    pass 'no temporary files left behind'
else
    fail 'temporary file left behind'
fi

echo '==> apply is idempotent and check goes green'
out="$(run_fixer "$A" --apply 2>&1)"
status=$?
expect_status 0 "$status" 'second apply exits 0'
contains "$out" 'OK: no docs/plan-windows-linux.md references under windows/' 'second apply is a no-op'
out="$(run_fixer "$A" --check 2>&1)"
status=$?
expect_status 0 "$status" 'check exits 0 after apply'
expect_file "$A/windows/ci/sub/nested.txt" $'two docs/build-windows-linux.md refs and docs/build-windows-linux.md again\n' 'no duplicate replacement on second apply'

echo '==> argument and scope guards'
out="$(run_fixer "$B" --check --apply 2>&1)"
status=$?
expect_status 2 "$status" 'mutually exclusive modes rejected'
contains "$out" 'mutually exclusive' 'conflicting modes explained'
out="$(run_fixer "$C" --check 2>&1)"
status=$?
expect_status 2 "$status" 'missing windows/ directory rejected'
contains "$out" 'no windows/ directory' 'missing directory explained'
out="$(run_fixer "$D" --apply 2>&1)"
status=$?
expect_status 0 "$status" 'apply with no stale refs under windows/ exits 0'
contains "$out" 'OK: no docs/plan-windows-linux.md references under windows/' 'outside-only refs are out of scope'
expect_file "$D/docs/plan-windows-linux.md" $'# outside docs/plan-windows-linux.md\n' 'ref outside windows/ not rewritten'

real_after="$(cksum "$REPO_ROOT/windows/ci/e2e2.ps1" "$REPO_ROOT/windows/ci/check.sh")"
if [ "$real_before" = "$real_after" ]; then
    pass 'real windows/ci runner files never modified'
else
    fail 'real windows/ci runner files were modified'
fi

printf '\n%d passed, %d failed\n' "$PASS" "$FAIL"
[ "$FAIL" -eq 0 ] || exit 1
exit 0
