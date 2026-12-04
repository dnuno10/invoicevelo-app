// =============================================================================
// Cotimax · Edge Function aislada para generar PDFs de cotizaciones
// -----------------------------------------------------------------------------
// La llama SOLO la función cotimax-mcp (secreto interno = llave de servicio).
// Está separada para que un PDF pesado nunca afecte a las demás operaciones.
//
// Despliegue:
//   supabase functions deploy cotimax-pdf --project-ref <ref> --no-verify-jwt --use-api
// =============================================================================

// deno-lint-ignore-file no-explicit-any
import { decode, Image } from "https://deno.land/x/imagescript@1.3.0/mod.ts";
import { generateQuotePdf } from "../_shared/pdf/pipeline.ts";
import {
  rpc,
  safeEqual,
  SERVICE_KEY,
  storageDownload,
  storageSignedUrl,
  storageUpload,
} from "../_shared/supabase.ts";

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ ok: false, error: "Usa POST." }, 405);
  if (!safeEqual(req.headers.get("x-cotimax-internal") ?? "", SERVICE_KEY)) {
    return json({ ok: false, error: "No autorizado." }, 401);
  }

  let body: any;
  try {
    body = await req.json();
  } catch {
    return json({ ok: false, error: "JSON inválido." }, 400);
  }
  const apiKey = String(body?.api_key ?? "");
  const cotizacionId = String(body?.cotizacion_id ?? "");
  if (!apiKey || !cotizacionId) return json({ ok: false, error: "Faltan api_key o cotizacion_id." }, 400);

  try {
    const result = await generateQuotePdf({
      call: async (operacion, params = {}) => {
        const res = await rpc("api_execute", { p_api_key: apiKey, p_operacion: operacion, p_params: params });
        // Error de negocio (no existe, sin permiso...): no tiene caso reintentar.
        if (!res?.ok) throw Object.assign(new Error(res?.error ?? `Error en ${operacion}.`), { expected: true });
        return res.data;
      },
      exists: async (path) => (await storageSignedUrl(path, 60, "x.pdf")) !== null,
      download: storageDownload,
      upload: storageUpload,
      imageLib: { decode: decode as any, Image: Image as any },
      log: (m) => console.warn(`[cotimax-pdf] ${m}`),
      splitAfterImagePrep: true,
    }, cotizacionId);
    return json({ ok: true, ...result });
  } catch (error) {
    const expected = (error as any)?.expected === true;
    if (!expected) console.error("[cotimax-pdf]", error);
    return json({ ok: false, error: (error as Error).message ?? String(error) }, expected ? 422 : 500);
  }
});
