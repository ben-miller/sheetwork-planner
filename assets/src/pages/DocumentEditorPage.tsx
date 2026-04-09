import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useEffect, useRef, useState } from "react";
import { useNavigate, useParams } from "react-router-dom";
import {
  documentPdfUrl,
  fetchDocument,
  updateDocument,
} from "../api/documents";
import { YamlEditor } from "../components/YamlEditor";
import DocLayout from "../components/DocLayout";

const AUTOSAVE_MS = 800;

export default function DocumentEditorPage() {
  const { id } = useParams<{ id: string }>();
  const docId = Number(id);
  const qc = useQueryClient();
  const navigate = useNavigate();

  const { data: doc, isLoading } = useQuery({
    queryKey: ["documents", docId],
    queryFn: () => fetchDocument(docId),
    enabled: !!docId,
  });

  const [yaml, setYaml] = useState("");
  const [pdfTs, setPdfTs] = useState(Date.now());
  const [paneMode, setPaneMode] = useState<"split" | "editor" | "pdf">("split");
  const [saving, setSaving] = useState(false);
  const saveTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const pendingYamlRef = useRef<string | null>(null);

  // Sync doc into local state when it first loads.
  useEffect(() => {
    if (doc) setYaml(doc.yaml_content);
  }, [doc]);

  const saveMutation = useMutation({
    mutationFn: (content: string) =>
      updateDocument(docId, { yaml_content: content }),
    onSuccess: () => {
      setSaving(false);
      setPdfTs(Date.now());
      qc.invalidateQueries({ queryKey: ["documents"] });
    },
    onSettled: () => setSaving(false),
  });

  const triggerSave = useCallback(
    (content: string) => {
      setSaving(true);
      saveMutation.mutate(content);
    },
    [saveMutation],
  );

  const handleChange = useCallback(
    (content: string) => {
      setYaml(content);
      pendingYamlRef.current = content;
      if (saveTimerRef.current) clearTimeout(saveTimerRef.current);
      saveTimerRef.current = setTimeout(() => {
        if (pendingYamlRef.current !== null) {
          triggerSave(pendingYamlRef.current);
          pendingYamlRef.current = null;
        }
      }, AUTOSAVE_MS);
    },
    [triggerSave],
  );

  const handleSaveNow = useCallback(() => {
    if (saveTimerRef.current) clearTimeout(saveTimerRef.current);
    triggerSave(yaml);
    pendingYamlRef.current = null;
  }, [yaml, triggerSave]);

  // Keyboard shortcut: Ctrl+\ toggles pane mode.
  useEffect(() => {
    const handler = (e: KeyboardEvent) => {
      if (e.key === "\\" && (e.ctrlKey || e.metaKey)) {
        e.preventDefault();
        setPaneMode((m) =>
          m === "split" ? "pdf" : m === "pdf" ? "editor" : "split",
        );
      }
    };
    window.addEventListener("keydown", handler);
    return () => window.removeEventListener("keydown", handler);
  }, []);

  const pdfSrc = `${documentPdfUrl(docId)}?t=${pdfTs}`;

  const showEditor = paneMode === "split" || paneMode === "editor";
  const showPdf = paneMode === "split" || paneMode === "pdf";

  if (isLoading) {
    return (
      <DocLayout>
        <div className="flex items-center justify-center h-full text-base-content/40 font-libertinus-sans">
          Loading…
        </div>
      </DocLayout>
    );
  }

  if (!doc) {
    return (
      <DocLayout>
        <div className="flex items-center justify-center h-full text-base-content/40 font-libertinus-sans">
          Document not found.
        </div>
      </DocLayout>
    );
  }

  return (
    <DocLayout
      actions={
        <div className="flex items-center gap-3">
          <span className="text-sm text-base-content/40 font-libertinus-sans">
            {saving ? "Saving…" : "Saved"}
          </span>
          <button
            type="button"
            onClick={() => navigate("/documents")}
            className="text-sm font-libertinus-sans text-base-content/50 hover:text-base-content"
          >
            ← Docs
          </button>
          <button
            type="button"
            onClick={() =>
              setPaneMode((m) =>
                m === "split" ? "pdf" : m === "pdf" ? "editor" : "split",
              )
            }
            className="text-xs font-libertinus-mono px-2 py-0.5 rounded border border-base-300 text-base-content/50 hover:text-base-content"
            title="Toggle pane (Ctrl+\)"
          >
            {paneMode === "split" ? "⊡" : paneMode === "editor" ? "▷" : "◧"}
          </button>
        </div>
      }
      title={doc.title}
    >
      <div
        className={`h-full grid ${
          paneMode === "split"
            ? "grid-cols-[1fr_min(850px,45vw)]"
            : "grid-cols-1"
        }`}
      >
        {showEditor && (
          <div
            className={`h-full overflow-hidden ${showPdf ? "border-r border-base-300" : ""}`}
          >
            <YamlEditor
              value={yaml}
              onChange={handleChange}
              onSave={handleSaveNow}
            />
          </div>
        )}
        {showPdf && (
          <iframe
            src={pdfSrc}
            className="h-full w-full border-0"
            title="PDF preview"
          />
        )}
      </div>
    </DocLayout>
  );
}
