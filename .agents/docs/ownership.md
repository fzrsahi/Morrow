# Ownership and restricted zones (normative)

## Restricted zones

The following are managed by the repository owner (`@fzrsahi`, the owner of record in
`.github/CODEOWNERS`) and change only with their explicit approval:

- `.woodpecker/` and `.woodpecker.yaml`
- `.github/workflows/*`
- `scripts/setup-macos-runner.sh` and runner or VM infrastructure scripts
- `scripts/ci/verify-local.sh` and the CI guard scripts around it
- Release credentials, secrets, EC2 deployment manifests, and auto-update appcast feeds

`scripts/ci/verify-local.sh` enforces this with a maintainer allowlist: a change to a
restricted path is blocked unless the acting git identity is on that allowlist. Other
maintainers review and approve those changes but do not author them unattended.
Contributors outside the allowlist coordinate through an issue or provide a standalone
test script under `scripts/ci/` instead of editing the restricted path.

## RACI

| Component / path | Primary owner | Authority |
|---|---|---|
| Pipeline and runners (`.woodpecker.yaml`, KVM/Docker runners, EC2) | `@fzrsahi` | CI/CD, runner orchestration, and the host RAM budget. |
| macOS application (`macos/Sources/`, `macos/Tests/`) | `@fzrsahi`, `@amaldevice`, `@agungdunggio` | Feature development, UI bugfixes, Swift refactoring. |
| Linux/Windows application (`shared/crates/`, `shared/desktop/`) | `@amaldevice`, `@agungdunggio` | Rust workspace, IPC, OS adapters, Svelte UI. |
| Local build scripts (`scripts/ci/<platform>-*.sh`) | Developers | Standalone scripts callable without CI dependencies. |
