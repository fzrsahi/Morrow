#!/usr/bin/env bash
# Standalone helper for issue #474: retire stale doc references under windows/.
#
# Usage:
#   ./scripts/ci/fix-windows-doc-refs.sh [--check | --apply] [--root DIR]
#
#   --check  report stale references, exit 1 if any are found (the default)
#   --apply  rewrite references in place, reporting every file and line changed
#   --root   repo root to inspect (default: the checkout containing this script)
#
# Only regular files under <root>/windows/ are read or written. Symlinks are
# skipped, including windows/ itself. Bash 3.2 compatible, no repo tooling.

set -uo pipefail
export LC_ALL=C

OLD='docs/plan-windows-linux.md'
NEW='docs/build-windows-linux.md'
EXIT_USAGE=2

usage() {
    cat <<'EOF'
Usage: fix-windows-doc-refs.sh [--check | --apply] [--root DIR]

  --check   report stale references under windows/ and exit 1 if any (default)
  --apply   replace them in place and exit 0
  --root    repo root to inspect (default: this script's checkout)
  -h, --help  show this help

Scope is limited to regular files under <root>/windows/; symlinks are skipped.
EOF
}

die() {
    printf 'fix-windows-doc-refs: %s\n' "$*" >&2
    exit "$EXIT_USAGE"
}

MODE=""
MODE_SET=0
ROOT_ARG=""
while [ "$#" -gt 0 ]; do
    case "$1" in
        --check)
            [ "$MODE_SET" -eq 0 ] || die '--check and --apply are mutually exclusive'
            MODE=check
            MODE_SET=1
            ;;
        --apply)
            [ "$MODE_SET" -eq 0 ] || die '--check and --apply are mutually exclusive'
            MODE=apply
            MODE_SET=1
            ;;
        --root)
            [ "$#" -ge 2 ] || die '--root requires a directory'
            ROOT_ARG="$2"
            shift
            ;;
        --root=*)
            ROOT_ARG="${1#--root=}"
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            die "unknown option: $1 (try --help)"
            ;;
    esac
    shift
done
[ -n "$MODE" ] || MODE=check

if [ -z "$ROOT_ARG" ]; then
    ROOT_ARG="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" || die 'cannot resolve repo root'
fi
case "$ROOT_ARG" in
    /*) ROOT_CANDIDATE="$ROOT_ARG" ;;
    *)  ROOT_CANDIDATE="$PWD/$ROOT_ARG" ;;
esac
[ -d "$ROOT_CANDIDATE" ] || die "not a directory: $ROOT_ARG"
ROOT_ABS="$(cd "$ROOT_CANDIDATE" && pwd -P)" || die "cannot enter $ROOT_ARG"
WINDOWS="$ROOT_ABS/windows"
[ -d "$WINDOWS" ] || die "no windows/ directory under $ROOT_ABS"
[ ! -L "$WINDOWS" ] || die 'windows/ is a symlink; refusing to follow it'

LABEL=STALE
[ "$MODE" = apply ] && LABEL=CHANGED

FILE_COUNT=0
LINE_COUNT=0
REF_COUNT=0
TEMP_PATH=""

cleanup() {
    if [ -n "$TEMP_PATH" ] && [ -e "$TEMP_PATH" ]; then
        rm -f "$TEMP_PATH"
    fi
}
trap cleanup EXIT

assert_windows_path() {
    case "$1" in
        "$WINDOWS"/*) return 0 ;;
        *) die "refusing to write outside windows/: $1" ;;
    esac
}

# Replace every literal occurrence of OLD in $1. Sets NEW_LINE and MATCH_COUNT.
replace_all() {
    local rest="$1" out="" piece count=0
    while :; do
        case "$rest" in
            *"$OLD"*)
                piece="${rest%%"$OLD"*}"
                out="$out$piece$NEW"
                rest="${rest#*"$OLD"}"
                count=$((count + 1))
                ;;
            *)
                NEW_LINE="$out$rest"
                MATCH_COUNT="$count"
                return 0
                ;;
        esac
    done
}

# $1 line, $2 path, $3 relative path, $4 line number, $5 temp file (empty in
# check mode), $6 line ending (newline or empty for a final partial line).
handle_line() {
    local text="$1" path="$2" rel="$3" number="$4" tmp="$5" eol="$6"
    case "$text" in
        *"$OLD"*) ;;
        *)
            if [ -n "$tmp" ]; then
                printf '%s%s' "$text" "$eol" >>"$tmp" || die "cannot write $tmp"
            fi
            return 0
            ;;
    esac
    replace_all "$text"
    printf '%s %s:%d: %d occurrence(s): %s -> %s\n' \
        "$LABEL" "$rel" "$number" "$MATCH_COUNT" "$OLD" "$NEW"
    LINE_COUNT=$((LINE_COUNT + 1))
    REF_COUNT=$((REF_COUNT + MATCH_COUNT))
    if [ -n "$tmp" ]; then
        printf '%s%s' "$NEW_LINE" "$eol" >>"$tmp" || die "cannot write $tmp"
    fi
}

scan_file() {
    local path="$1" rel tmp="" before line number=0
    rel="windows/${path#"$WINDOWS"/}"
    before="$REF_COUNT"
    if [ "$MODE" = apply ]; then
        assert_windows_path "$path"
        tmp="$(mktemp "${path}.morrow-doc-refs.XXXXXX")" || die "cannot create temp file for $path"
        TEMP_PATH="$tmp"
    fi
    while IFS= read -r line; do
        number=$((number + 1))
        handle_line "$line" "$path" "$rel" "$number" "$tmp" $'\n'
    done <"$path"
    if [ -n "$line" ]; then
        number=$((number + 1))
        handle_line "$line" "$path" "$rel" "$number" "$tmp" ""
    fi
    if [ "$REF_COUNT" -gt "$before" ]; then
        FILE_COUNT=$((FILE_COUNT + 1))
    fi
    if [ -n "$tmp" ]; then
        if [ "$REF_COUNT" -gt "$before" ]; then
            assert_windows_path "$path"
            cat "$tmp" >"$path" || die "cannot rewrite $path"
        fi
        rm -f "$tmp" || die "cannot remove $tmp"
        TEMP_PATH=""
    fi
}

scan_dir() {
    local dir="$1" entry
    for entry in "$dir"/* "$dir"/.[!.]* "$dir"/..?*; do
        [ -e "$entry" ] || continue
        [ -L "$entry" ] && continue
        if [ -d "$entry" ]; then
            scan_dir "$entry"
        elif [ -f "$entry" ]; then
            scan_file "$entry"
        fi
    done
}

scan_dir "$WINDOWS"

if [ "$REF_COUNT" -eq 0 ]; then
    printf 'OK: no %s references under windows/ in %s\n' "$OLD" "$ROOT_ABS"
    exit 0
fi

printf 'Found %d reference(s) on %d line(s) in %d file(s).\n' \
    "$REF_COUNT" "$LINE_COUNT" "$FILE_COUNT"
if [ "$MODE" = check ]; then
    printf 'ERROR: stale references remain; run %s --apply (as a maintainer).\n' "$0" >&2
    exit 1
fi
printf 'Applied: %s -> %s in %d file(s).\n' "$OLD" "$NEW" "$FILE_COUNT"
