import {
  closestCenter,
  DndContext,
  type DragEndEvent,
  DragOverlay,
  type DragStartEvent,
  PointerSensor,
  useSensor,
  useSensors,
} from "@dnd-kit/core";
import {
  arrayMove,
  SortableContext,
  verticalListSortingStrategy,
} from "@dnd-kit/sortable";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useState } from "react";
import {
  createRoutine,
  fetchTemplate,
  repositionRoutine,
  type RoutineRow,
} from "../api/template";
import { useErrorAlert } from "./Modal";
import { RoutineEditModal } from "./RoutineEditModal";
import {
  AddTaskInput,
  INLAID_BOX,
  INLAID_LABEL,
  RoutineCard,
  SortableRoutineCard,
} from "./TaskDnd";

export function RoutineStructureList() {
  const qc = useQueryClient();
  const { data: templateData } = useQuery({
    queryKey: ["template"],
    queryFn: fetchTemplate,
  });
  const routines = templateData?.routines ?? [];
  const coreTask = templateData?.core_task ?? null;

  const [localOrder, setLocalOrder] = useState<number[] | null>(null);
  const [activeId, setActiveId] = useState<number | null>(null);
  const [editingRoutine, setEditingRoutine] = useState<RoutineRow | null>(null);
  const [adding, setAdding] = useState(false);
  const { showError, errorModal } = useErrorAlert();

  const orderedIds = localOrder ?? routines.map((r) => r.id);
  const routineMap = Object.fromEntries(routines.map((r) => [r.id, r]));
  const orderedRoutines = orderedIds.map((id) => routineMap[id]).filter(Boolean);

  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 5 } }),
  );

  const handleDragStart = useCallback((e: DragStartEvent) => {
    setActiveId(e.active.id as number);
  }, []);

  const handleDragEnd = useCallback(
    async (e: DragEndEvent) => {
      setActiveId(null);
      const { active, over } = e;
      if (!over || active.id === over.id) return;

      const oldIndex = orderedIds.indexOf(active.id as number);
      const newIndex = orderedIds.indexOf(over.id as number);
      if (oldIndex === -1 || newIndex === -1) return;

      const newOrder = arrayMove(orderedIds, oldIndex, newIndex);
      setLocalOrder(newOrder);

      try {
        await repositionRoutine(active.id as number, newIndex + 1);
        await qc.invalidateQueries({ queryKey: ["template"] });
      } catch {
        setLocalOrder(null);
      }
    },
    [orderedIds, qc],
  );

  const handleCreate = useCallback(
    async (name: string) => {
      setAdding(false);
      try {
        const newRoutine = await createRoutine(name);
        qc.setQueryData(
          ["template"],
          (
            old:
              | { routines: RoutineRow[]; core_task: RoutineRow | null }
              | undefined,
          ) =>
            old ? { ...old, routines: [...old.routines, newRoutine] } : old,
        );
        setEditingRoutine(newRoutine);
      } catch (err) {
        showError(err instanceof Error ? err.message : "Failed to create routine");
      }
    },
    [qc, showError],
  );

  return (
    <div className="flex flex-col gap-1 group">
      <DndContext
        sensors={sensors}
        collisionDetection={closestCenter}
        onDragStart={handleDragStart}
        onDragEnd={handleDragEnd}
      >
        {coreTask && (
          <RoutineCard
            name={coreTask.name}
            visible={true}
            draggable={false}
            onClick={() => setEditingRoutine(coreTask)}
          />
        )}
        <SortableContext items={orderedIds} strategy={verticalListSortingStrategy}>
          {orderedRoutines.map((r) => (
            <SortableRoutineCard
              key={r.id}
              id={r.id}
              name={r.name}
              visible={true}
              onClick={() => setEditingRoutine(r)}
            />
          ))}
        </SortableContext>
        {adding ? (
          <AddTaskInput
            onAdd={handleCreate}
            onDone={() => setAdding(false)}
            onEscape={() => setAdding(false)}
            initialValue=""
            placeholder="New routine…"
          />
        ) : (
          <button
            type="button"
            onClick={() => setAdding(true)}
            className={`${INLAID_BOX} border-dashed ${INLAID_LABEL} py-px cursor-pointer select-none opacity-0 group-hover:opacity-100 transition-opacity hover:bg-base-300/60 hover:text-base-content/70 w-full`}
          >
            +
          </button>
        )}
        <DragOverlay>
          {activeId != null && routineMap[activeId] ? (
            <RoutineCard
              name={routineMap[activeId].name}
              visible={true}
              draggable
            />
          ) : null}
        </DragOverlay>
      </DndContext>

      {editingRoutine && (
        <RoutineEditModal
          routine={editingRoutine}
          onClose={() => setEditingRoutine(null)}
          onSaved={() => {
            setEditingRoutine(null);
            qc.invalidateQueries({ queryKey: ["template"] });
          }}
          onDeleted={() => setEditingRoutine(null)}
        />
      )}
      {errorModal}
    </div>
  );
}
