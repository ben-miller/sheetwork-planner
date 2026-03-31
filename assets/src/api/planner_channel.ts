import { type Channel, Socket } from "phoenix";
import type { Week } from "../types";

export type PlannerPush = (event: string, payload: object) => void;

type DebugLevel = "off" | "normal" | "verbose";
let _debugLevel: DebugLevel = "off";
let _verbosePush: PlannerPush | null = null;

export const dndDebug = () => _debugLevel !== "off";
export const dndVerbose = () => _debugLevel === "verbose";

// Send a verbose-only log to the server (file only, not terminal).
// Only call when dndVerbose() is true.
export function logVerbose(msg: string) {
  _verbosePush?.("log_verbose", { msg });
}

// Intercept console.log and forward to the server so you can see JS logs in
// the Phoenix terminal without copy-pasting. Active only when debug mode is on.
let _origLog: (typeof console)["log"] | null = null;

function installConsoleRelay(push: PlannerPush) {
  _origLog = console.log;
  console.log = (...args: unknown[]) => {
    _origLog!(...args);
    const msg = args
      .map((a) => (typeof a === "string" ? a : JSON.stringify(a)))
      .join(" ");
    push("log", { msg });
  };
}

function removeConsoleRelay() {
  if (_origLog) {
    console.log = _origLog;
    _origLog = null;
  }
  _verbosePush = null;
}

export function joinPlannerChannel(
  startDate: string,
  onWeekUpdated?: (week: Week) => void,
): { push: PlannerPush; leave: () => void } {
  // URL param can request verbose; server may upgrade the baseline (e.g. dev mode → normal).
  const debugParam = new URLSearchParams(window.location.search).get("debug");
  const requested: DebugLevel = debugParam === "verbose" ? "verbose" : debugParam !== null ? "normal" : "off";

  const socket = new Socket("/socket");
  socket.connect();
  const channel: Channel = socket.channel(`planner:${startDate}`, { debug: requested });
  channel
    .join()
    .receive("ok", (reply: unknown) => {
      const r = (reply ?? {}) as Record<string, unknown>;
      // Server is authoritative: it knows Mix.env and may upgrade the level.
      const serverLevel = (r.debug_level as DebugLevel | undefined) ?? "off";
      _debugLevel = serverLevel;
      if (dndDebug()) {
        installConsoleRelay(push);
        if (dndVerbose()) _verbosePush = push;
      }
    })
    .receive("error", (err: unknown) =>
      console.error("planner channel join error", err),
    )
    .receive("timeout", () => console.error("planner channel join timeout"));

  channel.on("week_updated", (payload: Record<string, unknown>) =>
    onWeekUpdated?.((payload as { week: Week }).week),
  );

  const push: PlannerPush = (event, payload) => {
    channel.push(event, payload as Record<string, unknown>);
  };

  const leave = () => {
    removeConsoleRelay();
    channel.leave();
    socket.disconnect();
  };

  return { push, leave };
}
