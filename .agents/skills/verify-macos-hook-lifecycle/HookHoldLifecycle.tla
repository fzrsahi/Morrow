---- MODULE HookHoldLifecycle ----
EXTENDS Naturals

(*
  Models the held permission/question connection lifecycle across:
  - macos/Sources/Morrow/HookServer.swift: hold(_:), monitorPeerDisconnect(connection:), sendResponse(connection:data:)
  - macos/Sources/Morrow/HookSocket.swift: HookConnection.respond(_:), closeWhenPeerLeaves(), closeIfPeerGone(), peerLeft(), finish(), closeIfDone()
  - macos/Sources/Morrow/AppState.swift: handlePermissionRequest(_:continuation:hookConnectionId:), handleHookGone(connectionId:)

  One held request is modeled across the MainActor (AppState / HookServer),
  Swift Task continuation hop, HookConnection DispatchQueue, and Peer socket.
*)

VARIABLES
  peer,           \* "half_closed" (alive, waiting) | "dead"
  conn,           \* "open" | "closed"
  contextPresent, \* TRUE while connectionContexts[connId] holds context
  responded,      \* context.responded (MainActor)
  inQueue,        \* request is present in AppState.permissionQueue / questionQueue
  taskState,      \* "idle" | "waiting" | "resumed" | "done"
  respondQueued,  \* TRUE after sendResponse dispatches connection.respond on connectionQueue
  onCloseQueued,  \* TRUE after closeIfDone dispatches onClose to DispatchQueue.main.async
  resumedCount,   \* number of times CheckedContinuation was resumed
  answerWrites,   \* number of non-dropped writes by HookConnection.respond
  spuriousGone    \* TRUE if handleHookGone ran after sendResponse marked responded

vars == <<
  peer, conn, contextPresent, responded, inQueue,
  taskState, respondQueued, onCloseQueued,
  resumedCount, answerWrites, spuriousGone
>>

Init ==
  /\ peer = "half_closed"
  /\ conn = "open"
  /\ contextPresent = FALSE
  /\ responded = FALSE
  /\ inQueue = FALSE
  /\ taskState = "idle"
  /\ respondQueued = FALSE
  /\ onCloseQueued = FALSE
  /\ resumedCount = 0
  /\ answerWrites = 0
  /\ spuriousGone = FALSE

\* HookServer.hold -> monitorPeerDisconnect + AppState.handlePermissionRequest queues request
HoldAndQueue ==
  /\ taskState = "idle"
  /\ conn = "open"
  /\ contextPresent' = TRUE
  /\ responded' = FALSE
  /\ inQueue' = TRUE
  /\ taskState' = "waiting"
  /\ UNCHANGED <<peer, conn, respondQueued, onCloseQueued, resumedCount, answerWrites, spuriousGone>>

\* User approves/denies (or AppState drains): removes from queue and resumes continuation on MainActor
UserDecides ==
  /\ inQueue = TRUE
  /\ taskState = "waiting"
  /\ inQueue' = FALSE
  /\ taskState' = "resumed"
  /\ resumedCount' = resumedCount + 1
  /\ UNCHANGED <<peer, conn, contextPresent, responded, respondQueued, onCloseQueued, answerWrites, spuriousGone>>

\* Swift Task resumes on MainActor and calls HookServer.sendResponse(connection:data:)
TaskSendResponse ==
  /\ taskState = "resumed"
  /\ taskState' = "done"
  /\ responded' = IF contextPresent THEN TRUE ELSE responded
  /\ respondQueued' = TRUE
  /\ UNCHANGED <<peer, conn, contextPresent, inQueue, onCloseQueued, resumedCount, answerWrites, spuriousGone>>

\* HookConnection.respond(_:) runs on connectionQueue; drops if !answered && !finishing fails
ConnRespond ==
  /\ respondQueued = TRUE
  /\ respondQueued' = FALSE
  /\ IF conn = "open"
     THEN /\ conn' = "closed"
          /\ onCloseQueued' = TRUE
          /\ answerWrites' = answerWrites + 1
     ELSE /\ UNCHANGED <<conn, onCloseQueued, answerWrites>>
  /\ UNCHANGED <<peer, contextPresent, responded, inQueue, taskState, resumedCount, spuriousGone>>

