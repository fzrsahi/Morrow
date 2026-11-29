---
name: verify-macos-hook-lifecycle
description: Verify the macOS HookServer held permission/question connection and peer-disconnect lifecycle (`HookServer.swift`, `HookSocket.swift`, `AppState.swift`) using the TLA+ model and `/statechart`. Use before or after modifying held hook requests, `sendResponse`, `monitorPeerDisconnect`, `HookConnection`, or `handleHookGone`.
---

# Verify macOS Hook Lifecycle

This skill guards the concurrency protocol between `HookServer` (`@MainActor`), `Task` continuation wakeups, `HookConnection` (`DispatchQueue`), and `AppState` (`handleHookGone`) when a permission or question hook request is held open for a user decision.

## Sync Commit and Coverage Record

- **Last confirmed sync commit**: `9c952d0bd10433cd51e265dad4f53239d3ba56c3`
- **Model files**:
  - `.agents/skills/verify-macos-hook-lifecycle/HookHoldLifecycle.tla`
  - `.agents/skills/verify-macos-hook-lifecycle/HookHoldLifecycle.cfg`
  - `.agents/skills/verify-macos-hook-lifecycle/HookHoldLifecycle.view.mjs`

Covered product files and functions:
- `macos/Sources/Morrow/HookServer.swift`:
  - `HookServer.hold(_:)`
  - `HookServer.monitorPeerDisconnect(connection:)` (specifically `ConnectionContext`, `onClose` check `if !context.responded`, and `closeIfPeerGone()` safety-net task)
  - `HookServer.sendResponse(connection:data:)` (setting `context.responded = true` before `connection.respond(data)`)
- `macos/Sources/Morrow/HookSocket.swift`:
  - `HookConnection.respond(_:)` (`guard !answered, !finishing else { return }`)
  - `HookConnection.closeWhenPeerLeaves()` / `closeIfPeerGone()` / `finishIfPeerGone()` (`POLLHUP | POLLERR` check, ignoring `SHUT_WR` half-close)
  - `HookConnection.peerLeft()` / `finish()` / `closeIfDone()`
- `macos/Sources/Morrow/AppState.swift`:
  - `AppState.handlePermissionRequest(_:continuation:hookConnectionId:)`
  - `AppState.handleQuestion(_:continuation:hookConnectionId:)`
  - `AppState.handleHookGone(connectionId:)`

### Check Whether Your Change Touches Verified Code

Run:
```sh
git diff --name-only 9c952d0bd10433cd51e265dad4f53239d3ba56c3..HEAD -- \
  macos/Sources/Morrow/HookServer.swift \
  macos/Sources/Morrow/HookSocket.swift \
  macos/Sources/Morrow/AppState.swift
```

If any of the covered functions above changed after `9c952d0bd10433cd51e265dad4f53239d3ba56c3`, first confirm whether `HookHoldLifecycle.tla` still matches the Swift steps and update the model if the state transitions intentionally changed.

## Properties Verified (Plain Words)

1. **`ContinuationResumedAtMostOnce`**: A held request's Swift `CheckedContinuation` is resumed at most once; breaking this crashes the app with a double-resume fault.
2. **`AtMostOneAnswerWritten`**: `HookConnection` writes an answer to the Unix domain socket at most once; breaking this corrupts the hook response stream or writes to a closed descriptor.
3. **`NoGhostCardAfterClose`**: Once the socket closes and its `onClose` handler finishes on the main actor, no request for that connection remains stuck in `permissionQueue` or `questionQueue` as a ghost card.
4. **`LivePeerNotDropped`**: A half-closed (`shutdown(SHUT_WR)`) bridge that is still alive waiting for a decision never has its connection closed or card dropped by `HookPeerWatch` or `closeIfPeerGone`.
5. **`NoSpuriousHookGone`**: `handleHookGone` never fires after `sendResponse` has already marked `context.responded = true`.
6. **`NoDeadlock`**: Every execution reaches a clean settled state with no dangling context, queue entry, or pending callback.

## Scope and Assumptions

- Models **one** held request across MainActor (`HookServer` / `AppState`), Swift `Task` continuation hop, `HookConnection` queue, and peer socket.
- Assumes `HookSocketListener` has already finished `readRequest` and delivered `.received(data)` into `hold(_:)`, and models immediate fast-path returns (`shouldSuppressClosedSubagentUI`, `alwaysAllowedTools`, `maxHeldRequests` cap) as outside the held queue.
- Does not verify `HookReadBudget` byte accounting, `RemoteHookSockets` multi-host routing, or `maxHeldRequests` arithmetic across multiple simultaneous held requests.

## How to Run the Check

Use the `/statechart` skill against:
- Spec: `.agents/skills/verify-macos-hook-lifecycle/HookHoldLifecycle.tla`
- Config: `.agents/skills/verify-macos-hook-lifecycle/HookHoldLifecycle.cfg`
- View: `.agents/skills/verify-macos-hook-lifecycle/HookHoldLifecycle.view.mjs`

Pass a temporary output directory outside the repository when invoking `/statechart` so generated Mermaid charts and reports do not dirty the working tree.

## Interpreting Results

- **All rules hold**: `/statechart` draws the 14-state Mermaid diagram of the held request lifecycle.
- **Invariant violation**: `/statechart` prints the shortest counterexample trace in plain words (e.g., `hold request and queue card` -> `user decides on card` -> `bridge process dies` -> ...).
  - **Real bug vs. modeling error**: Open each line in `HookServer.swift`, `HookSocket.swift`, and `AppState.swift` named by the violating actions. Replay the counterexample sequence step-by-step against the Swift code:
    - If the Swift code permits that exact interleaving (for example, `context.responded = true` set after `connection.respond`, or `!context.responded` missing in `onClose`), it is a **real bug** — fix the Swift code (or report the finding with the trace).
    - If a Swift guard or actor isolation prevents a transition that the TLA+ action allowed, it is a **modeling error** — tighten the TLA+ action guard to match the Swift code and document the code reference.

## Updating After Intentional Changes

1. Update the Swift code in `HookServer.swift`, `HookSocket.swift`, or `AppState.swift`.
2. Update `HookHoldLifecycle.tla`, `HookHoldLifecycle.cfg`, and `HookHoldLifecycle.view.mjs` so each indivisible TLA+ action still corresponds 1:1 to an indivisible Swift step.
3. Re-run `/statechart` and confirm all invariants and `NoDeadlock` pass (and test a deliberate temporary break if you added a new invariant).
4. Only after confirming the model matches the new code at HEAD, update the **Last confirmed sync commit** hash in this file.
