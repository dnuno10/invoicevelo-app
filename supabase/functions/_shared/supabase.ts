// =============================================================================
// Cotimax · Acceso a Supabase desde Edge Functions (PostgREST + Storage)
// -----------------------------------------------------------------------------
// Sin dependencias externas. Todas las llamadas se reintentan ante fallas
// pasajeras (red, 5xx, reinicios). Las escrituras son seguras de reintentar
// porque api_execute recibe un p_request_id (idempotencia, migración 0055).
// =============================================================================

// deno-lint-ignore-file no-explicit-any
const env = (name: string): string | undefined => (globalThis as any).Deno?.env?.get(name);

export const SUPABASE_URL = env("SUPABASE_URL") ?? "";
export const SERVICE_KEY = env("COTIMAX_SERVICE_KEY") ?? env("SUPABASE_SERVICE_ROLE_KEY") ?? "";
export const PDF_BUCKET = "cotizaciones-pdf";

if (!SUPABASE_URL || !SERVICE_KEY) {
  console.error("[cotimax] Faltan SUPABASE_URL o la llave de servicio.");
}

export function serviceHeaders(extra: Record<string, string> = {}): Record<string, string> {
  const headers: Record<string, string> = { apikey: SERVICE_KEY, ...extra };
  // Las llaves legacy (JWT) también van en Authorization; las sb_secret_ no.
  if (SERVICE_KEY.startsWith("eyJ")) headers.Authorization = `Bearer ${SERVICE_KEY}`;
  return headers;
}

export class TransientError extends Error {}

const TRANSIENT_STATUS = new Set([408, 425, 429, 500, 502, 503, 504, 520, 521, 522, 523, 524, 546]);
export const isTransientStatus = (status: number) => TRANSIENT_STATUS.has(status);

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

/** Reintenta fn ante TransientError o fallas de red, con espera exponencial. */
export async function withRetry<T>(fn: () => Promise<T>, attempts = 4, baseMs = 250): Promise<T> {
  let lastError: unknown;
  for (let i = 0; i < attempts; i++) {
    try {
      return await fn();
    } catch (error) {
      lastError = error;
      const transient = error instanceof TransientError || error instanceof TypeError ||
        (error as any)?.name === "AbortError";
      if (!transient || i === attempts - 1) throw error;
      await sleep(baseMs * 2 ** i + Math.random() * 100);
    }
  }
  throw lastError;
}

async function fetchWithTimeout(url: string, init: RequestInit, timeoutMs: number) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    return await fetch(url, { ...init, signal: controller.signal });
  } finally {
    clearTimeout(timer);
  }
}

const encodePath = (path: string) => path.split("/").map(encodeURIComponent).join("/");

/** Llamada RPC a PostgREST con la llave de servicio. */
export function rpc(fn: string, params: Record<string, unknown>): Promise<any> {
  const body = JSON.stringify(params);
  return withRetry(async () => {
    const res = await fetchWithTimeout(`${SUPABASE_URL}/rest/v1/rpc/${fn}`, {
      method: "POST",
      headers: serviceHeaders({ "Content-Type": "application/json", Accept: "application/json" }),
      body,
    }, 30_000);
    const text = await res.text();
    if (!res.ok) {
      const message = `PostgREST ${res.status}: ${text.slice(0, 300)}`;
      throw isTransientStatus(res.status) ? new TransientError(message) : new Error(message);
    }
    return text ? JSON.parse(text) : null;
  });
}

/** Sube (o reemplaza) un archivo al bucket de PDFs. */
export function storageUpload(path: string, bytes: Uint8Array, contentType: string): Promise<void> {
  return withRetry(async () => {
    const res = await fetchWithTimeout(`${SUPABASE_URL}/storage/v1/object/${PDF_BUCKET}/${encodePath(path)}`, {
      method: "POST",
      headers: serviceHeaders({ "Content-Type": contentType, "x-upsert": "true" }),
      body: bytes,
    }, 30_000);
    if (!res.ok) {
      const message = `Storage ${res.status}: ${(await res.text()).slice(0, 300)}`;
      throw isTransientStatus(res.status) ? new TransientError(message) : new Error(message);
    }
  });
}

/** Descarga un archivo del bucket, o null si no existe. */
export function storageDownload(path: string): Promise<Uint8Array | null> {
  return withRetry(async () => {
    const res = await fetchWithTimeout(
      `${SUPABASE_URL}/storage/v1/object/authenticated/${PDF_BUCKET}/${encodePath(path)}`,
      { headers: serviceHeaders() },
      30_000,
    );
    if (res.ok) return new Uint8Array(await res.arrayBuffer());
    if (isTransientStatus(res.status)) throw new TransientError(`Storage ${res.status}`);
    return null; // 400/404: no existe
  });
}

/** URL firmada de descarga, o null si el archivo no existe. */
export function storageSignedUrl(path: string, expiresIn: number, downloadName: string): Promise<string | null> {
  return withRetry(async () => {
    const res = await fetchWithTimeout(`${SUPABASE_URL}/storage/v1/object/sign/${PDF_BUCKET}/${encodePath(path)}`, {
      method: "POST",
      headers: serviceHeaders({ "Content-Type": "application/json" }),
      body: JSON.stringify({ expiresIn }),
    }, 30_000);
    if (!res.ok) {
      if (isTransientStatus(res.status)) throw new TransientError(`Storage ${res.status}`);
      return null; // el archivo aún no existe
    }
    const body = await res.json();
    const signed = body?.signedURL ?? body?.signedUrl;
    if (!signed) return null;
    const sep = signed.includes("?") ? "&" : "?";
    return `${SUPABASE_URL}/storage/v1${signed}${sep}download=${encodeURIComponent(downloadName)}`;
  });
}

/** Comparación en tiempo constante (para el secreto interno entre funciones). */
export function safeEqual(a: string, b: string): boolean {
  if (!a || !b || a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}
