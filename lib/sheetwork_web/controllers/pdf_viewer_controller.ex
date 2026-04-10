defmodule SheetworkWeb.PdfViewerController do
  use SheetworkWeb, :controller

  @pdfjs_version "4.9.155"

  def show(conn, _params) do
    conn
    |> put_resp_content_type("text/html")
    |> send_resp(200, viewer_html())
  end

  defp viewer_html do
    base = "https://cdn.jsdelivr.net/npm/pdfjs-dist@#{@pdfjs_version}/build"

    """
    <!DOCTYPE html>
    <html>
    <head>
      <meta charset="UTF-8">
      <style>
        * { margin: 0; padding: 0; box-sizing: border-box; }
        html, body { width: 100%; height: 100%; }
        body { overflow-y: auto; }
        #pages { display: flex; flex-direction: column; align-items: stretch; padding: 0 8px 8px; gap: 8px; }
        canvas { display: block; width: 100%; box-shadow: 0 1px 4px rgba(0,0,0,0.2); background: white; }
        #status { color: #888; font-family: sans-serif; font-size: 13px; padding: 1rem; text-align: center; }
        #status.error { color: #c00; font-family: monospace; }
        #print-btn { position: fixed; top: 4px; right: 12px; width: 28px; height: 28px; display: flex; align-items: center; justify-content: center; background: none; border: none; cursor: pointer; color: rgba(0,0,0,0.3); }
        #print-btn:hover { color: rgba(0,0,0,0.7); }
        #print-frames { display: none; }
        @media print {
          body > *:not(#print-frames) { display: none !important; }
          #print-frames { display: block; }
          #print-frames img { width: 100%; display: block; page-break-after: always; }
        }
      </style>
    </head>
    <body>
      <div id="status">Loading…</div>
      <div id="pages"></div>
      <div id="print-frames"></div>
      <button id="print-btn" type="button" title="Print">
        <svg xmlns="http://www.w3.org/2000/svg" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">
          <path d="M6 18H4a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2h-2"/>
          <path d="M6 9V3a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v6"/>
          <rect x="6" y="14" width="12" height="8" rx="1"/>
        </svg>
      </button>
      <script type="module">
        const base = #{inspect(base)};
        const { getDocument, GlobalWorkerOptions } = await import(`${base}/pdf.min.mjs`);
        GlobalWorkerOptions.workerSrc = `${base}/pdf.worker.min.mjs`;

        const status = document.getElementById('status');
        const pages = document.getElementById('pages');
        const params = new URLSearchParams(location.search);
        const file = params.get('file');
        const bg = params.get('bg');
        if (bg) document.body.style.background = bg;

        const printFrames = document.getElementById('print-frames');
        document.getElementById('print-btn').addEventListener('click', () => {
          printFrames.innerHTML = '';
          for (const c of pages.querySelectorAll('canvas')) {
            const img = document.createElement('img');
            img.src = c.toDataURL();
            printFrames.appendChild(img);
          }
          window.print();
          printFrames.innerHTML = '';
        });

        if (!file) {
          status.className = 'error';
          status.textContent = 'No file specified.';
        } else {
          try {
            const pdf = await getDocument(file).promise;
            status.remove();
            const dpr = devicePixelRatio || 1;
            for (let n = 1; n <= pdf.numPages; n++) {
              const page = await pdf.getPage(n);
              const vp = page.getViewport({ scale: dpr });
              const canvas = document.createElement('canvas');
              canvas.width = vp.width;
              canvas.height = vp.height;
              pages.appendChild(canvas);
              await page.render({ canvasContext: canvas.getContext('2d'), viewport: vp }).promise;
            }
          } catch (e) {
            status.className = 'error';
            status.textContent = `Error: ${e.message}`;
          }
        }
      </script>
    </body>
    </html>
    """
  end
end
