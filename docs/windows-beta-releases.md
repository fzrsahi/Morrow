# Windows beta downloads

Morrow's Windows port is experimental. Beta builds are **unsigned NSIS installers** for Windows 10/11 x64. There is no Rust toolchain, Bun or tauri-cli on the tester's machine: the download is one `.exe`.

## Get a build

1. Open <https://github.com/fzrsahi/Morrow/releases> and pick the newest **pre-release** whose tag ends in `-beta.N`. Stable releases are macOS-only today.
2. Download the `.exe` and `SHA256SUMS.txt` from that pre-release.
3. Optional checksum check in PowerShell, from the download folder:

   ```powershell
   Get-FileHash .\Morrow_0.1.0-beta.1_x64-setup.exe -Algorithm SHA256
   ```

   Compare the hash with the line for that file in `SHA256SUMS.txt`. The exact file name comes from the version in the tag.

## Install

- Double-click the `.exe`. The install is **per user**, so no administrator rights are needed.
- Windows needs the **WebView2 Runtime**. Windows 11 ships it; on Windows 10 install the Microsoft Edge WebView2 Evergreen Runtime first.
- The beta is unsigned. SmartScreen will say *"Windows protected your PC"*. Choose **More info -> Run anyway**. Signing is deferred until a stable Windows release (#70).
- On first launch Morrow installs its Claude Code hooks. Codex users should run `/hooks` and trust the Morrow entries, or Codex silently ignores them.

## Known limits

- None of the Windows desktop gates W-001 through W-009 has run on a real Windows host. Beta testers are the first real users.
- The installer hooks Claude Code only. The other integrations have no Windows config paths yet.
- Report problems with the beta tag, Windows build and reproduction steps at <https://github.com/fzrsahi/Morrow/issues>.

## Produce a beta build

On a Windows host (Git Bash), from the repository root:

```sh
bash scripts/ci/windows-package.sh 0.1.0-beta.1
```

The installer and `SHA256SUMS.txt` land in `dist/windows/`. The script builds the Svelte frontend, the Windows `morrow-bridge` sidecar and the NSIS bundle, then writes the checksum. It refuses to run from macOS or Linux because NSIS needs Windows tooling.

## Portable build from macOS or Linux (no installer)

When no Windows host is available, `cargo-xwin` can cross-compile a portable pair of executables. This is **not** an NSIS installer and has not been run on a real Windows host, so prefer the CI job below when it exists.

Prerequisites: `rustup target add x86_64-pc-windows-msvc`, `cargo install cargo-xwin --locked`, `llvm-rc` on PATH (`brew install llvm` on macOS) and `bun`.

```sh
(cd shared/desktop && bun install --frozen-lockfile && bun run build)
cargo xwin build -p morrow-app -p morrow-bridge \
  --target x86_64-pc-windows-msvc --release --locked
```

Zip `target/x86_64-pc-windows-msvc/release/morrow-app.exe` and `morrow-bridge.exe` together with a short README. The two files must stay side by side: the app installs hooks with the bridge beside it. The SmartScreen and WebView2 notes above still apply.

## Capturing logs from a beta

The shell has no unified log, so beta builds also write their startup lines to `%LOCALAPPDATA%\Morrow\morrow.log` (paste that path into Explorer to open it). The same lines go to the console. For more detail:

```powershell
$env:MORROW_SMOKE = "1"
cmd /c "morrow-app.exe >> morrow.log 2>&1"
```

Attach `morrow.log` to the report. Its stages, in order, are `starting`, `WebView2 runtime: …`, `endpoint bound`, `starting tauri runtime`, `building panel window`, `panel window built`, `showing panel`, and `panel show ok|failed`. The last line reached says where a hang begins.
On Windows, if `frontend reported island size` has not appeared 15 seconds after `panel show ok`, the log adds `startup state: no 'frontend reported island size' …` and a likely-cause line. That means the page never mounted (WebView2 missing or failed to load), not that the panel froze; the `WebView2 runtime` line above the stages says whether a runtime is installed.

## CI workflow (for the CI maintainer)

`.github/workflows/*` is a restricted zone owned by `@fzrsahi` per `.agents/docs/ownership.md`. The job below is a proposal, not a committed workflow. It runs the script above and attaches its output to a pre-release.

```yaml
name: Windows beta .exe

on:
  workflow_dispatch:
    inputs:
      version:
        description: 'Bare semver, e.g. 0.1.0-beta.1'
        required: true
  push:
    tags:
      - 'v*-beta.*'

permissions:
  contents: write

jobs:
  package:
    runs-on: windows-latest
    steps:
      - uses: actions/checkout@v4
      - uses: dtolnay/rust-toolchain@master
        with:
          toolchain: '1.98.0'
          targets: x86_64-pc-windows-msvc
      - uses: oven-sh/setup-bun@v2
      - name: Install tauri-cli
        run: cargo install tauri-cli --version '^2' --locked
      - name: Package NSIS
        shell: bash
        run: |
          VERSION="${{ inputs.version || github.ref_name }}"
          bash scripts/ci/windows-package.sh "${VERSION#v}"
      - name: Publish pre-release
        uses: softprops/action-gh-release@v2
        with:
          tag_name: ${{ inputs.version || github.ref_name }}
          prerelease: true
          body: |
            Unsigned Windows beta. See docs/windows-beta-releases.md for
            SmartScreen steps, WebView2 and known limits.
          files: |
            dist/windows/*.exe
            dist/windows/SHA256SUMS.txt
```

A manual dispatch with `version: 0.1.0-beta.1` also needs a matching tag if the release action is to attach the artifacts to it; the simplest path is to push `v0.1.0-beta.1`, which triggers both the tag run and the upload.
