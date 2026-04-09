import type { ReactNode } from "react";
import { Link, useLocation } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { fetchAppSettings } from "../api/config";

interface Props {
  children: ReactNode;
  actions?: ReactNode;
  title?: string;
}

export default function DocLayout({ children, actions, title }: Props) {
  const location = useLocation();

  const { data: appSettings = {} } = useQuery({
    queryKey: ["app-settings"],
    queryFn: fetchAppSettings,
  });

  const showDocumentsTab = appSettings["show_documents_tab"] === "true";

  return (
    <div className="h-screen flex flex-col">
      <header className="border-b border-base-300 bg-base-200 px-4 py-2 flex items-center shrink-0">
        <span className="text-2xl font-libertinus-sans">
          <span className="text-base-content font-bold">Sheetwork</span>
          <span className="text-base-content/30 mx-1.5">|</span>
          <span className="text-base-content/50">{title ?? "Documents"}</span>
        </span>

        <nav className="flex gap-1 ml-auto items-center">
          {actions && (
            <div className="flex items-center gap-2 mr-3">{actions}</div>
          )}
          <Link
            to="/"
            className="inline-flex items-center px-3 py-1.5 text-lg rounded font-medium font-libertinus-sans transition-colors text-base-content/50 hover:text-base-content"
          >
            Weekly
          </Link>
          {showDocumentsTab && (
            <Link
              to="/documents"
              className={`inline-flex items-center px-3 py-1.5 text-lg rounded font-medium font-libertinus-sans transition-colors ${
                location.pathname.startsWith("/documents")
                  ? "bg-base-content/10 text-base-content"
                  : "text-base-content/50 hover:text-base-content"
              }`}
            >
              Documents
            </Link>
          )}
        </nav>
      </header>
      <main className="flex-1 min-h-0 overflow-hidden">{children}</main>
    </div>
  );
}
