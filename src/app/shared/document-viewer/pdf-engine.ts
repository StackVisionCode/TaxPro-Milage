export type PdfJs = typeof import('pdfjs-dist');

let engine: Promise<PdfJs> | null = null;

const asset = (path: string) => new URL(`assets/pdfjs/${path}`, document.baseURI).toString();

/** pdf.js bajo demanda. La versión "legacy" funciona en teléfonos con un WebView atrasado. */
export function loadPdfEngine(): Promise<PdfJs> {
  // zone.js cambia `Promise` por una sin `try`, y pdf.js lo usa para hablar con su worker
  const holder = Promise as unknown as { try?: (fn: (...args: unknown[]) => unknown, ...args: unknown[]) => Promise<unknown> };
  holder.try ??= (fn, ...args) => new Promise((resolve) => resolve(fn(...args)));
  engine ??= (import('pdfjs-dist/legacy/build/pdf.mjs') as Promise<PdfJs>).then(
    (lib) => {
      lib.GlobalWorkerOptions.workerSrc = asset('pdf.worker.min.mjs');
      return lib;
    },
    (error) => {
      engine = null;
      throw error;
    },
  );
  return engine;
}

export const pdfAssets = () => ({
  standardFontDataUrl: asset('standard_fonts/'),
  cMapUrl: asset('cmaps/'),
  cMapPacked: true,
  wasmUrl: asset('wasm/'),
});
