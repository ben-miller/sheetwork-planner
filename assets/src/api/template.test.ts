import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { deleteRoutine, updateRoutine, updateStructure } from "./template";

function mockFetch(status: number, body: string, contentType = "text/html") {
  return vi.fn().mockResolvedValue({
    ok: status >= 200 && status < 300,
    status,
    statusText: status === 500 ? "Internal Server Error" : status === 422 ? "Unprocessable Entity" : "Error",
    headers: { get: () => contentType },
    json: () => Promise.resolve(JSON.parse(body)),
    text: () => Promise.resolve(body),
  });
}

beforeEach(() => { vi.stubGlobal("fetch", undefined); });
afterEach(() => { vi.unstubAllGlobals(); });

describe("updateRoutine error handling", () => {
  it("throws status string when server returns an HTML error page", async () => {
    vi.stubGlobal("fetch", mockFetch(500, "<!DOCTYPE html><html><body>Internal Server Error</body></html>"));
    await expect(updateRoutine(1, "routine: Test")).rejects.toThrow("500");
  });

  it("extracts the error field from a JSON error response", async () => {
    vi.stubGlobal("fetch", mockFetch(422, JSON.stringify({ error: "Invalid YAML: bad indent" }), "application/json"));
    await expect(updateRoutine(1, "bad yaml")).rejects.toThrow("Invalid YAML: bad indent");
  });

  it("falls back to status code when JSON error response has no error field", async () => {
    vi.stubGlobal("fetch", mockFetch(422, JSON.stringify({ message: "something" }), "application/json"));
    await expect(updateRoutine(1, "bad yaml")).rejects.toThrow("422");
  });

  it("returns parsed routine on success", async () => {
    const routine = { id: 1, name: "Morning", kind: "routine", only_tags: [], except_tags: [], yaml: "routine: Morning", items: [] };
    vi.stubGlobal("fetch", mockFetch(200, JSON.stringify(routine), "application/json"));
    const result = await updateRoutine(1, "routine: Morning");
    expect(result).toEqual(routine);
  });
});

describe("deleteRoutine error handling", () => {
  it("throws status string when server returns an HTML error page", async () => {
    vi.stubGlobal("fetch", mockFetch(500, "<html>crash</html>"));
    await expect(deleteRoutine(1)).rejects.toThrow("500");
  });

  it("extracts the error field from a JSON error response", async () => {
    vi.stubGlobal("fetch", mockFetch(404, JSON.stringify({ error: "Routine not found" }), "application/json"));
    await expect(deleteRoutine(99)).rejects.toThrow("Routine not found");
  });
});

describe("updateStructure error handling", () => {
  it("throws status string when server returns an HTML error page", async () => {
    vi.stubGlobal("fetch", mockFetch(500, "<html>crash</html>"));
    await expect(updateStructure("- routine: Test")).rejects.toThrow("500");
  });

  it("extracts the error field from a JSON error response", async () => {
    vi.stubGlobal("fetch", mockFetch(422, JSON.stringify({ error: "Expected a YAML list at the top level" }), "application/json"));
    await expect(updateStructure("routine: Test")).rejects.toThrow("Expected a YAML list");
  });

  it("returns parsed template data on success", async () => {
    const data = { routines: [], core_task: null, structure_yaml: "" };
    vi.stubGlobal("fetch", mockFetch(200, JSON.stringify(data), "application/json"));
    const result = await updateStructure("");
    expect(result).toEqual(data);
  });
});
