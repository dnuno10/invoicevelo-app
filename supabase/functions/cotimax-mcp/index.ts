// =============================================================================
// Cotimax MCP · Entrada de la Supabase Edge Function
// -----------------------------------------------------------------------------
// URL una vez desplegada:
//   https://<PROJECT_REF>.supabase.co/functions/v1/cotimax-mcp
//
// Despliegue (la autenticación la hace la API key de Cotimax, no el JWT de
// Supabase, por eso se desactiva verify_jwt). Despliega también cotimax-pdf:
//   supabase functions deploy cotimax-mcp --no-verify-jwt --use-api
//   supabase functions deploy cotimax-pdf --no-verify-jwt --use-api
//
// Variables de entorno: SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY las inyecta
// Supabase automáticamente. Si tu proyecto usa las nuevas "secret keys",
// define COTIMAX_SERVICE_KEY con: supabase secrets set COTIMAX_SERVICE_KEY=sb_secret_...
// =============================================================================

// deno-lint-ignore-file no-explicit-any
import {
  isTransientStatus,
  rpc,
  SERVICE_KEY,
  storageSignedUrl,
  SUPABASE_URL,
  TransientError,
  withRetry,
} from "../_shared/supabase.ts";
import { createHandler } from "./server.ts";

/** Pide el PDF a la función aislada cotimax-pdf (con reintentos). */
async function generatePdf(apiKey: string, cotizacionId: string) {
  // Si la primera llamada solo preparó imágenes (preparando), se vuelve a pedir:
  // cada paso corre en su propia invocación, con su propio presupuesto de CPU.
  for (let paso = 0; paso < 4; paso++) {
    const result = await callPdfFunction(apiKey, cotizacionId);
    if (!result.preparando) return result;
  }
  throw new Error("No se pudo preparar el PDF. Intenta de nuevo en unos segundos.");
}

async function callPdfFunction(apiKey: string, cotizacionId: string): Promise<any> {
  return await withRetry(async () => {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), 90_000);
    try {
      const res = await fetch(`${SUPABASE_URL}/functions/v1/cotimax-pdf`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "x-cotimax-internal": SERVICE_KEY },
        body: JSON.stringify({ api_key: apiKey, cotizacion_id: cotizacionId }),
        signal: controller.signal,
      });
      const body = await res.json().catch(() => null);
      if (res.ok && body?.ok) return body;
      const message = body?.error ?? `cotimax-pdf respondió ${res.status}`;
      // 546 (recursos), 5xx y reinicios: reintentar. Errores de negocio (422): no.
      throw isTransientStatus(res.status) ? new TransientError(message) : new Error(message);
    } finally {
      clearTimeout(timer);
    }
  }, 3, 700);
}

Deno.serve(createHandler(rpc, { generatePdf, signedUrl: storageSignedUrl }));
