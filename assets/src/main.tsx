import "@fontsource/geist-sans";
import "@fontsource/libertinus-serif";
import "@fontsource/libertinus-sans";
import {
  QueryClient,
  QueryClientProvider,
  useQueryClient,
} from "@tanstack/react-query";
import { Socket } from "phoenix";
import { StrictMode, useEffect } from "react";
import { createRoot } from "react-dom/client";
import App from "./App";

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 30_000,
      retry: 1,
    },
  },
});

function WeekImportListener() {
  const qc = useQueryClient();
  useEffect(() => {
    const socket = new Socket("/socket");
    socket.connect();
    const channel = socket.channel("file_watcher:updates");
    channel.join();
    channel.on("imported", ({ start_date }) => {
      qc.invalidateQueries({ queryKey: ["weeks", start_date] });
    });
    return () => {
      channel.leave();
      socket.disconnect();
    };
  }, [qc]);
  return null;
}

const rootEl = document.getElementById("root");
if (!rootEl) throw new Error("Root element not found");
createRoot(rootEl).render(
  <StrictMode>
    <QueryClientProvider client={queryClient}>
      <WeekImportListener />
      <App />
    </QueryClientProvider>
  </StrictMode>,
);
