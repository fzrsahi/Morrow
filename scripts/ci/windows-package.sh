#!/usr/bin/env bash
# Windows beta package step (#486): one version in, one per-user NSIS
# installer out, with a checksum a tester can verify. The Linux twin is
# linux/ci/package.sh.
#
# Usage:   scripts/ci/windows-package.sh <version>   e.g. 0.1.0-beta.1
# Output:  dist/windows/*.exe, dist/windows/SHA256SUMS.txt,
#          dist/windows/package.log
# Exit:    0 only when the installer and its checksum exist.
#
# This must run on a Windows host (Git Bash on GitHub Actions windows-latest),
# not through cargo-xwin from macOS or Linux: NSIS and the Windows resource
# compiler are Windows tooling. Signing is deferred for beta (#70), so the
# installer is unsigned and SmartScreen will warn.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

OUT="$ROOT/dist/windows"
LOG="$OUT/package.log"
mkdir -p "$OUT"
: >"$LOG"

say() { printf '%s\n' "$*" | tee -a "$LOG"; }
die() { say "windows-package: $*"; exit 1; }

VERSION="${1:-}"
[[ -n "$VERSION" ]] || die "usage: scripts/ci/windows-package.sh <version>"
# Bare semver: the bundle name, the updater feed and the release tag all read
# this one string, so there is only one spelling.
[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
  || die "version must be bare semver (0.1.0-beta.1, not v0.1.0-beta.1): got '$VERSION'"

say "windows-package: $VERSION on $(uname -sm), commit $(git rev-parse --short HEAD 2>/dev/null || echo unknown)"

case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) ;;
  *) die "run on a Windows host in Git Bash; NSIS cannot be bundled from macOS or Linux" ;;
esac

command -v cargo >/dev/null || die "cargo is not on PATH"
command -v bun >/dev/null || die "bun is not on PATH (oven-sh/setup-bun on CI)"
cargo tauri --version >/dev/null 2>&1 \
  || die "tauri-cli is missing (cargo install tauri-cli --version '^2' --locked)"

TARGET="x86_64-pc-windows-msvc"
rustup target list --installed 2>/dev/null | grep -qx "$TARGET" \
  || die "$TARGET is not installed (rustup target add $TARGET)"

# 1. The frontend Tauri embeds. There is no dev server.
say "==> building frontend"
(cd "$ROOT/shared/desktop" && bun install --frozen-lockfile && bun run build) 2>&1 | tee -a "$LOG"

# 2. The bridge, named the way Tauri's externalBin expects it on Windows.
#    hooks.rs looks for morrow-bridge.exe beside the app binary, which is where
#    Tauri puts an external binary.
say "==> building morrow-bridge for $TARGET"
cargo build --release --locked -p morrow-bridge --target "$TARGET" 2>&1 | tee -a "$LOG"
BINARIES="$ROOT/shared/desktop/src-tauri/binaries"
mkdir -p "$BINARIES"
cp "$ROOT/target/$TARGET/release/morrow-bridge.exe" "$BINARIES/morrow-bridge-$TARGET.exe"

# 3. One bundle. --config pins the version and names the sidecar here rather
#    than in tauri.conf.json, matching linux/ci/package.sh.
say "==> bundling nsis"
cargo tauri build --bundles nsis --config \
  "{\"version\":\"$VERSION\",\"bundle\":{\"externalBin\":[\"binaries/morrow-bridge\"]}}" 2>&1 | tee -a "$LOG"

BUNDLE="$ROOT/target/release/bundle/nsis"
INSTALLERS=()
while IFS= read -r artifact; do
  INSTALLERS+=("$artifact")
done < <(find "$BUNDLE" -maxdepth 1 -type f -name '*.exe' 2>/dev/null | sort)
[[ "${#INSTALLERS[@]}" -gt 0 ]] || die "no .exe in $BUNDLE"

for artifact in "${INSTALLERS[@]}"; do
  cp "$artifact" "$OUT/"
done

(
  cd "$OUT"
  sha256sum ./*.exe 2>/dev/null || shasum -a 256 ./*.exe
) >"$OUT/SHA256SUMS.txt"

say "==> SHA256SUMS.txt"
cat "$OUT/SHA256SUMS.txt" | tee -a "$LOG"
say "windows-package: $VERSION packaged — ${#INSTALLERS[@]} installer(s), $(wc -l <"$OUT/SHA256SUMS.txt" | tr -d ' ') checksum(s)"
