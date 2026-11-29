export const title = "macOS HookServer Held Request Lifecycle";

export const colors = {
  idle: "blue",
  waiting: "yellow",
  closing: "orange",
  settled: "teal",
};

export const group = (v) => {
  if (v.taskState === "idle") return "idle";
  if (v.inQueue && v.peer === "half_closed") return "waiting";
  if (v.conn === "closed" && !v.contextPresent && !v.inQueue && v.taskState === "done" && !v.respondQueued && !v.onCloseQueued) {
    return "settled";
  }
  return "closing";
};

export const state = (v) => {
  if (v.taskState === "idle") return "Ready";
  if (v.conn === "closed" && !v.contextPresent && !v.inQueue && v.taskState === "done" && !v.respondQueued && !v.onCloseQueued) {
    return v.answerWrites > 0 ? "Settled (answered)" : "Settled (peer gone)";
  }
  const peer = v.peer === "half_closed" ? "Peer alive" : "Peer dead";
  const card = v.inQueue ? "Card queued" : "Card removed";
  const sock = v.conn === "open" ? "Socket open" : "Socket closed";
  const task =
    v.taskState === "waiting"
      ? "Task waiting"
      : v.taskState === "resumed"
        ? "Task resumed"
        : v.respondQueued
          ? "Write queued"
          : "Task done";
  return [peer, `${card}, ${sock}, ${task}`];
};

export const step = (action, from, to) => {
  switch (action) {
    case "HoldAndQueue":
      return "hold request and queue card";
    case "UserDecides":
      return "user decides on card";
    case "TaskSendResponse":
      return "sendResponse marks responded and queues write";
    case "ConnRespond":
      return to.answerWrites > from.answerWrites
        ? "socket writes answer and closes"
        : "socket already closed; drop write";
    case "PeerDies":
      return "bridge process dies";
    case "WatchOrSafetyNetCloses":
      return "peer watch or safety net closes socket";
    case "OnCloseMainActor":
      return !from.responded && from.inQueue
        ? "onClose removes ghost card via handleHookGone"
        : "onClose cleans up context";
    case "Done":
      return null;
    default:
      return action;
  }
};
