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

// Intercept console.{log,warn,error} and uncaught exceptions, forwarding to
// the Phoenix terminal so you don't have to copy from the browser console.
// Active only when debug mode is on (always in dev).
let _origLog: (typeof console)["log"] | null = null;
let _origWarn: (typeof console)["warn"] | null = null;
let _origError: (typeof console)["error"] | null = null;
let _onError: ((e: ErrorEvent) => void) | null = null;
let _onUnhandled: ((e: PromiseRejectionEvent) => void) | null = null;

function relay(push: PlannerPush, prefix: string, args: unknown[]) {
  const msg = prefix + args.map((a) => (typeof a === "string" ? a : JSON.stringify(a))).join(" ");
  push("log", { msg });
}

// Early error buffer: captures errors before the channel join completes.
// Installed at module load time so render-phase crashes (which React reports
// via console.error, not window.onerror) are caught before joinPlannerChannel
// is ever called from useEffect.
let _earlyBuf: string[] = [];

// Patch console.error immediately — React routes render errors through it.
_origError = console.error;
console.error = (...args: unknown[]) => {
  _origError!(...args);
  _earlyBuf.push("[error] " + args.map((a) => (typeof a === "string" ? a : JSON.stringify(a))).join(" "));
};

_onError = (e: ErrorEvent) => {
  _earlyBuf.push(`[uncaught] ${e.message} (${e.filename}:${e.lineno})`);
};
_onUnhandled = (e: PromiseRejectionEvent) => {
  _earlyBuf.push(`[unhandled rejection] ${String(e.reason)}`);
};
window.addEventListener("error", _onError);
window.addEventListener("unhandledrejection", _onUnhandled);

// Active push target — all relay closures read this, so switching channels
// doesn't require reinstalling. Multiple WeekColumnsPage instances can each
// call activateRelay without wrapping console.log more than once.
let _activePush: PlannerPush | null = null;
const _activePushes: PlannerPush[] = [];
let _relayInstalled = false;

function activateRelay(push: PlannerPush) {
  _activePushes.push(push);
  _activePush = push;

  // Flush early buffer to this push regardless.
  for (const msg of _earlyBuf) push("log", { msg });
  _earlyBuf = [];

  if (_relayInstalled) return; // Already patched — just update _activePush.
  _relayInstalled = true;

  // Upgrade window handlers to forward directly.
  if (_onError) window.removeEventListener("error", _onError);
  if (_onUnhandled) window.removeEventListener("unhandledrejection", _onUnhandled);

  _origLog = console.log;
  _origWarn = console.warn;
  // _origError already holds the real original from module-load early capture.

  console.log = (...args: unknown[]) => { _origLog!(...args); if (_activePush) relay(_activePush, "", args); };
  console.warn = (...args: unknown[]) => { _origWarn!(...args); if (_activePush) relay(_activePush, "[warn] ", args); };
  console.error = (...args: unknown[]) => { _origError!(...args); if (_activePush) relay(_activePush, "[error] ", args); };

  _onError = (e: ErrorEvent) => {
    _activePush?.("log", { msg: `[uncaught] ${e.message} (${e.filename}:${e.lineno})` });
  };
  _onUnhandled = (e: PromiseRejectionEvent) => {
    _activePush?.("log", { msg: `[unhandled rejection] ${String(e.reason)}` });
  };
  window.addEventListener("error", _onError);
  window.addEventListener("unhandledrejection", _onUnhandled);
}

function deactivateRelay(push: PlannerPush) {
  const idx = _activePushes.lastIndexOf(push);
  if (idx !== -1) _activePushes.splice(idx, 1);
  if (_activePush === push) {
    _activePush = _activePushes.length > 0 ? _activePushes[_activePushes.length - 1] : null;
  }
}

export function joinPlannerChannel(
  startDate: string,
  onWeekUpdated?: (week: Week) => void,
  socketToken?: string,
): { push: PlannerPush; leave: () => void } {
  const socket = new Socket("/socket", { params: socketToken ? { token: socketToken } : {} });
  socket.connect();
  const channel: Channel = socket.channel(`planner:${startDate}`, {});
  channel
    .join()
    .receive("ok", (reply: unknown) => {
      const r = (reply ?? {}) as Record<string, unknown>;
      // Server is authoritative: it knows Mix.env and may upgrade the level.
      const serverLevel = (r.debug_level as DebugLevel | undefined) ?? "off";
      _debugLevel = serverLevel;
      if (dndDebug()) {
        activateRelay(push);
        if (dndVerbose()) _verbosePush = push;
      } else {
        // Debug off — discard the early buffer and remove early listeners.
        _earlyBuf = [];
        if (_onError) { window.removeEventListener("error", _onError); _onError = null; }
        if (_onUnhandled) { window.removeEventListener("unhandledrejection", _onUnhandled); _onUnhandled = null; }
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
    deactivateRelay(push);
    if (_verbosePush === push) _verbosePush = null;
    channel.leave();
    socket.disconnect();
  };

  return { push, leave };
}
