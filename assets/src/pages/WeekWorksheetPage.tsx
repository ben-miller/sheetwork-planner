import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useEffect, useState } from "react";
import { useParams } from "react-router-dom";
import {
  fetchWeek,
  fetchWeekSlotTargets,
  saveWeekSlotTargets,
} from "../api/weeks";
import { QuoteEditor } from "../components/QuoteEditor";
import { SlotTargetsEditor } from "../components/SlotTargetsEditor";
import WeekLayout from "../components/WeekLayout";

function usePdfTimestamp() {
  const [t, setT] = useState(Date.now);

  useEffect(() => {
    import("phoenix")
      .then(({ Socket }) => {
        const socket = new Socket("/socket", {});
        socket.connect();
        const channel = socket.channel("file_watcher:updates", {});
        channel.on("changed", () => setT(Date.now()));
        channel.join();
        return () => {
          channel.leave();
          socket.disconnect();
        };
      })
      .catch(() => {});
  }, []);

  return t;
}

export default function WeekWorksheetPage() {
  const { startDate } = useParams<{ startDate: string }>();
  const t = usePdfTimestamp();
  const queryClient = useQueryClient();

  const { data: week } = useQuery({
    queryKey: ["weeks", startDate],
    queryFn: () => {
      if (!startDate) throw new Error("startDate required");
      return fetchWeek(startDate);
    },
    enabled: !!startDate,
  });

  const { data: weekSlotTargets } = useQuery({
    queryKey: ["week-slot-targets", startDate],
    queryFn: () => {
      if (!startDate) throw new Error("startDate required");
      return fetchWeekSlotTargets(startDate);
    },
    enabled: !!startDate,
  });

  useEffect(() => {
    queryClient.invalidateQueries({ queryKey: ["weeks", startDate] });
  }, [t, startDate, queryClient]);

  const pdfSrc = startDate ? `/worksheets/weekly/week-${startDate}?t=${t}` : "";

  return (
    <WeekLayout>
      <div className="grid grid-cols-[1fr_min(850px,45vw)] h-full overflow-hidden">
        <div className="border-r border-base-300 p-6 overflow-y-auto flex flex-col gap-8">
          <div>
            <h2 className="font-libertinus-sans font-semibold text-sm text-base-content/50 mb-3">
              Quote
            </h2>
            {startDate && (
              <QuoteEditor startDate={startDate} quote={week?.quote} />
            )}
          </div>
          <div>
            <h2 className="font-libertinus-sans font-semibold text-sm text-base-content/50 mb-1">
              Slot Targets
            </h2>
            <p className="text-xs text-base-content/40 mb-3">
              Override default slot targets for this week. Empty = inherit
              defaults.
            </p>
            {startDate && (
              <SlotTargetsEditor
                data={weekSlotTargets ?? {}}
                onChange={(targets) => saveWeekSlotTargets(startDate, targets)}
              />
            )}
          </div>
        </div>
        <div className="overflow-hidden">
          <iframe
            src={pdfSrc}
            className="w-full h-full border-none"
            title="Weekly worksheet PDF"
          />
        </div>
      </div>
    </WeekLayout>
  );
}
