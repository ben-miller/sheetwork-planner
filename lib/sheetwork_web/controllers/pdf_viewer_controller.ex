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
        #pages { display: flex; flex-direction: column; align-items: center; padding: 0 8px 24px; gap: 8px; }
        canvas { display: block; box-shadow: 0 1px 4px rgba(0,0,0,0.2); background: white; }
        #status { color: #888; font-family: sans-serif; font-size: 13px; padding: 1rem; text-align: center; }
        #status.error { color: #c00; font-family: monospace; }
        #print-btn { position: fixed; top: 4px; width: 28px; height: 28px; display: flex; align-items: center; justify-content: center; background: none; border: none; cursor: pointer; color: rgba(0,0,0,0.3); }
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
        const printBtn = document.getElementById('print-btn');

        function positionPrintBtn() {
          const canvas = pages.querySelector('canvas');
          if (!canvas) return;
          const canvasW = parseInt(canvas.style.width, 10);
          const viewportW = document.documentElement.clientWidth;
          const canvasRight = (viewportW + canvasW) / 2;
          printBtn.style.left = `${canvasRight - 32}px`;
        }

        printBtn.addEventListener('click', () => {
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

            async function renderAll() {
              pages.innerHTML = '';
              const dpr = devicePixelRatio || 1;
              // Fit each page within the current viewport (page-fit).
              // #pages padding: 8px left + 8px right = 16px; 24px bottom.
              const availW = document.documentElement.clientWidth - 16;
              const availH = document.documentElement.clientHeight - 24;
              for (let n = 1; n <= pdf.numPages; n++) {
                const page = await pdf.getPage(n);
                const vp1 = page.getViewport({ scale: 1 });
                const cssScale = Math.min(availW / vp1.width, availH / vp1.height);
                const vp = page.getViewport({ scale: cssScale * dpr });
                const canvas = document.createElement('canvas');
                canvas.width = vp.width;
                canvas.height = vp.height;
                canvas.style.width = `${Math.round(cssScale * vp1.width)}px`;
                canvas.style.height = `${Math.round(cssScale * vp1.height)}px`;
                pages.appendChild(canvas);
                await page.render({ canvasContext: canvas.getContext('2d'), viewport: vp }).promise;
              }
            }

            await renderAll();
            positionPrintBtn();

            // Re-render when the iframe is resized (e.g. window resize, pane toggle).
            let resizeTimer;
            new ResizeObserver(() => {
              clearTimeout(resizeTimer);
              resizeTimer = setTimeout(async () => { await renderAll(); positionPrintBtn(); }, 150);
            }).observe(document.documentElement);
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
