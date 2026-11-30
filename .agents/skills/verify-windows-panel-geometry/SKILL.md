---
name: verify-windows-panel-geometry
description: Verify the Windows panel hit-test geometry (`shared/crates/morrow-platform/src/panel.rs`) with Kani (`cargo kani`). Use before or after modifying `contains_shape`, `contains_rounded`, `Rect`, `Radii`, `Panel::is_island`, or `shared/desktop/src-tauri/src/windows_panel.rs`.
---

# Verify Windows Panel Geometry

This skill verifies the rounded-corner and Variant-C shoulder hit-test geometry in `morrow_platform::panel`, which `windows_panel.rs` calls on every `WM_NCHITTEST` message to return `HTTRANSPARENT` for clicks outside the visible island so clicks reach the application behind it.

## Sync Commit and Coverage Record

- **Last confirmed sync commit**: `9c952d0bd10433cd51e265dad4f53239d3ba56c3`
- **Proof module**: `#[cfg(kani)] mod kani_proofs` in `shared/crates/morrow-platform/src/panel.rs`
- **Tool version**: `kani-verifier 0.68.0` (`CBMC 6.11.0`)

Covered product files and functions:
- `shared/crates/morrow-platform/src/panel.rs`:
  - `Rect::right`, `Rect::bottom`, `Rect::contains`
  - `contains_shape(rect: Rect, radii: Radii, shoulders: i32, x: i32, y: i32)`
  - `contains_rounded`
  - `Panel::is_island`
- Caller guarded by this geometry (not compiled on macOS):
  - `shared/desktop/src-tauri/src/windows_panel.rs`: `panel_proc` (`WM_NCHITTEST`)

### Check Whether Your Change Touches Verified Code

```sh
git diff --name-only 9c952d0bd10433cd51e265dad4f53239d3ba56c3..HEAD -- \
  shared/crates/morrow-platform/src/panel.rs \
  shared/desktop/src-tauri/src/windows_panel.rs
```

## Properties Verified and Current Findings

1. **`panel_box_containment_and_center`** (**PASSES** for `x, y in -1024..=1024`, `width, height in 1..=1024`, `radii, shoulders in 0..=512`):
   Every point accepted by `contains_shape` lies inside `rect.contains(x, y)`, and the center pixel `(rect.x + width/2, rect.y + height/2)` of any `>= 2x2` island remains clickable whenever `shoulders < width / 2`.
2. **`panel_shoulder_cutouts_exclude_clicks`** (**PASSES** for `x, y in -1024..=1024`, `width, height in 1..=1024`, `shoulders in 1..=512`):
   Any click inside the top-left or top-right Variant-C shoulder cut-out band returns `false` (`HTTRANSPARENT`).
3. **`panel_rounded_corners_let_clicks_through`** (**FINDING — FAILS on `bottom_right` for radii `2..=3`** in `x, y in -64..=64`, `width, height in 4..=64`, `radii in 0..=32`):
   - `top_left`, `top_right`, and `bottom_left` outer corner pixels return `false` whenever their radius is `>= 2` (and `true` when `0`, preserving #182 square top corners).
   - **Existing defect**: On `bottom_right`, `contains_shape` uses center `(rect.right() - r, rect.bottom() - r)` while the outer pixel is `(rect.right() - 1, rect.bottom() - 1)`, so `dx = r - 1, dy = r - 1` gives `2 * (r - 1)^2 <= r^2` for `r = 2` (`2 <= 4`) and `r = 3` (`8 <= 9`). Thus for `radii.bottom_right` in `{2, 3}` (for example `Rect::new(0, 0, 4, 4)` with `bottom_right = 2`), the bottom-right corner pixel stays clickable instead of passing through.
4. **`panel_unbounded_i32_no_overflow`** (**FINDING — FAILS on unconstrained `i32`**):
   - **Existing defect**: `Rect::right()` and `Rect::bottom()` use `saturating_add`, whereas `contains_shape` lines 88, 89, 96, 97, 104, and 110 use unchecked `i32` addition (`rect.y + shoulders`, `rect.x + shoulders`, `rect.x + r`, `rect.y + r`). Unvalidated large `shoulders` or `radii` from Tauri IPC (`set_island_size`) trigger `attempt to add with overflow`.

## Scope and Assumptions

- Verified on Rust code directly (`contains_shape` in `panel.rs`), excluding `windows_panel.rs` Win32 `HWND` / `ScreenToClient` / `GetCursorPos` FFI calls.
- Bounded harnesses cover `width, height` up to `1024` (or `64` for `panel_rounded_corners_let_clicks_through`) and `radii, shoulders` up to `512` (or `32`), enclosing Morrow's real island sizes (`240x34`, `680x400`, radii `<= 24`, shoulders `<= 14`).

## How to Run the Check

Run all four harnesses (~32s total):

```sh
cargo kani -p morrow-platform \
  --harness panel_box_containment_and_center \
  --harness panel_shoulder_cutouts_exclude_clicks \
  --harness panel_rounded_corners_let_clicks_through \
  --harness panel_unbounded_i32_no_overflow \
  --output-format terse
```

Or run only the two passing geometric invariants (~20s):

```sh
cargo kani -p morrow-platform \
  --harness panel_box_containment_and_center \
  --harness panel_shoulder_cutouts_exclude_clicks \
  --output-format terse
```

## Interpreting Results

- **New failure in `panel_box_containment_and_center` or `panel_shoulder_cutouts_exclude_clicks`**:
  Real regression in `contains_shape` or `Rect::contains` — Kani prints the file and line of the failed assertion (or arithmetic overflow). Do not widen assumptions to hide it; fix `contains_shape`.
- **Expected failures**:
  Until `panel.rs` fixes `i32` unchecked additions and the `bottom_right` small-radius (`2..=3`) pixel boundary, `panel_unbounded_i32_no_overflow` and `panel_rounded_corners_let_clicks_through` report those two documented findings. If those are fixed in product code, all four harnesses must report `VERIFICATION:- SUCCESSFUL`.
- **Modeling/harness error vs. real bug**:
  Only edit `kani_proofs` if an assumption disagrees with `island.rs` / `windows_panel.rs` documented preconditions (e.g., if `shoulders` is clamped in `set_island_size`).

## Updating After Intentional Changes

1. Update `shared/crates/morrow-platform/src/panel.rs`.
2. Update `kani_proofs` in `panel.rs` if the geometric contract (e.g., shoulder or corner-radius semantics) intentionally changed.
3. Re-run `cargo kani -p morrow-platform` on all four harnesses above.
4. Update the **Last confirmed sync commit** hash in this file only after confirming the properties match the new code.
