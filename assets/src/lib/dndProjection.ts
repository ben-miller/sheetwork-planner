// ── Branded ID types ──────────────────────────────────────────────────────────
// SlotId  = "<name>:<dayId>"          e.g. "main_tasks:5101"
// ItemId  = "<slotId>:<order_key>"    e.g. "main_tasks:5101:000004"
// active.id is always ItemId; over.id is SlotId | ItemId.
//
// These are exported here and imported by WeekColumnsPage — do not re-define there.

export type SlotId = string & { readonly _brand: "SlotId" };
export type ItemId = string & { readonly _brand: "ItemId" };

export const asSlotId = (s: string): SlotId => s as SlotId;
export const asItemId = (s: string): ItemId => s as ItemId;

// ── DragProjection ────────────────────────────────────────────────────────────

/**
 * The drag intent: where the active item should appear during a drag.
 *
 * Architecture invariants:
 * - `cols` (committed state) is NEVER mutated during a drag. setCols is only
 *   called in onDragEnd (on success). onDragOver only updates dragProjection.
 * - `displayCols` is derived as applyProjection(cols, dragProjection). It is
 *   the sole source of what the user sees during drag.
 * - onDragCancel only clears dragProjection. Because cols was never touched,
 *   the UI reverts to original state automatically — no rollback needed.
 *
 * dstIndex semantics:
 * - Expressed relative to committed dst slot items.
 * - If srcSlotId === dstSlotId (same-slot reorder), the active item is EXCLUDED
 *   from the list before computing the index. So dstIndex = 0 means "before the
 *   first non-active item."
 * - For cross-slot moves, the active item is not in the dst slot, so no exclusion.
 */
export type DragProjection = {
  activeId: ItemId;
  srcSlotId: SlotId;
  dstSlotId: SlotId;
  /** Insertion index in committed dst items (active excluded if same-slot). */
  dstIndex: number;
};

// ── Minimal structural interfaces ─────────────────────────────────────────────
// These are the minimum shape applyProjection/computeProjection need.
// DayCol/Slot/SlotItem in WeekColumnsPage satisfy these structurally.

export interface ProjItem {
  id: ItemId;
}

export interface ProjSlot<I extends ProjItem = ProjItem> {
  id: SlotId;
  items: I[];
}

export interface ProjCol<
  I extends ProjItem = ProjItem,
  S extends ProjSlot<I> = ProjSlot<I>,
> {
  slots: S[];
}

// ── Internal helpers ──────────────────────────────────────────────────────────

type ItemLookup<I extends ProjItem> = { slotId: SlotId; index: number; item: I };

function findItemInCols<
  I extends ProjItem,
  S extends ProjSlot<I>,
  C extends ProjCol<I, S>,
>(itemId: ItemId, cols: readonly C[]): ItemLookup<I> | null {
  for (const col of cols) {
    for (const slot of col.slots) {
      const idx = slot.items.findIndex((i) => i.id === itemId);
      if (idx !== -1) return { slotId: slot.id, index: idx, item: slot.items[idx] };
    }
  }
  return null;
}

function findSlotInCols<
  I extends ProjItem,
  S extends ProjSlot<I>,
  C extends ProjCol<I, S>,
>(slotId: SlotId, cols: readonly C[]): S | null {
  for (const col of cols) {
    const slot = col.slots.find((s) => s.id === slotId);
    if (slot) return slot;
  }
  return null;
}

// ── applyProjection ───────────────────────────────────────────────────────────

/**
 * Derive display columns from committed cols + drag projection.
 *
 * Pure and deterministic: same inputs always produce the same output.
 * Returns cols unchanged (same reference) when projection is null.
 * Does not mutate cols.
 */
export function applyProjection<
  I extends ProjItem,
  S extends ProjSlot<I>,
  C extends ProjCol<I, S>,
