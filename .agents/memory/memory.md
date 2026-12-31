# Memory index

This folder replaces the old implementation plans and progress boards. Those documents described work already in code. A dated record of what and why is enough.

<!-- BEGIN GENERATED INDEX: run ./scripts/ci/memory-index.sh; do not hand-edit -->

| File | Contents |
|---|---|
| [2026-11-16.md](2026-11-16.md) | Fork and rebrand (#47): CodeIsland became Morrow. Repo URLs, Homebrew cask, DMG and app names moved to `morrow`. |
| [2026-11-21.md](2026-11-21.md) | Rust workspace and Tauri shell (#87 to #90, stack merged as `90cdbbf`): `morrow-protocol`, `morrow-ipc` with Unix domain sockets, `morrow-bridge` for Claude Code, and the Tauri X11 panel with … |
| [2026-11-23.md](2026-11-23.md) | Discovery stack (#232, #244 to #248, #259 to #261, #266, #267, PRs #254 to #287): eleven store and process readers grew to thirteen configured readers. Backfill on attach, config root ladders, path … |
| [2026-11-24.md](2026-11-24.md) | Swift power-banner parity (#399): `PowerBannerResolver` in `SystemMonitorManager.swift` holds the threshold chain and adapter-name rules as pure values; `morrow_core::power_banner` mirrors them with … |
| [2026-11-25.md](2026-11-25.md) | Dead pointer_position references (#399): removed the last references to the `pointer_position` command that #374 had already deleted: the `a_definition_is_not_a_caller` guard test in `commands.rs` … |
| [2026-11-26.md](2026-11-26.md) | Windows status duplicate and stale gate docs (#473): Removed the second Windows `claude:` print, its orphaned `let _ = site;` and the stale comment in `cli.rs`; corrected two stale claims in … |
| [2026-11-27.md](2026-11-27.md) | Bridge binary symlink resolution during install (#479): `ConfigInstaller.installBridgeBinary` now prefers `Helpers/morrow-bridge` (and `execDir/morrow-bridge`), resolves symlinks via … |
| [2026-11-29.md](2026-11-29.md) | SessionDiscoveryCoordinator watcher teardown and box lifetime (#496): Issue #496 removed `self` capture and `DispatchQueue.main.sync` from `SessionDiscoveryCoordinator.deinit` via a `nonisolated … |
| [2026-11-30.md](2026-11-30.md) | Menu bar Appearance tile icon redesign (#501): Issue #501 replaced the generic `square.grid.3x3.fill` and `sparkles` SF Symbols on the Appearance quick-control tile in `StatusMenuPopoverView` with … |
| [2026-12-01.md](2026-12-01.md) | Merged batch: install docs, Windows diagnostics, agent layout, website iteration two: Replaced the legacy yellow-eyes navbar icon, favicon, and `web/public/assets/logo.svg` with Morrow's dual-mode … |
| [2026-12-03.md](2026-12-03.md) | DMG installer redesign and Modern Tomo icons (#557): Issue #557 added build-time DMG background and Modern Tomo volume/app icon generation (`generate-dmg-assets.swift`), wired … |
| [2026-12-05.md](2026-12-05.md) | Prayer entry banner arrived-prayer resolution and arc apex clipping (#559): Issue #559 stored the arrived `PrayerType` on `PrayerTimeManager.miniPeekBannerPrayer` (and `pendingBanner`) so … |
| [2026-12-14.md](2026-12-14.md) | Question card Pixel Retro theme and website screenshot (#561): Issue #561 added 16-bit Pixel Retro styling to `QuestionBar`, `OptionRow`, `MultiSelectRow`, and `NotchCardTag` using … |
| [2026-12-15.md](2026-12-15.md) | Redesign website download hub and publish macOS DMG release (#562): Built universal `Morrow.dmg` (`1.0.40`, `23,408,584` bytes, `22.3 MB`) from `main` (`7af8fc68`) and published GitHub Release … |
| [2026-12-22.md](2026-12-22.md) | Redesign website feature layout as a scroll-driven tour (#565): Replaced the `#compare` split slider, the `#surfaces` mosaic and the `#features` alternating chapters with one `#features` section: a … |
| [2026-12-28.md](2026-12-28.md) | Reset release version to v1.0.0 (#571): Reset the macOS app version from `1.0.40` to `1.0.0` in `macos/Info.plist`, the top `CHANGELOG.md` entry, and the website download metadata, rebuilt the … |
| [2026-12-30.md](2026-12-30.md) | Fix duplicate v1.0.0 CHANGELOG heading in #572: Renamed the legacy 2026-04-06 `## [v1.0.0]` heading in `CHANGELOG.md` to `## [v1.0.0-initial] - 2026-04-06` so the v1.0.0 reset entry at the top is the … |
| [2026-12-31.md](2026-12-31.md) | Build universal DMG in release pipeline (#571): Set `BUILD_ARCH: universal` on the `build-release-dmg` step in `.woodpecker/03-release.yaml`, so tag pipelines no longer fall back to … |

<!-- END GENERATED INDEX -->

> Format: one row per dated file, generated from that file's first `## ` heading and its `- Landed:` line. Add a dated entry file, do not hand-edit the table, and run `./scripts/ci/memory-index.sh` before committing. `verify-local.sh` runs `--check` on every commit. If a merge conflicts in the table, resolve it by rerunning the script instead of choosing sides: the output is deterministic. Older entries keep their original text; if a decision changed, append `Superseded on YYYY-MM-DD` to that entry instead of rewriting it.

## Entry format

```markdown
## <short topic> (#<issue or PR>)

- Landed: <what changed, one sentence>
- Where: <paths or modules>
- Verified: <tests, CI, host gate, or "not yet">
- Left open: <follow-up issue or gate>
- Why: <the constraint or failure mode that drove the change>
```

Write entries in English. Name the actor: "PR #123 added" or "we rejected", not "it was added". Avoid em dashes and marketing language.

## When to write an entry

Write one whenever you implement code, not only when a PR merges. Read this index before starting work that touches an area listed here. Historical decisions that still bind the project belong in `docs/adr/`. Current build commands and limits belong in `docs/build-windows-linux.md`. This folder records what happened and why.
