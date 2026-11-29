#!/usr/bin/env bash
# The dated .agents/memory/YYYY-MM-DD.md files are the source of truth.
# memory.md is generated from them, so PRs never conflict by appending a row.
#
#   ./scripts/ci/memory-index.sh           regenerate the index section
#   ./scripts/ci/memory-index.sh --check    fail if the checked-in index drifted
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
exec python3 "$root/scripts/ci/memory_index.py" "$@"
