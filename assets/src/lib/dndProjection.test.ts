import { describe, expect, it } from "vitest";
import {
  applyProjection,
  asItemId,
  asSlotId,
  computeProjection,
  type DragProjection,
  type ProjCol,
  type ProjItem,
  type ProjSlot,
} from "./dndProjection";

// ── Test helpers ──────────────────────────────────────────────────────────────

const sid = asSlotId;
const iid = asItemId;

const item = (id: string): ProjItem => ({ id: iid(id) });
const slot = (id: string, items: ProjItem[]): ProjSlot => ({
  id: sid(id),
  items,
});
const col = (...slots: ProjSlot[]): ProjCol => ({ slots });

// A rect whose midpoint is at y=120 (top=100, height=40).
const RECT = { top: 100, height: 40 };
const ABOVE_MID = 110; // 110 < 120 → above midpoint
const BELOW_MID = 130; // 130 > 120 → below midpoint

// ── applyProjection ───────────────────────────────────────────────────────────

describe("applyProjection", () => {
  it("null projection returns cols unchanged (same reference)", () => {
    const cols = [col(slot("s1", [item("a"), item("b")]))];
    expect(applyProjection(cols, null)).toBe(cols);
  });

  it("identity projection preserves original order", () => {
    // Active item A is at index 1; identity keeps it there.
    const cols = [col(slot("s1", [item("x"), item("a"), item("y")]))];
    const proj: DragProjection = {
      activeId: iid("a"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s1"),
      dstIndex: 1,
    };
    const result = applyProjection(cols, proj);
    expect(result[0].slots[0].items.map((i) => i.id)).toEqual([
      iid("x"),
      iid("a"),
      iid("y"),
    ]);
  });

  it("same-slot reorder forward: A B C D → B C A D", () => {
    // A is at index 0; move to after C (dstIndex=2 in filtered [B,C,D])
    const cols = [col(slot("s1", [item("a"), item("b"), item("c"), item("d")]))];
    const proj: DragProjection = {
      activeId: iid("a"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s1"),
      dstIndex: 2,
    };
    expect(applyProjection(cols, proj)[0].slots[0].items.map((i) => i.id)).toEqual([
      iid("b"),
      iid("c"),
      iid("a"),
      iid("d"),
    ]);
  });

  it("same-slot reorder backward: A B C D → C A B D", () => {
    // C is at index 2; move to before B (dstIndex=1 in filtered [A,B,D])
    const cols = [col(slot("s1", [item("a"), item("b"), item("c"), item("d")]))];
    const proj: DragProjection = {
      activeId: iid("c"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s1"),
      dstIndex: 1,
    };
    expect(applyProjection(cols, proj)[0].slots[0].items.map((i) => i.id)).toEqual([
      iid("a"),
      iid("c"),
      iid("b"),
      iid("d"),
    ]);
  });

  it("cross-slot move: item removed from src, inserted at dstIndex in dst", () => {
    const cols = [
      col(slot("s1", [item("a"), item("b")]), slot("s2", [item("x"), item("y")])),
    ];
    const proj: DragProjection = {
      activeId: iid("a"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s2"),
      dstIndex: 1,
    };
    const result = applyProjection(cols, proj);
    expect(result[0].slots[0].items.map((i) => i.id)).toEqual([iid("b")]);
    expect(result[0].slots[1].items.map((i) => i.id)).toEqual([
      iid("x"),
      iid("a"),
      iid("y"),
    ]);
  });

  it("cross-slot, dstIndex = 0: inserted at top of dst", () => {
    const cols = [
      col(slot("s1", [item("a")]), slot("s2", [item("x"), item("y")])),
    ];
    const proj: DragProjection = {
      activeId: iid("a"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s2"),
      dstIndex: 0,
    };
    expect(
      applyProjection(cols, proj)[0].slots[1].items.map((i) => i.id),
    ).toEqual([iid("a"), iid("x"), iid("y")]);
  });

  it("cross-slot, dstIndex = dst.items.length: inserted at bottom of dst", () => {
    const cols = [
      col(slot("s1", [item("a")]), slot("s2", [item("x"), item("y")])),
    ];
    const proj: DragProjection = {
      activeId: iid("a"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s2"),
      dstIndex: 2,
    };
    expect(
      applyProjection(cols, proj)[0].slots[1].items.map((i) => i.id),
    ).toEqual([iid("x"), iid("y"), iid("a")]);
  });

  it("src slot becomes empty when its only item moves cross-slot", () => {
    const cols = [col(slot("s1", [item("a")]), slot("s2", [item("x")]))];
    const proj: DragProjection = {
      activeId: iid("a"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s2"),
      dstIndex: 0,
    };
    const result = applyProjection(cols, proj);
    expect(result[0].slots[0].items).toHaveLength(0);
    expect(result[0].slots[1].items.map((i) => i.id)).toEqual([
      iid("a"),
      iid("x"),
    ]);
  });

  it("activeId not found in cols → returns cols unchanged", () => {
    const cols = [col(slot("s1", [item("x")]))];
    const proj: DragProjection = {
      activeId: iid("missing"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s2"),
      dstIndex: 0,
    };
    expect(applyProjection(cols, proj)).toBe(cols);
  });

  it("unrelated cols and slots are not mutated", () => {
    const unchanged = slot("s3", [item("z")]);
    const cols = [
      col(slot("s1", [item("a")]), slot("s2", [item("x")])),
      col(unchanged),
    ];
    const proj: DragProjection = {
      activeId: iid("a"),
      srcSlotId: sid("s1"),
      dstSlotId: sid("s2"),
      dstIndex: 0,
    };
    const result = applyProjection(cols, proj);
    // The unrelated slot object is the same reference (no copy made)
    expect(result[1].slots[0]).toBe(unchanged);
  });
});

// ── computeProjection ─────────────────────────────────────────────────────────

describe("computeProjection", () => {
  // Cols for most tests: two slots in one col
  //   s1: [a, b, c]
  //   s2: [x, y]
  const baseCols = [col(slot("s1", [item("a"), item("b"), item("c")]), slot("s2", [item("x"), item("y")]))];

  it("over = null → identity (return to origin)", () => {
    const proj = computeProjection(iid("b"), null, 0, baseCols);
    expect(proj).toMatchObject({
      srcSlotId: sid("s1"),
      dstSlotId: sid("s1"),
      dstIndex: 1, // b is at committed index 1
    });
  });

  it("over.id === activeId → identity (hovering over self)", () => {
    const proj = computeProjection(
      iid("b"),
      { id: "b", rect: RECT },
      ABOVE_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s1"), dstIndex: 1 });
  });

  it("over.id is a slot ID (empty container) → dstIndex = 0", () => {
    const cols = [
      col(slot("s1", [item("a")]), slot("empty", [])),
    ];
    const proj = computeProjection(
      iid("a"),
      { id: "empty", rect: null },
      0,
      cols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("empty"), dstIndex: 0 });
  });

  // ── Same-slot (reorder within s1) ──────────────────────────────────────────

  it("same-slot, pointer above over item midpoint → insert before that item", () => {
    // Dragging 'a' (index 0), hovering over 'c' (index 2 in committed, 1 in filtered [b,c])
    // Above midpoint → insert before c → dstIndex = 1
    const proj = computeProjection(
      iid("a"),
      { id: "c", rect: RECT },
      ABOVE_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s1"), dstIndex: 1 });
  });

  it("same-slot, pointer below over item midpoint → insert after that item", () => {
    // Dragging 'a' (index 0), hovering over 'c' (filtered index 1), below midpoint
    // → dstIndex = 2 (after c in filtered [b,c])
    const proj = computeProjection(
      iid("a"),
      { id: "c", rect: RECT },
      BELOW_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s1"), dstIndex: 2 });
  });

  it("same-slot, hovering over top item (above midpoint) → dstIndex = 0", () => {
    // Dragging 'c', hovering over 'a' (filtered index 0), above midpoint
    const proj = computeProjection(
      iid("c"),
      { id: "a", rect: RECT },
      ABOVE_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s1"), dstIndex: 0 });
  });

  it("same-slot, hovering over bottom item (below midpoint) → dstIndex = filtered.length", () => {
    // Dragging 'a', hovering over 'c' (filtered index 1), below midpoint → dstIndex = 2
    const proj = computeProjection(
      iid("a"),
      { id: "c", rect: RECT },
      BELOW_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s1"), dstIndex: 2 });
  });

  // ── Cross-slot ─────────────────────────────────────────────────────────────

  it("cross-slot, pointer above over item midpoint → insert before that item", () => {
    // Dragging 'a' from s1, hovering over 'y' (s2 committed index 1), above midpoint
    // → dstIndex = 1
    const proj = computeProjection(
      iid("a"),
      { id: "y", rect: RECT },
      ABOVE_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ srcSlotId: sid("s1"), dstSlotId: sid("s2"), dstIndex: 1 });
  });

  it("cross-slot, pointer below over item midpoint → insert after that item", () => {
    // Dragging 'a' from s1, hovering over 'y' (s2 committed index 1), below midpoint
    // → dstIndex = 2
    const proj = computeProjection(
      iid("a"),
      { id: "y", rect: RECT },
      BELOW_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ srcSlotId: sid("s1"), dstSlotId: sid("s2"), dstIndex: 2 });
  });

  it("cross-slot, hovering over top item (above midpoint) → dstIndex = 0", () => {
    // Dragging 'a' from s1, hovering over 'x' (s2 committed index 0), above midpoint
    const proj = computeProjection(
      iid("a"),
      { id: "x", rect: RECT },
      ABOVE_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s2"), dstIndex: 0 });
  });

  it("cross-slot, hovering over bottom item (below midpoint) → dstIndex = dst.items.length", () => {
    // Dragging 'a' from s1, hovering over 'y' (s2 committed index 1, last), below midpoint
    // → dstIndex = 2 = s2.items.length
    const proj = computeProjection(
      iid("a"),
      { id: "y", rect: RECT },
      BELOW_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s2"), dstIndex: 2 });
  });

  it("over.id not found in cols → identity", () => {
    const proj = computeProjection(
      iid("a"),
      { id: "ghost", rect: RECT },
      BELOW_MID,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s1"), dstIndex: 0 });
  });

  it("over.rect = null → treats pointer as above midpoint (isBelowMidpoint = false)", () => {
    // With no rect, isBelowMidpoint defaults to false → insert before
    const proj = computeProjection(
      iid("a"),
      { id: "y", rect: null },
      0,
      baseCols,
    );
    expect(proj).toMatchObject({ dstSlotId: sid("s2"), dstIndex: 1 }); // before y
  });
});

// ── Round-trip: computeProjection → applyProjection ──────────────────────────

describe("computeProjection + applyProjection round-trip", () => {
  it("identity projection round-trip produces original order", () => {
    const cols = [col(slot("s1", [item("a"), item("b"), item("c")]))];
    const proj = computeProjection(iid("b"), null, 0, cols);
    const result = applyProjection(cols, proj);
    expect(result[0].slots[0].items.map((i) => i.id)).toEqual([
      iid("a"),
      iid("b"),
      iid("c"),
    ]);
  });

  it("cross-slot move: item lands at correct position in dst", () => {
    const cols = [col(slot("s1", [item("a"), item("b")]), slot("s2", [item("x"), item("y")]))];
    // Drag 'b' from s1, drop below 'x' in s2 → lands between x and y
    const proj = computeProjection(
      iid("b"),
      { id: "x", rect: RECT },
      BELOW_MID,
      cols,
    );
    const result = applyProjection(cols, proj);
    expect(result[0].slots[0].items.map((i) => i.id)).toEqual([iid("a")]);
    expect(result[0].slots[1].items.map((i) => i.id)).toEqual([
      iid("x"),
      iid("b"),
      iid("y"),
    ]);
  });

  it("same-slot reorder: item moves to expected position", () => {
    const cols = [col(slot("s1", [item("a"), item("b"), item("c"), item("d")]))];
    // Drag 'a', drop below 'c' → should land between c and d
    const proj = computeProjection(
      iid("a"),
      { id: "c", rect: RECT },
      BELOW_MID,
      cols,
    );
    const result = applyProjection(cols, proj);
    expect(result[0].slots[0].items.map((i) => i.id)).toEqual([
      iid("b"),
      iid("c"),
      iid("a"),
      iid("d"),
    ]);
  });
});
