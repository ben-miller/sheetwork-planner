import { Plus } from "lucide-react";
import { useEffect, useMemo, useRef, useState } from "react";

export function TagPicker({
  label,
  values,
  options,
  implicit = [],
  errorTags = [],
  onChange,
}: {
  label: string;
  values: string[];
  options: string[];
  implicit?: string[];
  errorTags?: string[];
  onChange: (v: string[]) => void;
}) {
  const [open, setOpen] = useState(false);
  const [query, setQuery] = useState("");
  const containerRef = useRef<HTMLDivElement>(null);
  const inputRef = useRef<HTMLInputElement>(null);

  const allOptions = useMemo(
    () => [...new Set([...options, ...values])],
    [options, values],
  );
  const queryLower = query.toLowerCase();
  const filtered = useMemo(
    () => allOptions.filter((o) => o.toLowerCase().includes(queryLower)),
    [allOptions, queryLower],
  );
  const canAddCustom =
    query.trim() &&
    !allOptions.some((o) => o.toLowerCase() === query.trim().toLowerCase());

  const toggle = (v: string) =>
    onChange(
      values.includes(v) ? values.filter((x) => x !== v) : [...values, v],
    );
  const addCustom = () => {
    const v = query.trim();
    if (v && !values.includes(v)) onChange([...values, v]);
    setQuery("");
  };

  useEffect(() => {
    if (open) inputRef.current?.focus();
  }, [open]);

  useEffect(() => {
    const handler = (e: MouseEvent) => {
      if (
        containerRef.current &&
        !containerRef.current.contains(e.target as Node)
      ) {
        setOpen(false);
        setQuery("");
      }
    };
    document.addEventListener("mousedown", handler);
    return () => document.removeEventListener("mousedown", handler);
  }, []);

  return (
    <div ref={containerRef}>
      {label && (
        <div className="text-[10px] font-libertinus-sans small-caps font-normal text-base-content/40 mb-1.5">
          {label}
        </div>
      )}
      <div className="flex flex-wrap gap-1 items-center">
        {implicit.map((v) => (
          <span
            key={v}
            className={`inline-flex items-center px-1.5 py-0.5 rounded-md border text-xs font-libertinus-sans ${errorTags.includes(v) ? "bg-error/10 border-error/50 text-error" : "bg-base-200 border-base-300 text-base-content/30"}`}
          >
            {v}
          </span>
        ))}
        {values.map((v) => (
          <span
            key={v}
            className={`inline-flex items-center gap-0.5 px-1.5 py-0.5 rounded-md border text-xs font-libertinus-sans ${errorTags.includes(v) ? "bg-error/10 border-error/50 text-error" : "bg-base-200 border-base-300"}`}
          >
            {v}
            <button
              type="button"
              onMouseDown={(e) => {
                e.preventDefault();
                toggle(v);
              }}
              className="text-base-content/40 hover:text-base-content ml-0.5 leading-none"
            >
              ×
            </button>
          </span>
        ))}
        <div className="relative">
          <button
            type="button"
            onMouseDown={(e) => {
              e.preventDefault();
              setOpen((o) => !o);
            }}
            className="w-5 h-5 rounded border border-base-300 text-base-content/40 hover:text-base-content hover:border-base-content/40 flex items-center justify-center transition-colors"
          >
            <Plus size={10} />
          </button>
          {open && (
            <button
              type="button"
              aria-label="Close picker"
              className="fixed inset-0 z-10"
              onMouseDown={() => {
                setOpen(false);
                setQuery("");
              }}
              onKeyDown={(e) => {
                if (e.key === "Enter" || e.key === " ") {
                  setOpen(false);
                  setQuery("");
                }
              }}
            />
          )}
          {open && (
            <div className="absolute top-full left-0 mt-1 w-48 bg-base-100 border border-base-300 rounded-lg shadow-xl z-20 overflow-hidden">
              <div className="px-2 py-1.5 border-b border-base-300">
                <input
                  ref={inputRef}
                  value={query}
                  onChange={(e) => setQuery(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") {
                      e.preventDefault();
                      canAddCustom
                        ? addCustom()
                        : filtered[0] && toggle(filtered[0]);
                    }
                    if (e.key === "Escape") {
                      setOpen(false);
                      setQuery("");
                    }
                  }}
                  placeholder="Search…"
                  className="w-full text-xs font-libertinus-sans bg-transparent outline-none placeholder:text-base-content/25"
                />
              </div>
              <div className="max-h-44 overflow-y-auto">
                {filtered.map((opt) => (
                  <button
                    key={opt}
                    type="button"
                    onMouseDown={(e) => {
                      e.preventDefault();
                      toggle(opt);
                    }}
                    className="flex items-center gap-2 px-2.5 py-1.5 hover:bg-base-200 cursor-pointer w-full text-left"
                  >
                    <span
                      className={`w-3.5 h-3.5 rounded border flex items-center justify-center shrink-0 text-[9px] transition-colors ${values.includes(opt) ? "bg-base-content border-base-content text-base-100" : "border-base-300"}`}
                    >
                      {values.includes(opt) ? "✓" : ""}
                    </span>
                    <span className="text-xs font-libertinus-sans">{opt}</span>
                  </button>
                ))}
                {canAddCustom && (
                  <button
                    type="button"
                    onMouseDown={(e) => {
                      e.preventDefault();
                      addCustom();
                    }}
                    className="flex items-center gap-2 px-2.5 py-1.5 hover:bg-base-200 cursor-pointer border-t border-base-300 w-full text-left"
                  >
                    <span className="w-3.5 h-3.5 shrink-0" />
                    <span className="text-xs font-libertinus-sans text-base-content/50">
                      Add "{query.trim()}"
                    </span>
                  </button>
                )}
                {filtered.length === 0 && !canAddCustom && (
                  <div className="px-2.5 py-2 text-xs font-libertinus-sans text-base-content/30">
                    No options
                  </div>
                )}
              </div>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
