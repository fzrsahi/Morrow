export const title = "Windows and Linux Island Startup, Fit, and Visibility";

export const colors = {
  boot: "blue",
  ready: "teal",
  expanded: "purple",
  hidden: "orange",
  stalled: "pink",
};

export const group = (v) => {
  if (v.webviewState === "stalled") return "stalled";
  if (!v.windowBuilt || v.webviewState === "loading") return "boot";
  if (!v.visible) return "hidden";
  if (v.expanded) return "expanded";
  return "ready";
};

export const state = (v) => {
  if (!v.windowBuilt) return v.hasMonitor ? "Before launch (monitor ok)" : "Before launch (no monitor)";
  if (v.webviewState === "stalled") return "Shown, WebView stalled (#489)";
  if (v.webviewState === "loading") {
    return v.panelShapeSet ? "Window shown, WebView loading" : "Window shown (no PANEL!), WebView loading";
  }
  const vis = v.visible ? "Visible" : "Hidden";
  const focus = v.focusable ? ", Focusable" : "";
  return `${vis}: ${v.fitPhase}${focus}`;
};

export const step = (action) => {
  switch (action) {
    case "CreateAndShowWindow":
      return "island::create shows window";
    case "WebviewMountsAndReportsFit":
      return "App.svelte mounts and calls set_island_size";
    case "WebviewStalls":
      return "WebView fails to mount (#489)";
    case "OpenPanel":
      return "openPanel expands window";
    case "SettleOpen":
      return "open animation settles";
    case "FocusQuestion":
      return "question field grabs focus";
    case "ClosePanel":
      return "closePanel starts closing";
    case "SettleClose":
      return "close animation shrinks window";
    case "HideIsland":
      return "island_visible hides window";
    case "ShowIslandAgain":
      return "island_visible shows window";
    case "Stalled":
      return null;
    default:
      return action;
  }
};
