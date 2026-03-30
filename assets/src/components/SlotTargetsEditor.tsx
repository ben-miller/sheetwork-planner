import { useEffect, useState } from "react";

export type TargetRow = {
  key: string;
  label: string;
  tags: string;
  target: string;
  important: boolean;
};

export function targetsFromData(data: Record<string, unknown>): TargetRow[] {
  return Object.entries(data).map(([key, cfg]) => {
    const c = cfg as Record<string, unknown>;
    const tags = (c.tags as string[] | undefined) ?? [];
    const target = c.target != null ? String(c.target) : "";
    return {
      key,
      label: String(c.label ?? ""),
      tags: tags.join(" "),
      target,
      important: Boolean(c.important),
    };
  });
}

export function targetsToData(rows: TargetRow[]): Record<string, unknown> {
  return Object.fromEntries(
    rows.map((r) => {
      const tags = r.tags.trim().split(/\s+/).filter(Boolean);
      const targetStr = r.target.trim();
      const targetNum = Number(targetStr);
      const target =
        targetStr === ""
          ? undefined
          : !Number.isNaN(targetNum) && String(targetNum) === targetStr
            ? targetNum
            : targetStr;
      const entry: Record<string, unknown> = {
        tags,
        label: r.label,
        scope: "week",
      };
      if (target !== undefined) entry.target = target;
      if (r.important) entry.important = true;
      return [r.key, entry];
    }),
  );
}

export function SlotTargetsView({ data }: { data: Record<string, unknown> }) {
  const entries = Object.entries(data);
  if (!entries.length)
    return <p className="text-sm text-base-content/30 italic">(none)</p>;
  return (
    <div
      className="grid text-sm gap-x-3 gap-y-0.5 w-1/2"
      style={{ gridTemplateColumns: "repeat(3, 1fr)" }}
    >
      {entries.map(([key, cfg]) => {
        const c = cfg as Record<string, unknown>;
        const target = c.target != null ? String(c.target) : "";
        return (
          <>
            <span key={`k-${key}`} className="font-mono text-base-content/60">
              {key}
            </span>
            <span key={`l-${key}`}>{String(c.label ?? "")}</span>
            <span
              key={`t-${key}`}
              className="text-base-content/40 tabular-nums"
            >
              {target}
            </span>
          </>
        );
      })}
    </div>
  );
}

export function SlotTargetsEditor({
  data,
  onChange,
}: {
  data: Record<string, unknown>;
  onChange: (d: Record<string, unknown>) => void;
}) {
  const [rows, setRows] = useState<TargetRow[]>(() => targetsFromData(data));

  useEffect(() => {
    setRows(targetsFromData(data));
  }, [data]);

  const update = (next: TargetRow[]) => {
    setRows(next);
    onChange(targetsToData(next));
  };
  const remove = (i: number) => update(rows.filter((_, j) => j !== i));
  const add = () =>
    update([
      ...rows,
      { key: "", label: "", tags: "", target: "", important: false },
    ]);
  const set = (i: number, patch: Partial<TargetRow>) =>
    update(rows.map((r, j) => (j === i ? { ...r, ...patch } : r)));

  return (
    <div>
      <div
        className="grid gap-1 items-center"
        style={{ gridTemplateColumns: "9rem 1fr 9rem 4rem auto auto" }}
      >
        <span className="text-xs font-medium text-base-content/40 pb-1">
          Key
        </span>
        <span className="text-xs font-medium text-base-content/40 pb-1">
          Label
        </span>
        <span className="text-xs font-medium text-base-content/40 pb-1">
          Tags
        </span>
        <span className="text-xs font-medium text-base-content/40 pb-1">
          Target
        </span>
        <span className="text-xs font-medium text-base-content/40 pb-1 text-center">
          Imp.
        </span>
        <span />
        {rows.map((r, i) => (
          <>
            <input
              key={`k${i}`}
              value={r.key}
              onChange={(e) => set(i, { key: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40"
            />
            <input
              key={`l${i}`}
              value={r.label}
              onChange={(e) => set(i, { label: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm bg-base-100 outline-none focus:border-base-content/40"
            />
            <input
              key={`t${i}`}
              value={r.tags}
              onChange={(e) => set(i, { tags: e.target.value })}
              placeholder="e.g. chores"
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40"
            />
            <input
              key={`tg${i}`}
              value={r.target}
              onChange={(e) => set(i, { target: e.target.value })}
              className="border border-base-300 rounded px-2 py-1 text-sm font-mono bg-base-100 outline-none focus:border-base-content/40"
            />
            <div key={`imp${i}`} className="flex justify-center">
              <input
                type="checkbox"
                checked={r.important}
                onChange={(e) => set(i, { important: e.target.checked })}
                className="checkbox checkbox-xs"
              />
            </div>
            <button
              key={`d${i}`}
              type="button"
              onClick={() => remove(i)}
              className="text-base-content/30 hover:text-error text-lg leading-none px-1"
            >
              ×
            </button>
          </>
        ))}
      </div>
      <button
        type="button"
        onClick={add}
        className="mt-2 text-xs text-base-content/40 hover:text-base-content"
      >
        + Add slot type
      </button>
    </div>
  );
}
