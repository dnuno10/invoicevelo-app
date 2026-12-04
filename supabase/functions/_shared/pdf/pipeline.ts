// =============================================================================
// Cotimax · Flujo completo del PDF de una cotización
// -----------------------------------------------------------------------------
// 1. Datos de la cotización (sin el logo en base64).
// 2. Si el PDF de esta versión ya existe en Storage → se reutiliza.
// 3. Imágenes (logo + fotos de producto): se reducen UNA vez al tamaño que se
//    imprime y se guardan en Storage. Así el costo de CPU no depende de qué tan
//    grande sea la imagen original (un logo de 5000 px tumbaba la función).
// 4. Render con el motor de diseño de la app y subida a Storage.
// Las dependencias se inyectan para poder probarlo fuera de Supabase.
// =============================================================================

// deno-lint-ignore-file no-explicit-any
import { decodeDataUrl, download, fontsFor, renderQuotePdf } from "./render.ts";

/** Súbelo si cambia la forma de generar el PDF (invalida PDFs ya guardados). */
export const PDF_RENDER_VERSION = 3;
/** Súbelo si cambia la optimización de imágenes (invalida imágenes en caché). */
const IMAGE_CACHE_VERSION = 1;
/** Lado mayor máximo: logo ≈ 300 dpi a su tamaño impreso; miniaturas (22 pt) sobradas. */
export const LOGO_MAX_SIDE = 800;
export const THUMB_MAX_SIDE = 240;
const MAX_SOURCE_BYTES = 25 * 1024 * 1024;
const MAX_PRODUCT_IMAGES = 60;

/** Subconjunto de imagescript que se usa (ver normalizeImage). */
export interface ImageLib {
  decode(bytes: Uint8Array): Promise<any>;
  Image: { RESIZE_AUTO: number };
}

export interface PdfPipelineDeps {
  /** api_execute con la API key del usuario (respeta empresa y permisos). */
  call: (operacion: string, params?: Record<string, unknown>) => Promise<any>;
  exists: (path: string) => Promise<boolean>;
  download: (path: string) => Promise<Uint8Array | null>;
  upload: (path: string, bytes: Uint8Array, contentType: string) => Promise<void>;
  imageLib: ImageLib;
  log?: (message: string) => void;
  /**
   * Si se optimizó alguna imagen en esta llamada, no renderizar todavía:
   * devolver { preparando: true } para que el PDF se genere en otra invocación
   * (con su propio presupuesto de CPU) usando las imágenes ya en caché.
   */
  splitAfterImagePrep?: boolean;
}

export interface PdfResult {
  path: string;
  generado: boolean;
  /** true = se prepararon imágenes; volver a llamar para obtener el PDF. */
  preparando?: boolean;
  bytes: number;
  folio: string;
  total: number;
  estatus: string;
}

const safeName = (v: unknown) =>
  String(v ?? "").trim().replace(/[^A-Za-z0-9._-]+/g, "_").replace(/^_+|_+$/g, "") || "cotizacion";

const isJpeg = (b: Uint8Array) => b.length > 3 && b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff;

