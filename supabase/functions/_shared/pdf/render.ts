// =============================================================================
// Cotimax · Render del PDF con el motor de diseño de la app
// -----------------------------------------------------------------------------
// cotimax_pdf.js = QuotePdfEngine (Dart) compilado con tool/pdf/build_pdf_js.sh.
// Aquí solo se consiguen las fuentes; las imágenes llegan ya optimizadas
// (ver pipeline.ts) para que el costo de CPU quede acotado.
// =============================================================================

// deno-lint-ignore-file no-explicit-any

// Importación estática: el empaquetador de Supabase siempre incluye el motor.
// Al cargarse registra globalThis.cotimaxRenderQuotePdf.
import "./cotimax_pdf.js";

type FontSet = { regular: Uint8Array; bold: Uint8Array; italic: Uint8Array; boldItalic: Uint8Array };

// Mismas URLs que PdfGoogleFonts (paquete printing 5.14.3) usa en la app.
const G = "https://fonts.gstatic.com/s/";
const FONT_URLS: Record<string, Record<keyof FontSet, string>> = {
  arimo: {
    regular: `${G}arimo/v29/P5sfzZCDf9_T_3cV7NCUECyoxNk37cxsBxDAVQI4aA.ttf`,
    bold: `${G}arimo/v29/P5sfzZCDf9_T_3cV7NCUECyoxNk3CstsBxDAVQI4aA.ttf`,
    italic: `${G}arimo/v29/P5sdzZCDf9_T_10c3i9MeUcyat4iJY-ERBrEdwcoaKww.ttf`,
    boldItalic: `${G}arimo/v29/P5sdzZCDf9_T_10c3i9MeUcyat4iJY9jQxrEdwcoaKww.ttf`,
  },
  montserrat: {
    regular: `${G}montserrat/v26/JTUHjIg1_i6t8kCHKm4532VJOt5-QNFgpCtr6Ew-Y3tcoqK5.ttf`,
    bold: `${G}montserrat/v26/JTUHjIg1_i6t8kCHKm4532VJOt5-QNFgpCuM70w-Y3tcoqK5.ttf`,
    italic: `${G}montserrat/v26/JTUFjIg1_i6t8kCHKm459Wx7xQYXK0vOoz6jq6R9aX9-p7K5ILg.ttf`,
    boldItalic: `${G}montserrat/v26/JTUFjIg1_i6t8kCHKm459Wx7xQYXK0vOoz6jq0N6aX9-p7K5ILg.ttf`,
  },
  lora: {
    regular: `${G}lora/v35/0QI6MX1D_JOuGQbT0gvTJPa787weuyJGmKxemMeZ.ttf`,
    bold: `${G}lora/v35/0QI6MX1D_JOuGQbT0gvTJPa787z5vCJGmKxemMeZ.ttf`,
    italic: `${G}lora/v35/0QI8MX1D_JOuMw_hLdO6T2wV9KnW-MoFkqh8ndeZzZ0.ttf`,
    boldItalic: `${G}lora/v35/0QI8MX1D_JOuMw_hLdO6T2wV9KnW-C0Ckqh8ndeZzZ0.ttf`,
  },
  poppins: {
    regular: `${G}poppins/v21/pxiEyp8kv8JHgFVrFJDUc1NECPY.ttf`,
    bold: `${G}poppins/v21/pxiByp8kv8JHgFVrLCz7V1tvFP-KUEg.ttf`,
    italic: `${G}poppins/v21/pxiGyp8kv8JHgFVrJJLed3FBGPaTSQ.ttf`,
    boldItalic: `${G}poppins/v21/pxiDyp8kv8JHgFVrJJLmy15lEN2PQEhcqw.ttf`,
  },
  "playfair display": {
    regular: `${G}playfairdisplay/v37/nuFvD-vYSZviVYUb_rj3ij__anPXJzDwcbmjWBN2PKdFvUDQZNLo_U2r.ttf`,
    bold: `${G}playfairdisplay/v37/nuFvD-vYSZviVYUb_rj3ij__anPXJzDwcbmjWBN2PKeiukDQZNLo_U2r.ttf`,
    italic: `${G}playfairdisplay/v37/nuFRD-vYSZviVYUb_rj3ij__anPXDTnCjmHKM4nYO7KN_qiTbtbK-F2rA0s.ttf`,
    boldItalic: `${G}playfairdisplay/v37/nuFRD-vYSZviVYUb_rj3ij__anPXDTnCjmHKM4nYO7KN_k-UbtbK-F2rA0s.ttf`,
  },
  merriweather: {
    regular: `${G}merriweather/v30/u-440qyriQwlOrhSvowK_l5OeyxNV-bnrw.ttf`,
    bold: `${G}merriweather/v30/u-4n0qyriQwlOrhSvowK_l52xwNpX837pvjxPA.ttf`,
    italic: `${G}merriweather/v30/u-4m0qyriQwlOrhSvowK_l5-eSZJdeP3r-Ho.ttf`,
    boldItalic: `${G}merriweather/v30/u-4l0qyriQwlOrhSvowK_l5-eR71Wsf_hP3hPGWH.ttf`,
  },
  "open sans": {
    regular: `${G}opensans/v40/memSYaGs126MiZpBA-UvWbX2vVnXBbObj2OVZyOOSr4dVJWUgsjZ0C4nY1M2xLER.ttf`,
    bold: `${G}opensans/v40/memSYaGs126MiZpBA-UvWbX2vVnXBbObj2OVZyOOSr4dVJWUgsg-1y4nY1M2xLER.ttf`,
    italic: `${G}opensans/v40/memQYaGs126MiZpBA-UFUIcVXSCEkx2cmqvXlWq8tWZ0Pw86hd0Rk8ZkaVcUwaERZjA.ttf`,
    boldItalic: `${G}opensans/v40/memQYaGs126MiZpBA-UFUIcVXSCEkx2cmqvXlWq8tWZ0Pw86hd0RkyFjaVcUwaERZjA.ttf`,
  },
};

