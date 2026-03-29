import { useQueryClient } from "@tanstack/react-query";
import { useEffect, useRef, useState } from "react";

export function QuoteEditor({
  startDate,
  quote,
}: {
  startDate: string;
  quote: { text: string; author: string | null } | null | undefined;
}) {
  const qc = useQueryClient();
  const [text, setText] = useState(quote?.text ?? "");
  const [author, setAuthor] = useState(quote?.author ?? "");
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    setText(quote?.text ?? "");
    setAuthor(quote?.author ?? "");
  }, [quote?.text, quote?.author]);

  const save = (t: string, a: string) => {
    if (timer.current) clearTimeout(timer.current);
    timer.current = setTimeout(async () => {
      await fetch(`/api/weeks/${startDate}/quote`, {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ text: t, author: a }),
      });
      qc.invalidateQueries({ queryKey: ["weeks", startDate] });
    }, 600);
  };

  return (
    <div className="flex flex-col gap-2">
      <textarea
        value={text}
        onChange={(e) => {
          setText(e.target.value);
          save(e.target.value, author);
        }}
        placeholder="Quote text…"
        rows={3}
        className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus bg-base-100 resize-none outline-none focus:border-base-content/40"
      />
      <input
        value={author}
        onChange={(e) => {
          setAuthor(e.target.value);
          save(text, e.target.value);
        }}
        placeholder="Author…"
        className="border border-base-300 rounded-lg px-3 py-2 text-sm font-libertinus-sans bg-base-100 outline-none focus:border-base-content/40"
      />
    </div>
  );
}
