import { type Channel, Socket } from "phoenix";
import type { Week } from "../types";

export type PlannerPush = (event: string, payload: object) => void;

let _debug = false;
export const dndDebug = () => _debug;

export function joinPlannerChannel(
  startDate: string,
  onWeekUpdated?: (week: Week) => void,
): { push: PlannerPush; leave: () => void } {
  const socket = new Socket("/socket");
  socket.connect();
  const channel: Channel = socket.channel(`planner:${startDate}`);
  channel
    .join()
    .receive("ok", (payload: unknown) => {
      _debug = (payload as { debug: boolean }).debug;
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
    channel.leave();
    socket.disconnect();
  };

  return { push, leave };
}
