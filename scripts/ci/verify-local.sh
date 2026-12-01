#!/usr/bin/env bash
# ==============================================================================
# Morrow Local Pre-Push & Pre-Commit Verification Guard
# Fast (< 5s), zero-dependency sanity check for staged & modified files.
# ==============================================================================

set -eo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

echo "==> Running Morrow local verification guard..."

# Determine files to inspect: staged files if any, otherwise modified tracked files
TARGET_FILES=$(git diff --cached --name-only --diff-filter=ACM)
if [ -z "$TARGET_FILES" ]; then
    TARGET_FILES=$(git diff --name-only --diff-filter=ACM)
fi

if [ -z "$TARGET_FILES" ]; then
    echo "Notice: No staged or modified files detected. Working tree clean."
    exit 0
fi

# 1. Check for unresolved merge conflict markers
CONFLICT_FILES=$(echo "$TARGET_FILES" | while read -r f; do
    if [ -f "$f" ] && grep -En "^(<<<<<<<|=======|>>>>>>>)" "$f" >/dev/null 2>&1; then
        echo "$f"
    fi
done)
if [ -n "$CONFLICT_FILES" ]; then
    echo "ERROR: Unresolved merge conflict markers found in:"
    echo "$CONFLICT_FILES"
    echo "Resolve all conflict markers before proceeding."
    exit 1
fi

# 2. Check for oversized assets (> 5MB)
MAX_BYTES=5242880
OVERSIZED=$(echo "$TARGET_FILES" | while read -r f; do
    if [ -f "$f" ]; then
        size=$(stat -f%z "$f" 2>/dev/null || stat -c%s "$f" 2>/dev/null || echo 0)
        if [ "$size" -gt "$MAX_BYTES" ]; then echo "$f ($((size/1024/1024))MB)"; fi
    fi
done)
if [ -n "$OVERSIZED" ]; then
    echo "ERROR: The following files exceed 5MB limit:"
    echo "$OVERSIZED"
    echo "Avoid committing large binary assets into git history."
    exit 1
fi

# 3. Guardrail: Protect CI/CD configurations from unauthorized modification
RESTRICTED_FILES=$(echo "$TARGET_FILES" | grep -E "^(\.woodpecker|\.github/workflows/)" || true)
if [ -n "$RESTRICTED_FILES" ]; then
    # If a merge is in progress, ignore restricted files whose staged content matches MERGE_HEAD
    # (i.e. brought in cleanly from the merged branch such as origin/main without local alteration)
    if git rev-parse -q --verify MERGE_HEAD >/dev/null 2>&1; then
        FILTERED_RESTRICTED=""
        while IFS= read -r f; do
            [ -n "$f" ] || continue
            if ! git diff --quiet --cached MERGE_HEAD -- "$f"; then
                FILTERED_RESTRICTED="${FILTERED_RESTRICTED}${f}"$'\n'
            fi
        done <<< "$RESTRICTED_FILES"
        RESTRICTED_FILES=$(printf "%s" "$FILTERED_RESTRICTED" | sed '/^$/d')
    fi
fi

if [ -n "$RESTRICTED_FILES" ]; then
    CURRENT_USER=$(git config user.name 2>/dev/null || echo "")
    CURRENT_EMAIL=$(git config user.email 2>/dev/null || echo "")
    CURRENT_ACTOR="${GITHUB_ACTOR:-$CURRENT_USER}"

    # Maintainer allowlist for the restricted zones (see .agents/docs/ownership.md).
    MAINTAINERS="fzrsahi"
    AUTHORIZED=0
    for maintainer in $MAINTAINERS; do
        case "$CURRENT_ACTOR" in *"$maintainer"*) AUTHORIZED=1 ;; esac
        case "$CURRENT_EMAIL" in *"$maintainer"*) AUTHORIZED=1 ;; esac
    done

    if [ "$AUTHORIZED" -ne 1 ]; then
        echo "======================================================================"
        echo "BLOCKED: Restricted file modification detected!"
        echo "Files:"
        echo "$RESTRICTED_FILES"
        echo ""
        echo "Policy: CI/CD pipelines (.woodpecker.yaml, .github/workflows/) and the"
        echo "other restricted zones are maintained by the repository owner"
        echo "(@fzrsahi). Refer to AGENTS.md Hard rules."
        echo ""
        echo "To add or modify test steps, provide an independent test script in"
        echo "'scripts/ci/' or coordinate via a GitHub RFC issue."
        echo "======================================================================"
        exit 1
    fi
