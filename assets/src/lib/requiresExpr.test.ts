import { describe, expect, it } from "vitest";
import { evaluateRequires, tryEvaluateRequires } from "./requiresExpr";

describe("evaluateRequires", () => {
  // Null / empty → always true
  it("returns true for null", () =>
    expect(evaluateRequires(null, [])).toBe(true));
  it("returns true for undefined", () =>
    expect(evaluateRequires(undefined, [])).toBe(true));
  it("returns true for empty string", () =>
    expect(evaluateRequires("", [])).toBe(true));
  it("returns true for whitespace", () =>
    expect(evaluateRequires("  ", [])).toBe(true));

  // Wildcard
  it("returns true when offers contains *", () =>
    expect(evaluateRequires("morning", ["*"])).toBe(true));

  // Single tag
  it("matches a single tag", () =>
    expect(evaluateRequires("morning", ["morning"])).toBe(true));
  it("fails a single tag not in offers", () =>
    expect(evaluateRequires("morning", ["evening"])).toBe(false));

  // AND
  it("AND requires both tags", () =>
    expect(
      evaluateRequires("morning AND in-kichijoji", ["morning", "in-kichijoji"]),
    ).toBe(true));
  it("AND fails if one tag missing", () =>
    expect(evaluateRequires("morning AND in-kichijoji", ["morning"])).toBe(
      false,
    ));
  it("AND fails if both missing", () =>
    expect(evaluateRequires("morning AND in-kichijoji", [])).toBe(false));

  // OR
  it("OR matches if either tag present", () =>
    expect(evaluateRequires("morning OR evening", ["evening"])).toBe(true));
  it("OR matches if both present", () =>
    expect(evaluateRequires("morning OR evening", ["morning", "evening"])).toBe(
      true,
    ));
  it("OR fails if neither present", () =>
    expect(evaluateRequires("morning OR evening", [])).toBe(false));

  // NOT
  it("NOT negates a present tag", () =>
    expect(evaluateRequires("NOT morning", ["morning"])).toBe(false));
  it("NOT passes when tag absent", () =>
    expect(evaluateRequires("NOT morning", ["evening"])).toBe(true));

  // Precedence: AND binds tighter than OR
  it("AND binds tighter than OR", () => {
    // a OR b AND c = a OR (b AND c)
    expect(
      evaluateRequires("morning OR lunch AND in-kichijoji", ["morning"]),
    ).toBe(true);
    expect(
      evaluateRequires("morning OR lunch AND in-kichijoji", ["lunch"]),
    ).toBe(false);
    expect(
      evaluateRequires("morning OR lunch AND in-kichijoji", [
        "lunch",
        "in-kichijoji",
      ]),
    ).toBe(true);
  });

  // Parentheses
  it("parentheses override precedence", () => {
    expect(
      evaluateRequires("(morning OR lunch) AND in-kichijoji", [
        "morning",
        "in-kichijoji",
      ]),
    ).toBe(true);
    expect(
      evaluateRequires("(morning OR lunch) AND in-kichijoji", ["morning"]),
    ).toBe(false);
    expect(
      evaluateRequires("(morning OR lunch) AND in-kichijoji", [
        "lunch",
        "in-kichijoji",
      ]),
    ).toBe(true);
  });

  // Case-insensitive keywords
  it("accepts lowercase and/or/not", () => {
    expect(
      evaluateRequires("morning and in-kichijoji", ["morning", "in-kichijoji"]),
    ).toBe(true);
    expect(evaluateRequires("morning or evening", ["evening"])).toBe(true);
    expect(evaluateRequires("not morning", ["evening"])).toBe(true);
  });

  // Real-world expressions
  it("3-way AND", () => {
    expect(
      evaluateRequires("in-kichijoji AND morning AND weekday", [
        "in-kichijoji",
        "morning",
        "weekday",
      ]),
    ).toBe(true);
    expect(
      evaluateRequires("in-kichijoji AND morning AND weekday", [
        "in-kichijoji",
        "morning",
      ]),
    ).toBe(false);
  });

  // Syntax errors
  it("throws on trailing operator", () =>
    expect(() => evaluateRequires("morning AND", [])).toThrow());
  it("throws on leading operator", () =>
    expect(() => evaluateRequires("AND morning", [])).toThrow());
  it("throws on double operator", () =>
    expect(() => evaluateRequires("morning AND AND evening", [])).toThrow());
  it("throws on extra token after valid expr", () =>
    expect(() => evaluateRequires("morning evening", [])).toThrow());
});

describe("tryEvaluateRequires", () => {
  it("returns true on parse error (permissive)", () =>
    expect(tryEvaluateRequires("morning AND", [])).toBe(true));
  it("still evaluates valid expressions", () =>
    expect(tryEvaluateRequires("morning", ["morning"])).toBe(true));
  it("still returns false for valid non-matching expressions", () =>
    expect(tryEvaluateRequires("morning", [])).toBe(false));
});