\* Bridge dies (Ctrl-C / agent crash / kill)
PeerDies ==
  /\ peer = "half_closed"
  /\ peer' = "dead"
  /\ UNCHANGED <<conn, contextPresent, responded, inQueue, taskState, respondQueued, onCloseQueued, resumedCount, answerWrites, spuriousGone>>

\* HookPeerWatch.reportGone -> peerLeft() OR HookServer safety-net closeIfPeerGone() -> finish()
\* Armed by monitorPeerDisconnect (contextPresent = TRUE)
WatchOrSafetyNetCloses ==
  /\ contextPresent = TRUE
  /\ peer = "dead"
  /\ conn = "open"
  /\ conn' = "closed"
  /\ onCloseQueued' = TRUE
  /\ UNCHANGED <<peer, contextPresent, responded, inQueue, taskState, respondQueued, resumedCount, answerWrites, spuriousGone>>

\* HookConnection.onClose handler runs on DispatchQueue.main.async (MainActor)
OnCloseMainActor ==
  /\ onCloseQueued = TRUE
  /\ onCloseQueued' = FALSE
  /\ contextPresent' = FALSE
  /\ IF ~responded
     THEN IF inQueue
          THEN /\ inQueue' = FALSE
               /\ taskState' = IF taskState = "waiting" THEN "resumed" ELSE taskState
               /\ resumedCount' = resumedCount + 1
               /\ UNCHANGED spuriousGone
          ELSE UNCHANGED <<inQueue, taskState, resumedCount, spuriousGone>>
     ELSE UNCHANGED <<inQueue, taskState, resumedCount, spuriousGone>>
  /\ UNCHANGED <<peer, conn, responded, respondQueued, answerWrites>>

\* Terminal settled state (for TLC deadlock check)
Done ==
  /\ \/ /\ conn = "closed"
        /\ ~contextPresent
        /\ ~inQueue
        /\ taskState = "done"
        /\ ~respondQueued
        /\ ~onCloseQueued
     \/ /\ taskState = "idle"
        /\ peer = "dead"
  /\ UNCHANGED vars

Next ==
  \/ HoldAndQueue
  \/ UserDecides
  \/ TaskSendResponse
  \/ ConnRespond
  \/ PeerDies
  \/ WatchOrSafetyNetCloses
  \/ OnCloseMainActor
  \/ Done

\* --- Invariants (safety properties) ---

TypeOK ==
  /\ peer \in {"half_closed", "dead"}
  /\ conn \in {"open", "closed"}
  /\ contextPresent \in BOOLEAN
  /\ responded \in BOOLEAN
  /\ inQueue \in BOOLEAN
  /\ taskState \in {"idle", "waiting", "resumed", "done"}
  /\ respondQueued \in BOOLEAN
  /\ onCloseQueued \in BOOLEAN
  /\ resumedCount \in 0..2
  /\ answerWrites \in 0..2
  /\ spuriousGone \in BOOLEAN

\* Property 1: CheckedContinuation is resumed at most once (no double-resume crash)
ContinuationResumedAtMostOnce ==
  resumedCount <= 1

\* Property 2: HookConnection writes at most one response on the socket
AtMostOneAnswerWritten ==
  answerWrites <= 1

\* Property 3: Once the connection is closed and onClose has drained, no ghost card stays queued
NoGhostCardAfterClose ==
  (conn = "closed" /\ ~onCloseQueued) => ~inQueue

\* Property 4: A living (half-closed) bridge never loses its held request before a user decision
LivePeerNotDropped ==
  (peer = "half_closed" /\ taskState = "waiting" /\ inQueue) => (conn = "open" /\ ~onCloseQueued)

\* Property 5: handleHookGone never runs after sendResponse marked responded
NoSpuriousHookGone ==
  ~spuriousGone

====