fi

# 4. Fast Swift syntax verification (if Swift files changed and swiftc available)
SWIFT_FILES=$(echo "$TARGET_FILES" | grep -E '\.swift$' || true)
if [ -n "$SWIFT_FILES" ] && command -v swiftc >/dev/null 2>&1; then
    for sf in $SWIFT_FILES; do
        if [ -f "$sf" ]; then
            swiftc -parse "$sf" 2>/dev/null || {
                echo "ERROR: Swift syntax error in $sf"
                exit 1
            }
        fi
    done
fi

# 5. Fast Rust workspace check (if Rust files changed and cargo available)
RUST_FILES=$(echo "$TARGET_FILES" | grep -E '(\.rs$|Cargo\.(toml|lock))' || true)
if [ -n "$RUST_FILES" ] && [ -f "Cargo.toml" ] && command -v cargo >/dev/null 2>&1; then
    cargo check --quiet --workspace --exclude morrow-app 2>/dev/null || {
        echo "ERROR: 'cargo check' failed on local workspace."
        exit 1
    }
fi

# 6. Frontend gate (Svelte 5 + TypeScript): the same four steps CI will run
# (oxlint, svelte-check, bun test, vite build), via the standalone script in
# shared/ci/. Only pays that cost when a desktop source file changed. A checkout
# without bun or installed deps skips with a notice, like the Swift gate above.
FRONTEND_FILES=$(echo "$TARGET_FILES" | grep -E '^shared/desktop/(src/|package\.json$|bun\.lock$|tsconfig\.json$|vite\.config\.js$|scripts/)' || true)
if [ -n "$FRONTEND_FILES" ]; then
    if command -v bun >/dev/null 2>&1 && [ -d "shared/desktop/node_modules" ]; then
        echo "==> Verifying desktop shell (lint, types, tests, build)..."
        ./shared/ci/desktop-check.sh || {
            echo "ERROR: desktop shell check failed — run ./shared/ci/desktop-check.sh for the full log."
            exit 1
        }
    else
        echo "Notice: 'bun' or shared/desktop/node_modules missing. Skipping desktop shell check."
    fi
fi

# 7. String resource drift (#239 AC 4): the JSON is the source of truth, and both
# readers are generated from it. Editing one side only fails here, before the push
# turns into a review comment.
if echo "$TARGET_FILES" | grep -qE '(^|/)L10n(\+Strings)?\.swift$|strings\.generated\.ts$|contract/strings/'; then
    if [ -x "scripts/ci/strings-codegen.sh" ] && command -v python3 >/dev/null 2>&1; then
        ./scripts/ci/strings-codegen.sh --check >/dev/null 2>&1 || {
            echo "ERROR: string tables are out of date — run ./scripts/ci/strings-codegen.sh"
            exit 1
        }
    fi
fi

# 8. Memory index drift: dated .agents/memory/*.md files are the source of
# truth; memory.md is generated. Two PRs that each append a row are the conflict
# this check prevents. Run it unconditionally: adding a dated file is enough to
# make the checked-in index stale.
if [ -x "scripts/ci/memory-index.sh" ] && command -v python3 >/dev/null 2>&1; then
    echo "==> Checking generated memory index..."
    ./scripts/ci/memory-index.sh --check || {
        echo "ERROR: memory index is out of date — run ./scripts/ci/memory-index.sh"
        exit 1
    }
fi

# 9. Crate dependency boundaries (.agents/docs/ownership.md and rust-purity.sh)
if [ -x "shared/ci/check-crate-boundaries.sh" ]; then
    ./shared/ci/check-crate-boundaries.sh >/dev/null || {
        echo "ERROR: crate dependency boundaries violated. Run ./shared/ci/check-crate-boundaries.sh"
        exit 1
    }
fi

echo "✅ Local verification passed. Clean to commit & push."
exit 0
