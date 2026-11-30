---
name: verify-linux-system-stats
description: Verify the Linux procfs CPU jiffy-delta and memory accounting math (`shared/crates/morrow-platform/src/system_stats.rs`) with Kani (`cargo kani`). Use before or after modifying `cpu_usage`, `CpuTicks`, `Memory`, or `parse_cpu_stat` / `parse_meminfo`.
---

# Verify Linux System Stats Math

This skill verifies the arithmetic safety and bounds of Linux system telemetry (`CpuTicks`, `cpu_usage`, and `Memory::used_kb`) in `morrow_platform::system_stats`, ensuring `/proc/stat` counter resets, reboots, zero deltas, and 64-bit overflows never panic or fabricate an out-of-range CPU/memory reading.

## Sync Commit and Coverage Record

- **Last confirmed sync commit**: `9c952d0bd10433cd51e265dad4f53239d3ba56c3`
- **Proof module**: `#[cfg(kani)] mod kani_proofs` in `shared/crates/morrow-platform/src/system_stats.rs`
- **Tool version**: `kani-verifier 0.68.0` (`CBMC 6.11.0`)

Covered product files and functions:
- `shared/crates/morrow-platform/src/system_stats.rs`:
  - `CpuTicks`
  - `cpu_usage(previous: &CpuTicks, current: &CpuTicks) -> Option<f64>`
  - `Memory::used_kb(&self) -> u64`

### Check Whether Your Change Touches Verified Code

```sh
git diff --name-only 9c952d0bd10433cd51e265dad4f53239d3ba56c3..HEAD -- \
  shared/crates/morrow-platform/src/system_stats.rs
```

## Properties Verified (Plain Words)

1. **`linux_memory_used_never_exceeds_total`**: For every possible `u64` pair `(total_kb, available_kb)`, `Memory::used_kb()` never panics, never exceeds `total_kb`, equals `total_kb - available_kb` when `available_kb <= total_kb`, and returns `0` otherwise.
2. **`linux_cpu_usage_overflow_delta_returns_none`**: For every possible 64-bit `(previous, current)` `CpuTicks` sample, if either counter moved backwards (e.g., reboot or wrapped counter), if `busy_delta + idle_delta` overflows `u64`, or if total delta is `0`, `cpu_usage` returns `None` rather than panicking or wrapping; and when `busy_delta == 0` with `idle_delta > 0`, it returns `Some(0.0)`.
3. **`linux_cpu_usage_total_and_bounded`**: For every possible 64-bit `(previous, current)` `CpuTicks` sample, `cpu_usage` never panics, returns `None` if counters decreased, and every `Some(pct)` result is finite (`!NaN`, `!Inf`) and lies within `0.0..=100.0`.

## Scope and Assumptions

- Verified **unbounded** across the entire 64-bit integer domain (`0..=u64::MAX`) for all `CpuTicks` and `Memory` fields.
- Does not symbolically verify text parsing (`parse_cpu_stat`, `parse_meminfo`, `parse_battery`) or Linux `/proc` / `/sys` filesystem reads in `SystemReader::read_for(Os::Linux)`.

## How to Run the Check

Run all three Linux telemetry harnesses (~3s total):

```sh
cargo kani -p morrow-platform \
  --harness linux_memory_used_never_exceeds_total \
  --harness linux_cpu_usage_overflow_delta_returns_none \
  --harness linux_cpu_usage_total_and_bounded \
  --output-format terse
```

## Interpreting Results

- **Expected result**: All 3 harnesses report `VERIFICATION:- SUCCESSFUL`.
- **Real bug vs. modeling error**: These harnesses run directly against `cpu_usage` and `Memory::used_kb` with zero assumptions (`kani::assume` is not used). Any failure is a real arithmetic bug (overflow, NaN/Inf, out-of-range percentage, or missing backwards-counter guard) at the file and line reported by Kani.

## Updating After Intentional Changes

1. Update `shared/crates/morrow-platform/src/system_stats.rs`.
2. Re-run the `cargo kani` command above. If you intentionally change the contract (for example, changing `cpu_usage` return type or clamping), update `kani_proofs` in `system_stats.rs` to match.
3. Update the **Last confirmed sync commit** hash in this file only after confirming all three harnesses pass on the new code.