async function sha256Hex(text: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/**
 * Reduce la imagen a maxSide (lado mayor) y la re-codifica: JPEG si es opaca
 * (el motor la incrusta sin decodificar) o PNG si tiene transparencia.
 * Devuelve null si no es una imagen legible: mejor sin imagen que sin PDF.
 */
export async function normalizeImage(lib: ImageLib, source: Uint8Array, maxSide: number): Promise<Uint8Array | null> {
  if (!source || source.byteLength === 0 || source.byteLength > MAX_SOURCE_BYTES) return null;
  try {
    let img: any = await lib.decode(source);
    if (img && typeof img.resize !== "function" && img[0]) img = img[0]; // GIF animado: 1er cuadro
    if (!img || typeof img.resize !== "function" || !img.width || !img.height) return null;
    if (Math.max(img.width, img.height) > maxSide) {
      if (img.width >= img.height) img.resize(maxSide, lib.Image.RESIZE_AUTO);
      else img.resize(lib.Image.RESIZE_AUTO, maxSide);
    }
    const bitmap: Uint8ClampedArray = img.bitmap;
    let opaque = true;
    for (let i = 3; i < bitmap.length; i += 4) {
      if (bitmap[i] !== 255) { opaque = false; break; }
    }
    return opaque ? await img.encodeJPEG(90) : await img.encode(1);
  } catch {
    return null;
  }
}

/** Imagen optimizada desde caché, o la produce y la guarda. */
async function cachedImage(
  deps: PdfPipelineDeps,
  cacheKey: string,
  maxSide: number,
  loadSource: () => Promise<Uint8Array | null>,
  onFresh: () => void,
): Promise<Uint8Array | null> {
  try {
    const cached = await deps.download(cacheKey);
    if (cached && cached.byteLength > 0) return cached;
  } catch { /* sin caché: se produce */ }
  onFresh();

  const source = await loadSource();
  if (!source) return null;
  const optimized = await normalizeImage(deps.imageLib, source, maxSide);
  if (!optimized) {
    deps.log?.(`Imagen omitida (no legible): ${cacheKey}`);
    return null;
  }
  try {
    await deps.upload(cacheKey, optimized, isJpeg(optimized) ? "image/jpeg" : "image/png");
  } catch (e) {
    deps.log?.(`No se pudo guardar la imagen en caché: ${(e as Error).message}`);
  }
  return optimized;
}

export async function generateQuotePdf(deps: PdfPipelineDeps, cotizacionId: string): Promise<PdfResult> {
  const data = await deps.call("api_pdf_cotizacion_datos", { p_id: cotizacionId });
  const cot = data?.cotizacion ?? {};
  const empresa = data?.empresa ?? {};
  const version = Date.parse(String(cot.updated_at ?? "")) || 0;
  const path = `${cot.empresa_id}/${cot.id}/v${PDF_RENDER_VERSION}/${safeName(cot.folio)}-${version}.pdf`;
  const base = { path, folio: String(cot.folio ?? ""), total: Number(cot.total ?? 0), estatus: String(cot.estatus ?? "") };

  if (version && await deps.exists(path)) return { ...base, generado: false, bytes: 0 };

  const images: Record<string, Uint8Array> = {};
  let fresh = 0;
  const markFresh = () => { fresh++; };
  const assets = `_assets/${cot.empresa_id}/v${IMAGE_CACHE_VERSION}`;

  // Logo (guardado en la base como data URL; se pide solo si no está en caché).
  const logoHash = String(empresa.logo_hash ?? "");
  const logoKey = logoHash ? `logo:${logoHash}` : "";
  if (logoHash) {
    const bytes = await cachedImage(deps, `${assets}/logo-${logoHash}-${LOGO_MAX_SIDE}.img`, LOGO_MAX_SIDE, async () => {
      const raw = String((await deps.call("api_pdf_logo")) ?? "").trim();
      if (/^data:/i.test(raw)) return decodeDataUrl(raw);
      if (/^https?:\/\//i.test(raw)) return await download(raw, 10_000, MAX_SOURCE_BYTES);
      return null;
    }, markFresh);
    if (bytes) images[logoKey] = bytes;
  }
  empresa.logo_url = images[logoKey] ? logoKey : "";

  // Fotos de producto (URL pública de Storage o data URL).
  const detalles: any[] = Array.isArray(data?.detalles) ? data.detalles : [];
  const urls = [...new Set(detalles.map((d) => String(d?.producto_imagen_url ?? "").trim()).filter(Boolean))]
    .slice(0, MAX_PRODUCT_IMAGES);
  const keyByUrl = new Map<string, string>();
  await Promise.all(urls.map(async (url) => {
    const hash = (await sha256Hex(url)).slice(0, 40);
    const key = `img:${hash}`;
    const bytes = await cachedImage(deps, `${assets}/img-${hash}-${THUMB_MAX_SIDE}.img`, THUMB_MAX_SIDE, async () => {
      if (/^data:/i.test(url)) return decodeDataUrl(url);
      if (/^https?:\/\//i.test(url)) return await download(url, 10_000, MAX_SOURCE_BYTES);
      return null;
    }, markFresh);
    if (bytes) {
      images[key] = bytes;
      keyByUrl.set(url, key);
    }
  }));
  for (const d of detalles) {
    const url = String(d?.producto_imagen_url ?? "").trim();
    d.producto_imagen_url = keyByUrl.get(url) ?? "";
  }

  if (fresh > 0 && deps.splitAfterImagePrep) {
    return { ...base, generado: false, preparando: true, bytes: 0 };
  }

  const diseno = empresa.diseno_quote ?? {};
  const fonts = await fontsFor(String(diseno.fuente_primaria ?? diseno.quote_primary_font ?? "Arimo"));
  const pdf = await renderQuotePdf(data, images, fonts);
  await deps.upload(path, pdf, "application/pdf");
  return { ...base, generado: true, bytes: pdf.byteLength };
}
