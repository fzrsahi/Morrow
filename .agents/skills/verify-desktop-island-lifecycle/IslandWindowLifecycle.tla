---- MODULE IslandWindowLifecycle ----
EXTENDS Naturals

(*
  Models Windows and Linux Notch / Dynamic Island startup, sizing, visibility,
  and keyboard-focus lifecycle across:
  - shared/desktop/src-tauri/src/main.rs (setup -> island::create)
  - shared/desktop/src-tauri/src/island.rs (create, set_island_size, fit, place, island_visible, island_question_focus)
  - shared/desktop/src-tauri/src/windows_panel.rs (install, set_panel, set_question_focus)
  - shared/desktop/src/App.svelte (onMount -> reportFit, $effect -> island_visible, openPanel, settleOpen, closePanel)
  - shared/desktop/src/lib/panel.ts (IslandFit)

  Captures Issue #489's diagnostic boundary (`panel show ok` vs `frontend reported island size`)
  alongside Window hit-test readiness, hide/fullscreen focus release, and open/close transitions.
*)

VARIABLES
  hasMonitor,       \* TRUE if window.primary_monitor() or current_monitor() returns Some(...)
  windowBuilt,      \* TRUE after WebviewWindowBuilder::build() in island::create
  panelShapeSet,    \* TRUE after windows_panel::set_panel(...) in island::place()
  visible,          \* OS window visibility (window.show / window.hide)
  webviewState,     \* "loading" | "mounted" | "stalled" (WebView2 / WebKitGTK init)
  frontendReported, \* FRONTEND_REPORTED AtomicBool in island.rs
  fitPhase,         \* "collapsed" | "opening" | "open" | "closing" (IslandFit.phase)
  expanded,         \* App.svelte expanded state
  hiddenByRule,     \* islandHidden(...) (fullscreen + hideInFullscreen, or hideWhenNoSession)
  focusable         \* Windows !WS_EX_NOACTIVATE / Linux gtk_window_set_accept_focus

vars == <<
  hasMonitor, windowBuilt, panelShapeSet, visible,
  webviewState, frontendReported, fitPhase, expanded,
  hiddenByRule, focusable
>>

Init ==
  /\ hasMonitor \in BOOLEAN
  /\ windowBuilt = FALSE
  /\ panelShapeSet = FALSE
  /\ visible = FALSE
  /\ webviewState = "loading"
  /\ frontendReported = FALSE
  /\ fitPhase = "collapsed"
  /\ expanded = FALSE
  /\ hiddenByRule = FALSE
  /\ focusable = FALSE

\* island::create: build window, run initial fit(), install hooks, and call window.show()
CreateAndShowWindow ==
  /\ ~windowBuilt
  /\ windowBuilt' = TRUE
  \* fit() only calls place() -> set_panel() when current(window) is Some(monitor)
  /\ panelShapeSet' = IF hasMonitor THEN TRUE ELSE panelShapeSet
  /\ visible' = TRUE
  /\ UNCHANGED <<hasMonitor, webviewState, frontendReported, fitPhase, expanded, hiddenByRule, focusable>>

\* WebView2 (Windows) or WebKitGTK (Linux) finishes loading index.html and mounts App.svelte
WebviewMountsAndReportsFit ==
  /\ windowBuilt
  /\ webviewState = "loading"
  /\ webviewState' = "mounted"
  /\ frontendReported' = TRUE
  /\ panelShapeSet' = IF hasMonitor THEN TRUE ELSE panelShapeSet
  /\ UNCHANGED <<hasMonitor, windowBuilt, visible, fitPhase, expanded, hiddenByRule, focusable>>

