import { useEffect, useState } from "react";

export function usePdfTimestamp() {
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
