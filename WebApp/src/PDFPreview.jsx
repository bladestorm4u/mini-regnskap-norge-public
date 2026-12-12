import React, { useEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import {
  ZoomIn,
  ZoomOut,
  RotateCw,
  ExternalLink,
  Download,
  Maximize2,
  Minimize2,
  X,
} from "lucide-react";
import workerURL from "pdfjs-dist/legacy/build/pdf.worker.min.mjs?url";

// Render the actual exported PDF with zoom in / zoom out controls, fullscreen portal, and external viewing support.
export default function PDFPreview({
  url,
  language = "no",
  className = "",
  title = "",
  onOpenExternal,
}) {
  const container = useRef(null);
  const scrollWrapper = useRef(null);
  const [status, setStatus] = useState("loading");
  const [zoom, setZoom] = useState(1.0);
  // FIX3-K: view-only rotation (clockwise, 90° steps) for scans/photos
  // captured sideways. The stored file is never modified; the rotation
  // lives only in this viewer instance and resets for a new document.
  const [rotation, setRotation] = useState(0);
  const [isFullscreen, setIsFullscreen] = useState(false);
  const pdfDocRef = useRef(null);

  useEffect(() => {
    setRotation(0);
  }, [url]);

  const labels = {
    no: {
      loading: "Laster forhåndsvisning…",
      error: "Kunne ikke vise PDF-en. Du kan fortsatt laste ned filen.",
      page: "Side",
      zoomIn: "Zoom inn",
      zoomOut: "Zoom ut",
      rotate: "Roter",
      resetZoom: "Tilpass bredde",
      openExternal: "Åpne i nytt vindu",
      download: "Last ned",
      fullscreen: "Fullskjerm",
      exitFullscreen: "Lukk fullskjerm",
    },
    en: {
      loading: "Loading preview…",
      error: "Could not display the PDF. You can still download the file.",
      page: "Page",
      zoomIn: "Zoom in",
      zoomOut: "Zoom out",
      rotate: "Rotate",
      resetZoom: "Fit width",
      openExternal: "Open in new window",
      download: "Download",
      fullscreen: "Fullscreen",
      exitFullscreen: "Exit fullscreen",
    },
    vi: {
      loading: "Đang tải bản xem trước…",
      error: "Không hiển thị được PDF. Bạn vẫn có thể tải tệp xuống.",
      page: "Trang",
      zoomIn: "Phóng to",
      zoomOut: "Thu nhỏ",
      rotate: "Xoay",
      resetZoom: "Vừa chiều rộng",
      openExternal: "Mở trong cửa sổ mới",
      download: "Tải xuống",
      fullscreen: "Toàn màn hình",
      exitFullscreen: "Đóng toàn màn hình",
    },
  }[language] || {
    loading: "Laster…",
    error: "Feil",
    page: "Side",
    zoomIn: "Zoom +",
    zoomOut: "Zoom -",
    rotate: "Roter",
    resetZoom: "Tilpass bredde",
    openExternal: "Åpne",
    download: "Last ned",
    fullscreen: "Fullskjerm",
    exitFullscreen: "Lukk",
  };

  useEffect(() => {
    if (!isFullscreen) return undefined;
    const onKeyDown = (e) => {
      if (e.key === "Escape") setIsFullscreen(false);
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [isFullscreen]);

  useEffect(() => {
    let disposed = false,
      task,
      observer,
      renderTasks = [],
      frame,
      generation = 0,
      renderedWidth = 0;
    const element = container.current;
    const wrapper = scrollWrapper.current;
    if (!element || !url) return;
    setStatus("loading");

    const render = async () => {
      if (!pdfDocRef.current || !element) return;
      const pdf = pdfDocRef.current;
      const currentGeneration = ++generation;
      renderTasks.forEach((job) => job.cancel());
      renderTasks = [];
      const pages = document.createDocumentFragment();
      const wrapperWidth = wrapper?.clientWidth || element.clientWidth || 400;
      const defaultFitWidth = isFullscreen
        ? Math.min(1360, Math.max(520, wrapperWidth - 48))
        : Math.max(260, wrapperWidth - 12);
      const width = Math.round(defaultFitWidth * zoom);
      renderedWidth = wrapperWidth;

      for (let index = 1; index <= pdf.numPages; index++) {
        if (disposed || currentGeneration !== generation) return;
        const page = await pdf.getPage(index);
        if (disposed) return;
        // FIX3-K: the page's own rotation plus the user's view rotation;
        // the base viewport uses the same rotation so fit-width follows
        // the rotated page (width/height swap at 90°/270°).
        const totalRotation = (page.rotate + rotation) % 360;
        const base = page.getViewport({ scale: 1, rotation: totalRotation });
        const pixelRatio = Math.min(window.devicePixelRatio || 1, 2.5);
        const viewport = page.getViewport({
          scale: (width / base.width) * pixelRatio,
          rotation: totalRotation,
        });

        const canvas = document.createElement("canvas");
        canvas.width = Math.ceil(viewport.width);
        canvas.height = Math.ceil(viewport.height);
        canvas.style.width = `${width}px`;
        canvas.style.maxWidth = "none";
        canvas.style.height = "auto";
        canvas.style.display = "block";
        canvas.style.margin = "0 auto 16px auto";
        canvas.style.background = "#ffffff";
        canvas.style.boxShadow = "0 8px 24px rgba(0, 0, 0, 0.35)";
        canvas.style.borderRadius = "6px";
        canvas.setAttribute("role", "img");
        canvas.setAttribute(
          "aria-label",
          `${labels.page} ${index} / ${pdf.numPages}`
        );
        pages.append(canvas);

        const job = page.render({
          canvasContext: canvas.getContext("2d"),
          viewport,
        });
        renderTasks.push(job);
        try {
          await job.promise;
        } catch (error) {
          if (error.name !== "RenderingCancelledException") throw error;
          else return;
        }
      }
      if (!disposed && currentGeneration === generation) {
        element.replaceChildren(pages);
        setStatus("ready");
      }
    };

    (async () => {
      try {
        const pdfjs = await import("pdfjs-dist/legacy/build/pdf.mjs");
        if (disposed) return;
        pdfjs.GlobalWorkerOptions.workerSrc = workerURL;
        task = pdfjs.getDocument({ url });
        const pdf = await task.promise;
        if (disposed) return;
        pdfDocRef.current = pdf;
        await render();

        if (wrapper) {
          observer = new ResizeObserver(() => {
            if (Math.abs((wrapper.clientWidth || 0) - renderedWidth) < 4) return;
            cancelAnimationFrame(frame);
            frame = requestAnimationFrame(() =>
              render().catch(() => {
                if (!disposed) setStatus("error");
              })
            );
          });
          observer.observe(wrapper);
        }
      } catch (error) {
        console.error("PDF preview error:", error);
        if (!disposed) setStatus("error");
      }
    })();

    return () => {
      disposed = true;
      cancelAnimationFrame(frame);
      observer?.disconnect();
      renderTasks.forEach((job) => job.cancel());
      task?.destroy();
    };
  }, [url, zoom, isFullscreen, rotation]);

  const handleZoomIn = () =>
    setZoom((prev) => Math.min(3.0, Math.round((prev + 0.25) * 100) / 100));
  const handleZoomOut = () =>
    setZoom((prev) => Math.max(0.5, Math.round((prev - 0.25) * 100) / 100));
  const handleResetZoom = () => setZoom(1.0);

  const handleOpenExternal = () => {
    if (onOpenExternal) {
      onOpenExternal(url);
    } else {
      setIsFullscreen(true);
    }
  };

  const viewerBox = (
    <div
      className={`flex flex-col overflow-hidden ${
        isFullscreen
          ? "fixed inset-0 z-[9999] bg-[#0b111a]/95 backdrop-blur-md"
          : `rounded-xl border border-slate-200 bg-slate-50 ${className}`
      }`}
    >
      {/* Interactive Toolbar */}
      <div className="flex flex-wrap items-center justify-between gap-2 border-b border-slate-200 bg-surface px-3.5 py-2.5 shrink-0 select-none">
        <div className="flex items-center gap-1.5">
          {isFullscreen && title && (
            <span className="mr-3 max-w-[260px] truncate text-xs font-semibold text-slate-900">
              {title}
            </span>
          )}
          <button
            type="button"
            onClick={handleZoomOut}
            disabled={zoom <= 0.5}
            className="rounded-lg p-1.5 text-slate-600 hover:bg-slate-100 hover:text-slate-900 disabled:opacity-30 transition"
            title={labels.zoomOut}
          >
            <ZoomOut size={15} />
          </button>
          <span className="font-mono text-xs font-bold text-slate-800 min-w-12 text-center tabular-nums">
            {Math.round(zoom * 100)}%
          </span>
          <button
            type="button"
            onClick={handleZoomIn}
            disabled={zoom >= 3.0}
            className="rounded-lg p-1.5 text-slate-600 hover:bg-slate-100 hover:text-slate-900 disabled:opacity-30 transition"
            title={labels.zoomIn}
          >
            <ZoomIn size={15} />
          </button>
          <button
            type="button"
            onClick={handleResetZoom}
            className="rounded-lg border border-slate-200 bg-slate-100 px-2.5 py-1 text-[12px] font-medium text-slate-700 hover:text-slate-900 transition"
            title={labels.resetZoom}
          >
            {labels.resetZoom}
          </button>
          <button
            type="button"
            onClick={() => setRotation((r) => (r + 90) % 360)}
            className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-slate-100 px-2.5 py-1 text-[12px] font-medium text-slate-700 hover:text-slate-900 transition"
            title={labels.rotate}
            aria-label={labels.rotate}
          >
            <RotateCw size={13} />
            <span className="hidden sm:inline">{labels.rotate}</span>
          </button>
        </div>

        <div className="flex items-center gap-1.5">
          {onOpenExternal && (
            <button
              type="button"
              onClick={handleOpenExternal}
              className="inline-flex items-center gap-1.5 rounded-lg border border-blue-500/30 bg-blue-50 px-2.5 py-1 text-xs font-semibold text-blue-600 hover:bg-blue-100 transition"
              title={labels.openExternal}
            >
              <ExternalLink size={13} />
              <span className="hidden sm:inline">{labels.openExternal}</span>
            </button>
          )}

          <a
            href={url}
            download={
              title
                ? title.toLowerCase().endsWith(".pdf")
                  ? title
                  : `${title}.pdf`
                : "dokument.pdf"
            }
            className="rounded-lg p-1.5 text-slate-600 hover:bg-slate-100 hover:text-slate-900 transition"
            title={labels.download}
          >
            <Download size={15} />
          </a>

          <button
            type="button"
            onClick={() => setIsFullscreen((f) => !f)}
            className="inline-flex items-center gap-1 rounded-lg border border-slate-200 bg-slate-100 px-2.5 py-1 text-xs font-semibold text-slate-800 hover:text-slate-900 transition"
            title={isFullscreen ? labels.exitFullscreen : labels.fullscreen}
          >
            {isFullscreen ? (
              <>
                <Minimize2 size={14} />
                <span>{labels.exitFullscreen}</span>
              </>
            ) : (
              <Maximize2 size={14} />
            )}
          </button>
        </div>
      </div>

      {/* Scrollable Canvas Container */}
      <div
        ref={scrollWrapper}
        className={`relative flex-1 overflow-auto flex justify-center items-start min-h-[360px] ${
          isFullscreen ? "p-4" : "p-1.5"
        }`}
      >
        {status === "loading" && (
          <p
            role="status"
            className="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 rounded-lg bg-surface px-4 py-2.5 text-center text-xs leading-6 text-slate-600 shadow-md border border-slate-200"
          >
            {labels.loading}
          </p>
        )}
        {status === "error" && (
          <div className="text-center p-8 max-w-sm">
            <p className="text-sm text-slate-600">{labels.error}</p>
            {onOpenExternal && (
              <button
                type="button"
                onClick={handleOpenExternal}
                className="mt-3 inline-flex items-center gap-1.5 rounded-lg bg-blue-600 px-3 py-1.5 text-xs font-semibold text-white hover:bg-blue-700"
              >
                <ExternalLink size={13} />
                {labels.openExternal}
              </button>
            )}
          </div>
        )}
        <div ref={container} className="min-w-0" />
      </div>
    </div>
  );

  if (isFullscreen && typeof document !== "undefined") {
    return (
      <>
        <div
          className={`flex items-center justify-center rounded-xl border border-slate-200 bg-slate-50 text-xs text-slate-500 ${className}`}
        >
          <span>Viser i fullskjerm…</span>
        </div>
        {createPortal(viewerBox, document.body)}
      </>
    );
  }

  return viewerBox;
}
