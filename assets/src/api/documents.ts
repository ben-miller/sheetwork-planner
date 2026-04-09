const BASE = "/api";

export interface DocumentMeta {
  id: number;
  slug: string;
  title: string;
  category: string | null;
  updated_at: string;
}

export interface DocumentFull extends DocumentMeta {
  yaml_content: string;
}

export async function fetchDocuments(): Promise<DocumentMeta[]> {
  const res = await fetch(`${BASE}/documents`);
  const data = (await res.json()) as { documents: DocumentMeta[] };
  return data.documents;
}

export async function fetchDocument(id: number): Promise<DocumentFull> {
  const res = await fetch(`${BASE}/documents/${id}`);
  const data = (await res.json()) as { document: DocumentFull };
  return data.document;
}

export async function createDocument(
  params: Pick<DocumentFull, "slug" | "title" | "category" | "yaml_content">,
): Promise<DocumentFull> {
  const res = await fetch(`${BASE}/documents`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ document: params }),
  });
  const data = (await res.json()) as { document: DocumentFull };
  return data.document;
}

export async function updateDocument(
  id: number,
  params: Partial<Pick<DocumentFull, "slug" | "title" | "category" | "yaml_content">>,
): Promise<DocumentFull> {
  const res = await fetch(`${BASE}/documents/${id}`, {
    method: "PUT",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ document: params }),
  });
  const data = (await res.json()) as { document: DocumentFull };
  return data.document;
}

export async function deleteDocument(id: number): Promise<void> {
  await fetch(`${BASE}/documents/${id}`, { method: "DELETE" });
}

export function documentPdfUrl(id: number): string {
  return `${BASE}/documents/${id}/pdf`;
}
