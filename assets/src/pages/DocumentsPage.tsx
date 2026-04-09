import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useState } from "react";
import { Link } from "react-router-dom";
import { createDocument, deleteDocument, fetchDocuments } from "../api/documents";
import DocLayout from "../components/DocLayout";

function NewDocumentForm({ onDone }: { onDone: () => void }) {
  const qc = useQueryClient();
  const [title, setTitle] = useState("");
  const [slug, setSlug] = useState("");
  const [category, setCategory] = useState("");
  const [error, setError] = useState<string | null>(null);

  const create = useMutation({
    mutationFn: () =>
      createDocument({ title, slug, category: category || null, yaml_content: "" }),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: ["documents"] });
      onDone();
    },
    onError: () => setError("Failed to create document."),
  });

  return (
    <form
      className="flex flex-col gap-3 p-4 border border-base-300 rounded-lg bg-base-100"
      onSubmit={(e) => {
        e.preventDefault();
        setError(null);
        create.mutate();
      }}
    >
      <div className="text-sm font-libertinus-sans font-semibold text-base-content/60">
        New document
      </div>
      <input
        className="border border-base-300 rounded px-2 py-1 text-sm font-libertinus-sans outline-none focus:border-base-content/40 bg-base-100"
        placeholder="Title"
        value={title}
        onChange={(e) => {
          setTitle(e.target.value);
          if (!slug || slug === toSlug(title)) setSlug(toSlug(e.target.value));
        }}
        required
      />
      <input
        className="border border-base-300 rounded px-2 py-1 text-sm font-libertinus-mono outline-none focus:border-base-content/40 bg-base-100"
        placeholder="slug (e.g. roadmap-q2-2026)"
        value={slug}
        onChange={(e) => setSlug(e.target.value)}
        required
      />
      <input
        className="border border-base-300 rounded px-2 py-1 text-sm font-libertinus-sans outline-none focus:border-base-content/40 bg-base-100"
        placeholder="Category (optional)"
        value={category}
        onChange={(e) => setCategory(e.target.value)}
      />
      {error && <div className="text-xs text-error">{error}</div>}
      <div className="flex gap-2 justify-end">
        <button
          type="button"
          onClick={onDone}
          className="px-3 py-1 text-sm rounded border border-base-300 font-libertinus-sans hover:bg-base-200"
        >
          Cancel
        </button>
        <button
          type="submit"
          className="px-3 py-1 text-sm rounded bg-base-content text-base-100 font-libertinus-sans hover:opacity-80 disabled:opacity-40"
          disabled={create.isPending}
        >
          Create
        </button>
      </div>
    </form>
  );
}

function toSlug(s: string) {
  return s
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-|-$/g, "");
}

export default function DocumentsPage() {
  const qc = useQueryClient();
  const [showNewForm, setShowNewForm] = useState(false);

  const { data: docs = [], isLoading } = useQuery({
    queryKey: ["documents"],
    queryFn: fetchDocuments,
  });

  const del = useMutation({
    mutationFn: deleteDocument,
    onSuccess: () => qc.invalidateQueries({ queryKey: ["documents"] }),
  });

  // Group by category
  const grouped = docs.reduce<Record<string, typeof docs>>((acc, doc) => {
    const key = doc.category ?? "";
    if (!acc[key]) acc[key] = [];
    acc[key].push(doc);
    return acc;
  }, {});

  const categories = Object.keys(grouped).sort((a, b) => {
    if (a === "") return 1;
    if (b === "") return -1;
    return a.localeCompare(b);
  });

  return (
    <DocLayout>
      <div className="p-8 max-w-2xl mx-auto">
        <div className="flex items-center justify-between mb-6">
          <h1 className="text-2xl font-libertinus font-semibold">Documents</h1>
          <button
            type="button"
            onClick={() => setShowNewForm(true)}
            className="px-3 py-1 text-sm rounded bg-base-content text-base-100 font-libertinus-sans hover:opacity-80"
          >
            + New
          </button>
        </div>

        {showNewForm && (
          <div className="mb-6">
            <NewDocumentForm onDone={() => setShowNewForm(false)} />
          </div>
        )}

        {isLoading && (
          <div className="text-base-content/40 font-libertinus-sans text-sm">
            Loading…
          </div>
        )}

        {!isLoading && docs.length === 0 && !showNewForm && (
          <div className="text-base-content/40 font-libertinus-sans text-sm">
            No documents yet. Create one to get started.
          </div>
        )}

        {categories.map((cat) => (
          <div key={cat} className="mb-6">
            {cat && (
              <div className="text-xs font-libertinus-sans font-semibold text-base-content/40 uppercase tracking-wider mb-2">
                {cat}
              </div>
            )}
            <div className="flex flex-col gap-1">
              {grouped[cat].map((doc) => (
                <div
                  key={doc.id}
                  className="flex items-center justify-between px-3 py-2 rounded-lg hover:bg-base-200 group"
                >
                  <Link
                    to={`/documents/${doc.id}`}
                    className="font-libertinus text-base flex-1"
                  >
                    {doc.title}
                    <span className="ml-2 text-xs text-base-content/30 font-libertinus-mono">
                      {doc.slug}
                    </span>
                  </Link>
                  <button
                    type="button"
                    onClick={() => {
                      if (confirm(`Delete "${doc.title}"?`)) del.mutate(doc.id);
                    }}
                    className="opacity-0 group-hover:opacity-100 text-xs text-error hover:text-error/70 px-2"
                  >
                    Delete
                  </button>
                </div>
              ))}
            </div>
          </div>
        ))}
      </div>
    </DocLayout>
  );
}
