---
name: verify-desktop-island-lifecycle
description: Verify the Windows and Linux Notch / Dynamic Island startup, sizing, visibility, and focus lifecycle (`main.rs`, `island.rs`, `windows_panel.rs`, `App.svelte`, `panel.ts`, `behavior.ts`) using the TLA+ model and `/statechart`. Use before or after modifying island creation, `set_island_size`, `fit`, `island_visible`, `island_question_focus`, `IslandFit`, or `windows_panel`.
---

# Verify Windows and Linux Island Lifecycle

This skill guards the cross-layer startup, hit-test setup, sizing, visibility, and keyboard-focus state machine that makes the Notch (`C`) or Dynamic Island (`B`) appear and remain usable on Windows and Linux without hanging or stealing focus.

## Sync Commit and Coverage Record

- **Last confirmed sync commit**: `9c952d0bd10433cd51e265dad4f53239d3ba56c3`
- **Model files**:
  - `.agents/skills/verify-desktop-island-lifecycle/IslandWindowLifecycle.tla`
  - `.agents/skills/verify-desktop-island-lifecycle/IslandWindowLifecycle.cfg`
  - `.agents/skills/verify-desktop-island-lifecycle/IslandWindowLifecycle.view.mjs`

Covered product files and functions:
- `shared/desktop/src-tauri/src/main.rs`: `setup` (`island::create`, `peek_window::maybe_show`)
- `shared/desktop/src-tauri/src/island.rs`: `create`, `set_island_size`, `fit`, `place`, `island_visible`, `island_question_focus`
- `shared/desktop/src-tauri/src/windows_panel.rs`: `install`, `set_panel`, `set_question_focus`
- `shared/desktop/src/App.svelte`: `onMount` (`reportFit`), `$effect` (`islandHidden` -> `island_visible`), `openPanel`, `settleOpen`, `closePanel`, `focusQuestionField`, `releaseQuestionFocus`
- `shared/desktop/src/lib/panel.ts`: `IslandFit`
- `shared/desktop/src/lib/behavior.ts`: `islandHidden`

### Check Whether Your Change Touches Verified Code

```sh
git diff --name-only 9c952d0bd10433cd51e265dad4f53239d3ba56c3..HEAD -- \
  shared/desktop/src-tauri/src/main.rs \
  shared/desktop/src-tauri/src/island.rs \
  shared/desktop/src-tauri/src/windows_panel.rs \
  shared/desktop/src/App.svelte \
  shared/desktop/src/lib/panel.ts \
  shared/desktop/src/lib/behavior.ts
```

## Properties Verified and Current Findings

1. **`ExpandedMatchesFitPhase`** (**HOLDS**): `expanded` in `App.svelte` is true if and only if `IslandFit.phase` is `"opening"` or `"open"`.
2. **`NoDeadlock`** (**HOLDS**): Every execution stays live or enters a modeled stalled-WebView state (`Stalled`).
3. **`ShownPanelHasHitTestShape`** (**FINDING — FAILS in 1 step**):
   - *Counterexample*: `Before launch (no monitor)` -> `island::create shows window`.
   - *In code*: `island::fit` (`island.rs`) returns early on `let Some((geometry, _)) = current(window)? else { return window.set_size(...); }` without calling `place()`, so `windows_panel::set_panel` is never called (`PANEL` stays `None`), yet `island::create` still runs `window.show()`.
4. **`NoWebviewStallAfterShow`** (**FINDING — FAILS in 2 steps; Issue #489 boundary**):
   - *Counterexample*: `Before launch` -> `island::create shows window` (`panel show ok`) -> `WebView fails to mount (#489)` (`FRONTEND_REPORTED` stays `FALSE`).
   - *In code*: `island::create` shows the window before `App.svelte`'s `onMount` calls `set_island_size`. If WebView2 or WebKitGTK fails or stalls loading `index.html`, the app remains stuck showing an uninitialized `240x34` window with no frontend size report or readiness fallback.
5. **`HiddenPanelNeverKeepsFocus`** (**FINDING — FAILS in 5 steps**):
   - *Counterexample*: `island::create shows window` -> `App.svelte mounts and calls set_island_size` -> `openPanel expands window` -> `question field grabs focus` (`focusable = TRUE`) -> `island_visible hides window` (`Hidden: opening, Focusable`).
   - *In code*: `App.svelte`'s `$effect` calls `island_visible(false)` when fullscreen/idle rules hide the window, and `island_visible` (`island.rs`) calls `window.hide()` without restoring `WS_EX_NOACTIVATE` (Windows) or `set_focusable(false)` (Linux GTK).

## Scope and Assumptions

- Models the single `island` window lifecycle between the Tauri shell (`island.rs`, `windows_panel.rs`) and `App.svelte`.
- Does **not** prove whether the host OS runtime (`WebView2` on Windows, `WebKitGTK` / `X11` / `Wayland` compositors on Linux) renders pixels or pumps Win32/GTK messages without crashing or hanging; live display behavior still requires `linux/ci/smoke-x11.sh` on Linux X11 and the Windows gates (`W-001`..`W-009`) on a real Windows host.
- Does not model `display_island_enabled(false)` or `tray::toggle_island` out-of-band visibility toggles.

## How to Run the Check

Use the `/statechart` skill against:
- Spec: `.agents/skills/verify-desktop-island-lifecycle/IslandWindowLifecycle.tla`
- Config: `.agents/skills/verify-desktop-island-lifecycle/IslandWindowLifecycle.cfg`
- View: `.agents/skills/verify-desktop-island-lifecycle/IslandWindowLifecycle.view.mjs`

Pass a temporary output directory outside the repository so generated Mermaid charts and reports stay out of git.

## Interpreting Results

- **New failure in `ExpandedMatchesFitPhase` or `NoDeadlock`**:
  Real state-machine regression between `App.svelte` and `IslandFit` (or an unmodeled terminal state). Replay the shortest path from `/statechart` against `App.svelte` and `island.rs`.
- **Existing findings (`ShownPanelHasHitTestShape`, `NoWebviewStallAfterShow`, `HiddenPanelNeverKeepsFocus`)**:
  These reflect real gaps in the current code at `9c952d0bd10433cd51e265dad4f53239d3ba56c3`. Once a fix lands in `island.rs` / `App.svelte` (for example, initializing `PANEL` even without a monitor, resetting `focusable` in `island_visible(false)`, or deferring `window.show()` / adding a readiness timeout), update the corresponding TLA+ action and confirm that invariant flips to holding.

## Updating After Intentional Changes

1. Update the Rust/Svelte code in `island.rs`, `windows_panel.rs`, `App.svelte`, `panel.ts`, or `behavior.ts`.
2. Update `IslandWindowLifecycle.tla`, `.cfg`, and `.view.mjs` to match the updated transitions 1:1.
3. Re-run `/statechart` and confirm only intended behaviors changed.
4. Update the **Last confirmed sync commit** hash in this file only after confirming the model describes the new code.