>(cols: readonly C[], projection: DragProjection | null): C[] {
  if (!projection) return cols as C[];

  const { activeId, srcSlotId, dstSlotId, dstIndex } = projection;
  const isSameSlot = srcSlotId === dstSlotId;

  const activeItem = findItemInCols(activeId, cols)?.item;
  if (!activeItem) return cols as C[];

  const item = activeItem as I;

  return cols.map((col) => ({
    ...col,
    slots: col.slots.map((slot): S => {
      if (slot.id === srcSlotId) {
        const filtered = slot.items.filter((i) => i.id !== activeId);
        if (isSameSlot) {
          const result = [...filtered];
          result.splice(dstIndex, 0, item);
          return { ...slot, items: result };
        }
        return { ...slot, items: filtered };
      }
      if (slot.id === dstSlotId) {
        const result = [...slot.items];
        result.splice(dstIndex, 0, item);
        return { ...slot, items: result };
      }
      return slot;
    }),
  }));
}

// ── computeProjection ─────────────────────────────────────────────────────────

type OverInfo = {
  id: string;
  rect: { top: number; height: number } | null;
};

/**
 * Compute the drag projection from the current dnd-kit over event.
 *
 * Six cases (see docs/architecture.md for full table):
 *
 * | over       | pointer position       | result                           |
 * |------------|------------------------|----------------------------------|
 * | null       | —                      | identity (return to origin)      |
 * | activeId   | —                      | identity (hovering over self)    |
 * | SlotId     | —                      | that slot, dstIndex = 0          |
 * | ItemId (N) | above item midpoint    | that slot, insert before item    |
 * | ItemId (N) | below item midpoint    | that slot, insert after item     |
 * | ItemId = self (same-slot reorder)   | handled via filtered index       |
 *
 * dstIndex is expressed in committed cols with the active item excluded from
 * the destination list when srcSlotId === dstSlotId (same-slot reorder).
 */
export function computeProjection<
  I extends ProjItem,
  S extends ProjSlot<I>,
  C extends ProjCol<I, S>,
>(
  activeId: ItemId,
  over: OverInfo | null,
  pointerY: number,
  cols: readonly C[],
): DragProjection {
  const origSrc = findItemInCols(activeId, cols);
  if (!origSrc) throw new Error(`computeProjection: activeId ${activeId} not found`);

  const identity: DragProjection = {
    activeId,
    srcSlotId: origSrc.slotId,
    dstSlotId: origSrc.slotId,
    dstIndex: origSrc.index,
  };

  if (!over) return identity;
  if (over.id === activeId) return identity;

  // Is over.id a slot ID?
  const overSlot = findSlotInCols(asSlotId(over.id), cols);
  if (overSlot) {
    return { activeId, srcSlotId: origSrc.slotId, dstSlotId: overSlot.id, dstIndex: 0 };
  }

  // over.id is an item ID
  const overItemLookup = findItemInCols(asItemId(over.id), cols);
  if (!overItemLookup) return identity;

  const isBelowMidpoint =
    over.rect != null
      ? pointerY > over.rect.top + over.rect.height / 2
      : false;

  const isSameSlot = overItemLookup.slotId === origSrc.slotId;

  let dstIndex: number;
  if (isSameSlot) {
    // Same-slot: compute index in the filtered list (active excluded)
    const slot = findSlotInCols(origSrc.slotId, cols)!;
    const filtered = slot.items.filter((i) => i.id !== activeId);
    const overIndexInFiltered = filtered.findIndex((i) => i.id === over.id);
    dstIndex =
      overIndexInFiltered >= 0
        ? overIndexInFiltered + (isBelowMidpoint ? 1 : 0)
        : origSrc.index;
  } else {
    // Cross-slot: index in committed dst items (active not present there)
    dstIndex = overItemLookup.index + (isBelowMidpoint ? 1 : 0);
  }

  return {
    activeId,
    srcSlotId: origSrc.slotId,
    dstSlotId: overItemLookup.slotId,
    dstIndex,
  };
}