/** Descarga con tiempo límite y reintentos. */
export async function download(url: string, timeoutMs = 8000, maxBytes = 20 * 1024 * 1024, attempts = 3): Promise<Uint8Array | null> {
  for (let i = 0; i < attempts; i++) {
    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    try {
      const res = await fetch(url, { signal: controller.signal });
      if (res.ok) {
        const bytes = new Uint8Array(await res.arrayBuffer());
        return bytes.byteLength > maxBytes ? null : bytes;
      }
      if (res.status < 500 && res.status !== 429) return null; // no existe / prohibido
    } catch {
      // red: reintentar
    } finally {
      clearTimeout(timer);
    }
    await new Promise((r) => setTimeout(r, 300 * 2 ** i));
  }
  return null;
}

/** Decodifica un data URL (base64 o texto codificado) a bytes. */
export function decodeDataUrl(url: string, maxBytes = 30 * 1024 * 1024): Uint8Array | null {
  const match = /^data:([^,]*?),(.*)$/is.exec(url);
  if (!match) return null;
  try {
    if (/;base64/i.test(match[1])) {
      const binary = atob(match[2].replace(/\s+/g, ""));
      if (binary.length > maxBytes) return null;
      const bytes = new Uint8Array(binary.length);
      for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
      return bytes;
    }
    return new TextEncoder().encode(decodeURIComponent(match[2]));
  } catch {
    return null;
  }
}

// Las fuentes se reutilizan mientras la función siga "caliente".
const fontCache = new Map<string, Promise<FontSet | null>>();

export function fontKey(family: string): string {
  const key = family.trim().toLowerCase();
  return FONT_URLS[key] ? key : "arimo";
}

export function fontsFor(family: string): Promise<FontSet | null> {
  const key = fontKey(family);
  let pending = fontCache.get(key);
  if (!pending) {
    pending = (async () => {
      const urls = FONT_URLS[key];
      const [regular, bold, italic, boldItalic] = await Promise.all(
        [urls.regular, urls.bold, urls.italic, urls.boldItalic].map((u) => download(u)),
      );
      // Si falla alguna, el motor usa Helvetica (mismo respaldo que la app).
      return regular && bold && italic && boldItalic ? { regular, bold, italic, boldItalic } : null;
    })();
    fontCache.set(key, pending);
    pending.then((v) => { if (!v) fontCache.delete(key); });
  }
  return pending;
}

export function engineReady(): boolean {
  return typeof (globalThis as any).cotimaxRenderQuotePdf === "function";
}

/**
 * data   = api_pdf_cotizacion_datos con las URLs de imagen ya sustituidas por llaves.
 * images = { llave: bytes PNG/JPEG optimizados }.
 */
export async function renderQuotePdf(
  data: any,
  images: Record<string, Uint8Array>,
  fonts: FontSet | null,
): Promise<Uint8Array> {
  if (!engineReady()) {
    throw new Error("El motor de PDF no se cargó. Ejecuta tool/pdf/build_pdf_js.sh y vuelve a desplegar.");
  }
  return await (globalThis as any).cotimaxRenderQuotePdf(JSON.stringify(data), {
    fonts: fonts ?? undefined,
    images,
  });
}