\* WebView2 / WebKitGTK fails or stalls after `panel show ok` (Issue #489)
WebviewStalls ==
  /\ windowBuilt
  /\ webviewState = "loading"
  /\ webviewState' = "stalled"
  /\ UNCHANGED <<hasMonitor, windowBuilt, panelShapeSet, visible, frontendReported, fitPhase, expanded, hiddenByRule, focusable>>

\* User opens the island (pointer dwell or click): openPanel()
OpenPanel ==
  /\ webviewState = "mounted"
  /\ ~hiddenByRule
  /\ fitPhase = "collapsed"
  /\ fitPhase' = "opening"
  /\ expanded' = TRUE
  /\ panelShapeSet' = IF hasMonitor THEN TRUE ELSE panelShapeSet
  /\ UNCHANGED <<hasMonitor, windowBuilt, visible, webviewState, frontendReported, hiddenByRule, focusable>>

\* openTimer fires: settleOpen() -> fit.opened()
SettleOpen ==
  /\ webviewState = "mounted"
  /\ fitPhase = "opening"
  /\ fitPhase' = "open"
  /\ UNCHANGED <<hasMonitor, windowBuilt, panelShapeSet, visible, webviewState, frontendReported, expanded, hiddenByRule, focusable>>

\* User clicks a Question card input while panel is open: focusQuestionField -> island_question_focus(true)
FocusQuestion ==
  /\ webviewState = "mounted"
  /\ visible
  /\ expanded
  /\ ~focusable
  /\ focusable' = TRUE
  /\ UNCHANGED <<hasMonitor, windowBuilt, panelShapeSet, visible, webviewState, frontendReported, fitPhase, expanded, hiddenByRule>>

\* User leaves or answers Question card: closePanel() (only acts when fitPhase = "open")
ClosePanel ==
  /\ webviewState = "mounted"
  /\ fitPhase = "open"
  /\ fitPhase' = "closing"
  /\ expanded' = FALSE
  /\ focusable' = FALSE
  /\ UNCHANGED <<hasMonitor, windowBuilt, panelShapeSet, visible, webviewState, frontendReported, hiddenByRule>>

\* closeTimer fires: fit.closed(collapsed) -> reportFit(collapsed, false)
SettleClose ==
  /\ webviewState = "mounted"
  /\ fitPhase = "closing"
  /\ fitPhase' = "collapsed"
  /\ panelShapeSet' = IF hasMonitor THEN TRUE ELSE panelShapeSet
  /\ UNCHANGED <<hasMonitor, windowBuilt, visible, webviewState, frontendReported, expanded, hiddenByRule, focusable>>

\* Fullscreen app appears (or hideWhenNoSession triggers): $effect calls island_visible(false)
\* Note: island_visible only calls window.hide() and does NOT touch focusable.
HideIsland ==
  /\ webviewState = "mounted"
  /\ ~hiddenByRule
  /\ hiddenByRule' = TRUE
  /\ visible' = FALSE
  /\ UNCHANGED <<hasMonitor, windowBuilt, panelShapeSet, webviewState, frontendReported, fitPhase, expanded, focusable>>

\* Fullscreen app exits: $effect calls island_visible(true)
ShowIslandAgain ==
  /\ webviewState = "mounted"
  /\ hiddenByRule
  /\ hiddenByRule' = FALSE
  /\ visible' = TRUE
  /\ UNCHANGED <<hasMonitor, windowBuilt, panelShapeSet, webviewState, frontendReported, fitPhase, expanded, focusable>>

\* Terminal stall state (Issue #489) so TLC distinguishes a stalled WebView from a model deadlock
Stalled ==
  /\ webviewState = "stalled"
  /\ UNCHANGED vars

Next ==
  \/ CreateAndShowWindow
  \/ WebviewMountsAndReportsFit
  \/ WebviewStalls
  \/ OpenPanel
  \/ SettleOpen
  \/ FocusQuestion
  \/ ClosePanel
  \/ SettleClose
  \/ HideIsland
  \/ ShowIslandAgain
  \/ Stalled

\* --- Invariants ---

TypeOK ==
  /\ hasMonitor \in BOOLEAN
  /\ windowBuilt \in BOOLEAN
  /\ panelShapeSet \in BOOLEAN
  /\ visible \in BOOLEAN
  /\ webviewState \in {"loading", "mounted", "stalled"}
  /\ frontendReported \in BOOLEAN
  /\ fitPhase \in {"collapsed", "opening", "open", "closing"}
  /\ expanded \in BOOLEAN
  /\ hiddenByRule \in BOOLEAN
  /\ focusable \in BOOLEAN

\* Property 1 (Issue #489 diagnostic): A shown window must not remain stalled without frontend size report
NoWebviewStallAfterShow ==
  ~(visible /\ webviewState = "stalled" /\ ~frontendReported)

\* Property 2 (Windows hit-test): Whenever the panel window is shown, PANEL shape must be initialized
ShownPanelHasHitTestShape ==
  visible => panelShapeSet

\* Property 3 (Focus hygiene): A hidden or collapsed panel must never keep WS_EX_NOACTIVATE / accept-focus lifted
HiddenPanelNeverKeepsFocus ==
  (~visible => ~focusable) /\ (fitPhase = "collapsed" => ~focusable)

\* Property 4 (Size/Phase consistency): Expanded state only occurs when opening or open
ExpandedMatchesFitPhase ==
  expanded <=> (fitPhase \in {"opening", "open"})

====
