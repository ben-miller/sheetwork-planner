import { useSortable } from "@dnd-kit/sortable";
import { CSS } from "@dnd-kit/utilities";
import { type ReactNode, useEffect, useRef, useState } from "react";

const hoverRing =
  "hover:border-orange-400/70 hover:shadow-[0_0_0_2px_rgba(251,146,60,0.25)]";

export const INLAID_BOX =
  "rounded-lg border border-base-300/70 bg-base-200/50 shadow-inner";
export const INLAID_LABEL =
  "font-libertinus-sans small-caps text-[10px] font-normal text-base-content/35 text-center leading-none px-2";

export function AddTaskInput({
  onAdd,
  onDone,
  onEscape,
  initialValue,
  placeholder = "New task…",
}: {
  onAdd: (text: string) => void;
  onDone: (remaining: string) => void;
  onEscape: (draft: string) => void;
  initialValue: string;
  placeholder?: string;
}) {
  const [text, setText] = useState(initialValue);
  const ref = useRef<HTMLInputElement>(null);
  useEffect(() => {
    ref.current?.focus();
  }, []);

  return (
    <div className="font-libertinus text-base leading-tight px-2 py-1 rounded-lg border border-base-300 bg-base-100">
      <input
        ref={ref}
        value={text}
        onChange={(e) => setText(e.target.value)}
        onKeyDown={(e) => {
          if (e.key === "Enter") {
            if (text.trim()) onAdd(text.trim());
            setText("");
          }
          if (e.key === "Escape") {
            onEscape(text);
          }
        }}
        onBlur={() => {
          if (text.trim()) onAdd(text.trim());
          onDone("");
        }}
        placeholder={placeholder}
        className="w-full bg-transparent outline-none placeholder:text-base-content/30"
      />
    </div>
  );
}

export function DropPlaceholder({ text }: { text: string }) {
  return (
    <div className="font-libertinus text-base leading-tight px-2 py-1 rounded-lg border border-dashed border-base-300 bg-base-200/40 text-transparent select-none">
      {text}
    </div>
  );
}

export function TaskCard({
  text,
  important,
  appointment,
  ghost,
  hideBorder,
  readOnly,
  error,
}: {
  text: string;
  important?: boolean;
  appointment?: boolean;
  ghost?: boolean;
  hideBorder?: boolean;
  readOnly?: boolean;
  error?: boolean;
}) {
  const borderClass = ghost
    ? "border-base-300"
    : readOnly
      ? "border-transparent"
      : hideBorder
        ? `border-transparent ${hoverRing}`
        : `border-base-300 ${hoverRing}`;
  return (
    <div
      className={`font-libertinus text-base leading-tight flex items-baseline gap-1.5 px-2 py-1 rounded-lg border bg-base-100 select-none transition-colors ${readOnly ? "" : ghost ? "shadow-xl opacity-90 cursor-pointer" : "cursor-pointer"} ${error ? "border-error" : borderClass}`}
    >
      <span className={important || appointment ? "font-semibold" : ""}>
        {text}
      </span>
    </div>
  );
}

export function SortableTaskItem({
  id,
  text,
  important,
  appointment,
  disabled,
  hideBorder,
  error,
}: {
  id: string;
  text: string;
  important?: boolean;
  appointment?: boolean;
  disabled?: boolean;
  hideBorder?: boolean;
  error?: boolean;
}) {
  const {
    attributes,
    listeners,
    setNodeRef,
    transform,
    transition,
    isDragging,
  } = useSortable({ id, disabled });
  return (
    <div
      ref={setNodeRef}
      style={{ transform: CSS.Transform.toString(transform), transition }}
      {...attributes}
      {...listeners}
    >
      {isDragging ? (
        <DropPlaceholder text={text} />
      ) : (
        <TaskCard
          text={text}
          important={important}
          appointment={appointment}
          hideBorder={hideBorder}
          error={error}
        />
      )}
    </div>
  );
}

// ── Routine card (template tab) ────────────────────────────────────────────────

export function RoutineCard({
  name,
  visible,
  draggable,
  onClick,
  children,
}: {
  name: string;
  visible: boolean;
  draggable: boolean;
  onClick?: () => void;
  children?: ReactNode;
}) {
  const borderClass = draggable
    ? `border-base-300 ${hoverRing} cursor-grab active:cursor-grabbing`
    : "border-base-300";
  return (
    <button
      type="button"
      className={`rounded-lg border bg-base-100 select-none transition-colors mb-1 w-full text-left ${borderClass} ${visible ? "" : "opacity-30"}`}
      onClick={onClick}
    >
      <div className="px-2 py-1">
        <span className="font-libertinus-sans font-bold text-sm leading-tight">
          {name}
        </span>
      </div>
      {children}
    </button>
  );
}

export function SortableRoutineCard({
  id,
  name,
  visible,
  onClick,
  children,
}: {
  id: number;
  name: string;
  visible: boolean;
  onClick?: () => void;
  children?: ReactNode;
}) {
  const {
    attributes,
    listeners,
    setNodeRef,
    transform,
    transition,
    isDragging,
  } = useSortable({ id });
  return (
    <div
      ref={setNodeRef}
      style={{
        transform: CSS.Transform.toString(transform),
        transition,
        opacity: isDragging ? 0.3 : 1,
      }}
      {...attributes}
      {...listeners}
    >
      <RoutineCard name={name} visible={visible} draggable onClick={onClick}>
        {children}
      </RoutineCard>
    </div>
  );
}
