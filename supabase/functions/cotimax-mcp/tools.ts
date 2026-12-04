// =============================================================================
// Cotimax MCP · Catálogo de herramientas
// -----------------------------------------------------------------------------
// Cada herramienta llama a public.api_execute(api_key, operación, params), que
// ejecuta las MISMAS funciones RPC que usa la app como el usuario dueño de la
// llave. Aquí solo se replica la lógica de formulario que vive en Flutter
// (consecutivos, valores por defecto, importes de línea, descuento, fusión de
// datos al editar), para que el resultado sea idéntico a capturarlo en la app.
// =============================================================================

// deno-lint-ignore-file no-explicit-any

export type Permiso = "lectura" | "escritura" | "eliminacion" | "administracion";

export type Rpc = (fn: string, params: Record<string, unknown>) => Promise<any>;

export interface KeyContext {
  apiKey: string;
  apiKeyId: string;
  nombre: string;
  usuarioId: string;
  empresaId: string;
  empresaNombre: string;
  permisos: Permiso[];
}

export class ToolError extends Error {}

/** Servicios del servidor para el PDF (generación + Supabase Storage). */
export interface PdfServices {
  /** Genera (o reutiliza) el PDF en la función aislada cotimax-pdf. */
  generatePdf: (apiKey: string, cotizacionId: string) => Promise<{
    path: string;
    generado: boolean;
    bytes: number;
    folio: string;
    total: number;
    estatus: string;
  }>;
  /** URL firmada de descarga, o null si el archivo no existe. */
  signedUrl: (path: string, expiresInSeconds: number, downloadName: string) => Promise<string | null>;
}

export interface ToolContext {
  key: KeyContext;
  services?: PdfServices;
  call: (operacion: string, params?: Record<string, unknown>) => Promise<any>;
  can: (permiso: Permiso) => boolean;
}

export interface ToolDef {
  name: string;
  title: string;
  description: string;
  permiso: Permiso;
  inputSchema: Record<string, unknown>;
  annotations: Record<string, unknown>;
  run: (args: Record<string, any>, ctx: ToolContext) => Promise<unknown>;
}

// -----------------------------------------------------------------------------
// Catálogos (mismos valores que la app)
// -----------------------------------------------------------------------------
export const ESTATUS = ["borrador", "enviada", "aprobada", "pagada", "rechazada"];
export const METODOS_PAGO = ["transferencia", "efectivo", "tarjeta", "deposito", "otro"];
export const RECURRENCIAS = [
  "ninguna", "cadaDia", "diasDeLaSemana", "finDeSemana", "cadaSemana",
  "cadaDosSemanas", "cadaCuatroSemanas", "cadaMes", "cadaDosMeses",
  "cadaTresMeses", "cadaCuatroMeses", "cadaSeisMeses", "cadaAnio",
];
export const TIPOS_COMPONENTE = ["Material", "Mano de obra", "Costo indirecto"];
export const MODOS_PRECIO = ["Fijo", "Dinamico"];
export const TIPOS_DESCUENTO = ["Cantidad", "Porcentaje"];
export const ROLES = ["admin", "usuario"];

// -----------------------------------------------------------------------------
// Utilidades
// -----------------------------------------------------------------------------
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const isUuid = (v: unknown): v is string => typeof v === "string" && UUID_RE.test(v);
const uuidOrNull = (v: unknown) => (isUuid(v) ? v : null);
const has = (o: Record<string, any>, k: string) =>
  Object.prototype.hasOwnProperty.call(o, k) && o[k] !== undefined;
const s = (v: unknown) => (v === null || v === undefined ? "" : String(v).trim());
const n = (v: unknown, fallback = 0) => {
  if (v === null || v === undefined || v === "") return fallback;
  const parsed = typeof v === "number" ? v : Number(String(v).replace(/[,$\s]/g, ""));
  return Number.isFinite(parsed) ? parsed : fallback;
};
const round2 = (v: number) => Math.round((v + Number.EPSILON) * 100) / 100;
const clamp = (v: number, min: number, max: number) => Math.min(Math.max(v, min), max);

function requireArg(args: Record<string, any>, key: string, label = key): string {
  const value = s(args[key]);
  if (!value) throw new ToolError(`Falta el campo obligatorio "${label}".`);
  return value;
}

function oneOf(value: unknown, allowed: string[], label: string, fallback?: string): string {
  const raw = s(value);
  if (!raw && fallback !== undefined) return fallback;
  const match = allowed.find((a) => a.toLowerCase() === raw.toLowerCase());
  if (!match) throw new ToolError(`Valor inválido para ${label}: "${raw}". Usa uno de: ${allowed.join(", ")}.`);
  return match;
}

function isoDate(value: unknown, label: string): string {
  const raw = s(value);
  const m = /^(\d{4})-(\d{2})-(\d{2})/.exec(raw);
  if (!m) throw new ToolError(`Fecha inválida en ${label}: "${raw}". Usa el formato AAAA-MM-DD.`);
  return `${m[1]}-${m[2]}-${m[3]}`;
}

// Mediodía UTC evita que la fecha cambie al convertir zonas horarias.
const asTimestamp = (date: string) => `${date}T12:00:00Z`;

function addDays(date: string, days: number): string {
  const d = new Date(`${date}T12:00:00Z`);
  d.setUTCDate(d.getUTCDate() + days);
  return d.toISOString().slice(0, 10);
}

function today(timeZone = "America/Mexico_City"): string {
  try {
    return new Intl.DateTimeFormat("en-CA", {
      timeZone, year: "numeric", month: "2-digit", day: "2-digit",
    }).format(new Date());
  } catch {
    return new Date().toISOString().slice(0, 10);
  }
}

function weekdays(value: unknown): number[] {
  if (value === undefined || value === null) return [];
  if (!Array.isArray(value)) throw new ToolError("dias_semana debe ser una lista de números 1-7 (1 = lunes).");
  const out = [...new Set(value.map((d) => Math.trunc(n(d, 0))))].filter((d) => d >= 1 && d <= 7);
  return out.sort((a, b) => a - b);
}

// Texto enriquecido: la app guarda notas/términos como Delta de Quill (JSON).
export function toRichText(value: unknown): string {
  const raw = value === null || value === undefined ? "" : String(value);
  if (!raw.trim()) return "";
  try {
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) return raw; // ya viene en formato Delta
  } catch { /* texto plano */ }
  return JSON.stringify([{ insert: raw.endsWith("\n") ? raw : `${raw}\n` }]);
}

export function fromRichText(value: unknown): string {
  const raw = s(value);
  if (!raw) return "";
  try {
    const parsed = JSON.parse(raw);
    if (Array.isArray(parsed)) {
      return parsed.map((op: any) => (typeof op?.insert === "string" ? op.insert : "")).join("").trim();
    }
  } catch { /* texto plano */ }
  return raw;
}

// Quita ruido para ahorrar tokens: ids técnicos, timestamps y campos vacíos.
const NOISE = new Set([
  "empresa_id", "usuario_id", "created_at", "updated_at", "deleted_at",
  "imagen_bucket", "imagen_path", "producto_imagen_bucket", "producto_imagen_path",
  "routing_number", "iva_valido", "exento_impuestos", "sitio_web", "moneda_codigo",
]);

export function compact(value: any, keep: string[] = []): any {
  if (Array.isArray(value)) return value.map((v) => compact(v, keep));
  if (!value || typeof value !== "object") return value;
  const out: Record<string, any> = {};
  for (const [k, v] of Object.entries(value)) {
    if (NOISE.has(k) && !keep.includes(k)) continue;
    if (v === null || v === "" || (Array.isArray(v) && v.length === 0)) continue;
    out[k] = typeof v === "object" ? compact(v, keep) : v;
  }
  return out;
}

function page(rows: any[], limite: unknown, map: (r: any) => any = (r) => compact(r)) {
  const limit = clamp(Math.trunc(n(limite, 20)), 1, 200);
  return {
    total: rows.length,
    mostrados: Math.min(limit, rows.length),
    resultados: rows.slice(0, limit).map(map),
  };
}

function matchesText(row: Record<string, any>, query: string, fields: string[]) {
  const q = query.toLowerCase();
  return fields.some((f) => s(row[f]).toLowerCase().includes(q));
}

function inRange(date: unknown, desde?: string, hasta?: string) {
  const d = s(date).slice(0, 10);
  if (!d) return !desde && !hasta;
  if (desde && d < desde) return false;
  if (hasta && d > hasta) return false;
  return true;
}

const taxFromName = (name: unknown) => {
  const m = /(\d+(?:\.\d+)?)/.exec(s(name));
  return m ? Number(m[1]) : 0;
};

// -----------------------------------------------------------------------------
// Esquemas JSON
// -----------------------------------------------------------------------------
const str = (description: string) => ({ type: "string", description });
const num = (description: string) => ({ type: "number", description });
const int = (description: string) => ({ type: "integer", description });
const bool = (description: string) => ({ type: "boolean", description });
const id = (description: string) => ({ type: "string", description: `${description} (UUID)` });
const date = (description: string) => ({ type: "string", description: `${description} (AAAA-MM-DD)` });
const enumOf = (values: string[], description: string) => ({ type: "string", enum: values, description });
const list = (items: Record<string, unknown>, description: string) => ({ type: "array", items, description });
const obj = (properties: Record<string, unknown>, required: string[] = []) => ({
  type: "object", properties, required, additionalProperties: false,
});
const LIMITE = int("Máximo de resultados a devolver (1-200, por defecto 20).");
const DIAS_SEMANA = list({ type: "integer", minimum: 1, maximum: 7 },
  "Solo para recurrencia 'diasDeLaSemana': días 1-7 (1 = lunes, 7 = domingo).");

// -----------------------------------------------------------------------------
// Helpers de dominio compartidos
// -----------------------------------------------------------------------------
async function findIn(ctx: ToolContext, listOp: string, rowId: string, params: Record<string, unknown> = {}, label = "Registro") {
  if (!isUuid(rowId)) throw new ToolError(`${label}: el id "${rowId}" no es válido.`);
  const rows: any[] = (await ctx.call(listOp, params)) ?? [];
  const row = rows.find((r) => r.id === rowId);
  if (!row) throw new ToolError(`${label} no encontrado: ${rowId}.`);
  return row;
}

function pickCandidates(rows: any[], fields: string[]) {
  return rows.slice(0, 6).map((r) => {
    const out: Record<string, unknown> = { id: r.id };
    for (const f of fields) if (r[f]) out[f] = r[f];
    return out;
  });
}

async function resolveCliente(ctx: ToolContext, args: Record<string, any>): Promise<any | null> {
  if (isUuid(args.cliente_id)) return await findIn(ctx, "list_clientes", args.cliente_id, { p_query: "" }, "Cliente");
  const query = s(args.cliente ?? args.cliente_id);
  if (!query) return null;
  const rows: any[] = (await ctx.call("list_clientes", { p_query: query })) ?? [];
  const exact = rows.filter((r) =>
    [r.nombre, r.empresa, r.correo, r.rfc_cif_nif, r.numero].some((v) => s(v).toLowerCase() === query.toLowerCase())
  );
  if (exact.length === 1) return exact[0];
  if (rows.length === 1) return rows[0];
  if (rows.length === 0) throw new ToolError(`No encontré ningún cliente que coincida con "${query}". Créalo con crear_cliente o usa buscar_clientes.`);
  throw new ToolError(
    `Hay ${rows.length} clientes que coinciden con "${query}". Indica cliente_id. Candidatos: ` +
      JSON.stringify(pickCandidates(rows, ["nombre", "empresa", "correo"])),
  );
}

async function resolveProveedor(ctx: ToolContext, args: Record<string, any>): Promise<any | null> {
  if (isUuid(args.proveedor_id)) return await findIn(ctx, "list_proveedores", args.proveedor_id, { p_query: "" }, "Proveedor");
  const query = s(args.proveedor ?? args.proveedor_id);
  if (!query) return null;
  const rows: any[] = (await ctx.call("list_proveedores", { p_query: query })) ?? [];
  const exact = rows.filter((r) => [r.nombre, r.empresa].some((v) => s(v).toLowerCase() === query.toLowerCase()));
  if (exact.length === 1) return exact[0];
  if (rows.length === 1) return rows[0];
  if (rows.length === 0) throw new ToolError(`No encontré ningún proveedor que coincida con "${query}".`);
  throw new ToolError(`Hay ${rows.length} proveedores que coinciden con "${query}". Indica proveedor_id. Candidatos: ` +
    JSON.stringify(pickCandidates(rows, ["nombre", "empresa"])));
}

async function resolveProducto(ctx: ToolContext, ref: { producto_id?: unknown; producto?: unknown }): Promise<any | null> {
  if (isUuid(ref.producto_id)) return await ctx.call("api_get_producto", { p_id: ref.producto_id });
  const query = s(ref.producto ?? ref.producto_id);
  if (!query) return null;
  const rows: any[] = (await ctx.call("list_productos", { p_query: query })) ?? [];
  const exact = rows.filter((r) => [r.nombre, r.sku].some((v) => s(v).toLowerCase() === query.toLowerCase()));
  const pick = exact.length === 1 ? exact[0] : rows.length === 1 ? rows[0] : null;
  if (pick) return await ctx.call("api_get_producto", { p_id: pick.id });
  if (rows.length === 0) throw new ToolError(`No encontré ningún producto que coincida con "${query}".`);
  throw new ToolError(`Hay ${rows.length} productos que coinciden con "${query}". Indica producto_id. Candidatos: ` +
    JSON.stringify(pickCandidates(rows, ["nombre", "sku", "precio_base"])));
}

async function resolveCotizacion(ctx: ToolContext, args: Record<string, any>): Promise<any> {
  if (isUuid(args.id)) return await ctx.call("api_get_cotizacion", { p_id: args.id });
  const folio = s(args.folio ?? args.id);
  if (!folio) throw new ToolError("Indica el id o el folio de la cotización.");
  const rows: any[] = (await ctx.call("list_cotizaciones", { p_query: folio })) ?? [];
  const match = rows.find((r) => s(r.folio).toLowerCase() === folio.toLowerCase()) ?? (rows.length === 1 ? rows[0] : null);
  if (!match) throw new ToolError(`No encontré la cotización con folio "${folio}".`);
  return await ctx.call("api_get_cotizacion", { p_id: match.id });
}

let empresaCache: { key: string; value: any } | null = null;

/** El caché de empresa solo vive durante una petición HTTP. */
export function resetRequestCache() {
  empresaCache = null;
}

async function getEmpresa(ctx: ToolContext) {
  if (empresaCache?.key === ctx.key.apiKeyId) return empresaCache.value;
  const value = await ctx.call("api_get_empresa_ligera");
  empresaCache = { key: ctx.key.apiKeyId, value };
  return value;
}

async function todayFor(ctx: ToolContext) {
  try {
    const empresa = await getEmpresa(ctx);
    return today(s(empresa?.localizacion?.huso_horario) || "America/Mexico_City");
  } catch {
    return today();
  }
}

function joinAddress(p: Record<string, any>) {
  return [p.calle, p.apartamento_suite, p.ciudad, p.estado_provincia, p.codigo_postal, p.pais]
    .map(s).filter(Boolean).join(", ");
}

// -----------------------------------------------------------------------------
// Fábrica CRUD para entidades guardadas con p_payload (clientes, proveedores)
// -----------------------------------------------------------------------------
interface PayloadEntity {
  singular: string;          // "cliente"
  plural: string;            // "clientes"
  listOp: string;
  upsertOp: string;
  toggleOp: string;
  deleteOp: string;
  numeroEntidad: string;     // para api_siguiente_numero
  fields: Record<string, any>;
  payloadKeys: string[];
  searchFields: string[];
}

function payloadEntityTools(e: PayloadEntity): ToolDef[] {
  const Cap = e.singular[0].toUpperCase() + e.singular.slice(1);

  const build = (base: Record<string, any>, args: Record<string, any>) => {
    const merged: Record<string, any> = { ...base };
    for (const k of e.payloadKeys) if (has(args, k)) merged[k] = args[k];
    if (!has(args, "direccion") && e.payloadKeys.includes("calle")) {
      const touchedParts = ["calle", "apartamento_suite", "ciudad", "estado_provincia", "codigo_postal", "pais"]
        .some((k) => has(args, k));
      if (touchedParts || !s(merged.direccion)) merged.direccion = joinAddress(merged) || s(merged.direccion);
    }
    const payload: Record<string, any> = {};
    for (const k of e.payloadKeys) {
      if (k === "activo") payload[k] = merged[k] === undefined ? true : Boolean(merged[k]);
      else payload[k] = s(merged[k]);
    }
    return payload;
  };

  return [
    {
      name: `buscar_${e.plural}`,
      title: `Buscar ${e.plural}`,
      description: `Busca ${e.plural} por nombre, empresa, correo, RFC o número. Sin texto devuelve los más recientes.`,
      permiso: "lectura",
      inputSchema: obj({
        busqueda: str("Texto a buscar (opcional)."),
        solo_activos: bool("Si es true, excluye los inactivos."),
        limite: LIMITE,
      }),
      annotations: { readOnlyHint: true },
      run: async (args, ctx) => {
        let rows: any[] = (await ctx.call(e.listOp, { p_query: s(args.busqueda) })) ?? [];
        if (args.solo_activos) rows = rows.filter((r) => r.activo !== false);
        return page(rows, args.limite);
      },
    },
    {
      name: `obtener_${e.singular}`,
      title: `Obtener ${e.singular}`,
      description: `Devuelve todos los datos de un ${e.singular} por su id.`,
      permiso: "lectura",
      inputSchema: obj({ id: id(`Id del ${e.singular}`) }, ["id"]),
      annotations: { readOnlyHint: true },
      run: async (args, ctx) => compact(await findIn(ctx, e.listOp, requireArg(args, "id"), { p_query: "" }, Cap)),
    },
    {
      name: `crear_${e.singular}`,
      title: `Crear ${e.singular}`,
      description: `Crea un ${e.singular} con todos los campos del formulario de Cotimax. Si no envías "numero", se asigna el siguiente consecutivo como en la app.`,
      permiso: "escritura",
      inputSchema: obj(e.fields, ["nombre"]),
      annotations: { readOnlyHint: false, destructiveHint: false },
      run: async (args, ctx) => {
        requireArg(args, "nombre");
        const payload = build({ activo: true }, args);
        if (!payload.numero) {
          payload.numero = await ctx.call("api_siguiente_numero", { p_entidad: e.numeroEntidad });
        }
        const newId = await ctx.call(e.upsertOp, { p_payload: payload });
        return { ok: true, mensaje: `${Cap} creado.`, id: newId, [e.singular]: compact(payload) };
      },
    },
    {
      name: `actualizar_${e.singular}`,
      title: `Actualizar ${e.singular}`,
      description: `Edita un ${e.singular}. Solo envía los campos que cambian; el resto se conserva.`,
      permiso: "escritura",
      inputSchema: obj({ id: id(`Id del ${e.singular}`), ...e.fields }, ["id"]),
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true },
      run: async (args, ctx) => {
        const current = await findIn(ctx, e.listOp, requireArg(args, "id"), { p_query: "" }, Cap);
        const payload = { id: current.id, ...build(current, args) };
        await ctx.call(e.upsertOp, { p_payload: payload });
        return { ok: true, mensaje: `${Cap} actualizado.`, [e.singular]: compact(payload) };
      },
    },
    {
      name: `cambiar_estado_${e.singular}`,
      title: `Activar/desactivar ${e.singular}`,
      description: `Activa o desactiva un ${e.singular}.`,
      permiso: "escritura",
      inputSchema: obj({ id: id(`Id del ${e.singular}`), activo: bool("true = activo, false = inactivo") }, ["id", "activo"]),
      annotations: { readOnlyHint: false, idempotentHint: true },
      run: async (args, ctx) => {
        const current = await findIn(ctx, e.listOp, requireArg(args, "id"), { p_query: "" }, Cap);
        const wanted = Boolean(args.activo);
        if (Boolean(current.activo) !== wanted) await ctx.call(e.toggleOp, { p_id: current.id });
        return { ok: true, id: current.id, activo: wanted };
      },
    },
    {
      name: `eliminar_${e.singular}`,
      title: `Eliminar ${e.singular}`,
      description: `Elimina un ${e.singular} de forma permanente. Falla si tiene registros relacionados que lo impidan.`,
      permiso: "eliminacion",
      inputSchema: obj({ id: id(`Id del ${e.singular}`) }, ["id"]),
      annotations: { readOnlyHint: false, destructiveHint: true },
      run: async (args, ctx) => {
        await ctx.call(e.deleteOp, { p_id: requireArg(args, "id") });
        return { ok: true, mensaje: `${Cap} eliminado.` };
      },
    },
  ];
}

const CONTACT_FIELDS = {
  nombre: str("Nombre (persona o razón social)."),
  empresa: str("Nombre de la empresa."),
  contacto: str("Persona de contacto."),
  numero: str("Número interno. Si se omite al crear, se asigna el siguiente consecutivo."),
  id_number: str("Número de identificación adicional."),
  rfc_cif_nif: str("RFC / identificación fiscal."),
  telefono: str("Teléfono."),
  correo: str("Correo electrónico."),
  direccion: str("Dirección completa en una línea."),
  notas: str("Notas internas."),
  activo: bool("Activo (por defecto true)."),
};

const clienteTools = payloadEntityTools({
  singular: "cliente",
  plural: "clientes",
  listOp: "list_clientes",
  upsertOp: "upsert_cliente",
  toggleOp: "toggle_cliente_activo",
  deleteOp: "delete_cliente",
  numeroEntidad: "cliente",
  fields: {
    ...CONTACT_FIELDS,
    direccion: str("Dirección completa en una línea. Si se omite y envías campos desglosados, se arma automáticamente."),
    calle: str("Calle y número."),
    apartamento_suite: str("Interior / departamento / suite."),
    ciudad: str("Ciudad."),
    estado_provincia: str("Estado o provincia."),
    codigo_postal: str("Código postal."),
    pais: str("País."),
  },
  payloadKeys: [
    "numero", "id_number", "nombre", "empresa", "contacto", "rfc_cif_nif", "telefono", "correo",
    "direccion", "calle", "apartamento_suite", "ciudad", "estado_provincia", "codigo_postal", "pais",
    "notas", "activo",
  ],
  searchFields: ["nombre", "empresa", "correo"],
});

const proveedorTools = payloadEntityTools({
  singular: "proveedor",
  plural: "proveedores",
  listOp: "list_proveedores",
  upsertOp: "upsert_proveedor",
  toggleOp: "toggle_proveedor_activo",
  deleteOp: "delete_proveedor",
  numeroEntidad: "proveedor",
  fields: CONTACT_FIELDS,
  payloadKeys: [
    "numero", "id_number", "nombre", "empresa", "contacto", "rfc_cif_nif", "telefono", "correo",
    "direccion", "notas", "activo",
  ],
  searchFields: ["nombre", "empresa", "correo"],
});

// -----------------------------------------------------------------------------
// Productos y servicios
// -----------------------------------------------------------------------------
const COMPONENTE_SCHEMA = obj({
  tipo: enumOf(TIPOS_COMPONENTE, "Tipo de componente."),
  material_id: id("Material del catálogo (solo tipo Material). Si se envía sin costo, se usa el costo del material"),
  nombre: str("Nombre libre del componente (mano de obra, costo indirecto o material sin catálogo)."),
  cantidad: num("Cantidad consumida por unidad de producto."),
  unidad: str("Unidad de consumo (pieza, m2, hora...)."),
  costo_unitario: num("Costo unitario del componente."),
}, ["tipo", "cantidad"]);

const RANGO_SCHEMA = obj({
  cantidad_desde: num("Desde cantidad."),
  cantidad_hasta: num("Hasta cantidad."),
  precio: num("Precio unitario en ese rango."),
}, ["cantidad_desde", "cantidad_hasta", "precio"]);

const PRODUCTO_FIELDS = {
  nombre: str("Nombre del producto o servicio."),
  tipo: enumOf(["producto", "servicio"], "Tipo (por defecto producto)."),
  descripcion: str("Descripción que aparece en la cotización."),
  precio_base: num("Precio de venta unitario."),
  costo_base: num("Costo unitario manual (se ignora si auto_calcular_costo_base es true y hay componentes)."),
  auto_calcular_costo_base: bool("Calcular el costo a partir de los componentes (por defecto true)."),
  modo_precio: enumOf(MODOS_PRECIO, "Fijo o Dinamico (precios por rango de cantidad)."),
  cantidad_predeterminada: num("Cantidad que se propone al agregarlo a una cotización."),
  cantidad_maxima: num("Cantidad máxima permitida."),
  categoria_nombre: str("Categoría (se crea si no existe)."),
  tasa_impuesto_nombre: str("Nombre de la tasa de impuesto de línea, p. ej. \"IVA 16%\". Ver cotimax_contexto."),
  unidad_medida: str("Unidad de medida (pieza, servicio, hora...)."),
  sku: str("SKU / código."),
  imagen_url: str("URL pública de la imagen."),
  activo: bool("Activo (por defecto true)."),
  componentes: list(COMPONENTE_SCHEMA, "Materiales, mano de obra y costos indirectos. Al editar, si lo envías REEMPLAZA la lista completa."),
  precios_por_rango: list(RANGO_SCHEMA, "Solo para modo Dinamico. Al editar, si lo envías REEMPLAZA la lista completa."),
};

async function buildComponentes(ctx: ToolContext, items: any[]) {
  let materiales: any[] | null = null;
  const out = [];
  for (let i = 0; i < items.length; i++) {
    const c = items[i] ?? {};
    const tipo = oneOf(c.tipo, TIPOS_COMPONENTE, "tipo de componente");
    let costo = c.costo_unitario;
    let unidad = s(c.unidad);
    let nombre = s(c.nombre);
    const materialId = uuidOrNull(c.material_id);
    if (materialId && (costo === undefined || !unidad || !nombre)) {
      materiales ??= (await ctx.call("list_materiales", { p_query: "" })) ?? [];
      const m = materiales!.find((x) => x.id === materialId);
      if (!m) throw new ToolError(`Material no encontrado: ${materialId}.`);
      if (costo === undefined) costo = m.costo_unitario;
      if (!unidad) unidad = s(m.unidad_medida);
      if (!nombre) nombre = s(m.nombre);
    }
    out.push({
      tipo,
      material_id: materialId,
      nombre_libre: materialId ? "" : nombre,
      cantidad: n(c.cantidad),
      unidad_consumo: unidad,
      costo_unitario_snapshot: n(costo),
      orden: i,
    });
  }
  return out;
}

function componentesFromRow(rows: any[] = []) {
  return rows.map((c, i) => ({
    tipo: c.tipo,
    material_id: c.material_id ?? null,
    nombre_libre: s(c.nombre_libre),
    cantidad: n(c.cantidad),
    unidad_consumo: s(c.unidad_consumo),
    costo_unitario_snapshot: n(c.costo_unitario_snapshot),
    orden: i,
  }));
}

function rangos(items: any[] = []) {
  return items.map((r) => ({
    cantidad_desde: n(r.cantidad_desde),
    cantidad_hasta: n(r.cantidad_hasta),
    precio: n(r.precio),
  }));
}

async function productoParams(ctx: ToolContext, base: any, args: Record<string, any>) {
  const pick = (k: string, fallback: unknown) => (has(args, k) ? args[k] : fallback);
  const modo = oneOf(pick("modo_precio", base.modo_precio), MODOS_PRECIO, "modo_precio", "Fijo");
  const componentes = has(args, "componentes")
    ? await buildComponentes(ctx, args.componentes ?? [])
    : componentesFromRow(base.componentes);
  const precios = has(args, "precios_por_rango") ? rangos(args.precios_por_rango ?? []) : rangos(base.precios_por_rango);
  const cantPred = pick("cantidad_predeterminada", base.cantidad_predeterminada);
  const cantMax = pick("cantidad_maxima", base.cantidad_maxima);
  return {
    p_id: base.id ?? null,
    p_tipo: oneOf(pick("tipo", base.tipo), ["producto", "servicio"], "tipo", "producto"),
    p_nombre: s(pick("nombre", base.nombre)),
    p_descripcion: s(pick("descripcion", base.descripcion)),
    p_precio_base: n(pick("precio_base", base.precio_base)),
    p_costo_base: n(pick("costo_base", base.costo_base)),
    p_auto_calcular_costo_base: Boolean(pick("auto_calcular_costo_base", base.auto_calcular_costo_base ?? true)),
    p_modo_precio: modo,
    p_cantidad_predeterminada: cantPred === null || cantPred === undefined || cantPred === "" ? null : n(cantPred),
    p_cantidad_maxima: cantMax === null || cantMax === undefined || cantMax === "" ? null : n(cantMax),
    p_categoria_nombre: s(pick("categoria_nombre", base.categoria_nombre_snapshot ?? base.categoria_nombre)),
    p_tasa_impuesto_nombre: s(pick("tasa_impuesto_nombre", base.tasa_impuesto_nombre)),
    p_unidad_medida: s(pick("unidad_medida", base.unidad_medida)),
    p_sku: s(pick("sku", base.sku)),
    p_imagen_url: s(pick("imagen_url", base.imagen_url)),
    p_activo: Boolean(pick("activo", base.activo ?? true)),
    p_componentes: componentes,
    p_precios_por_rango: modo === "Dinamico" ? precios : [],
  };
}

function productoView(p: any) {
  const out = compact(p);
  if (p?.componentes) {
    out.componentes = p.componentes.map((c: any) => compact({
      tipo: c.tipo, material_id: c.material_id, material: c.material_nombre, nombre: c.nombre_libre,
      cantidad: c.cantidad, unidad: c.unidad_consumo, costo_unitario: c.costo_unitario_snapshot,
    }));
  }
  if (p?.precios_por_rango) out.precios_por_rango = rangos(p.precios_por_rango);
  return out;
}

const productoTools: ToolDef[] = [
  {
    name: "buscar_productos",
    title: "Buscar productos y servicios",
    description: "Busca productos/servicios por nombre, descripción, SKU o categoría. Cada resultado trae 'para_cotizar': los valores que la app autollena al seleccionarlo en una cotización (concepto, descripción, precio, unidad, cantidad sugerida, IVA). Todos se pueden cambiar en la línea.",
    permiso: "lectura",
    inputSchema: obj({
      busqueda: str("Texto a buscar (opcional)."),
      tipo: enumOf(["producto", "servicio"], "Filtrar por tipo."),
      categoria: str("Filtrar por categoría exacta."),
      solo_activos: bool("Excluir inactivos."),
      limite: LIMITE,
    }),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => {
      let rows: any[] = (await ctx.call("api_buscar_productos", {
        p_query: s(args.busqueda),
        p_solo_activos: Boolean(args.solo_activos),
      })) ?? [];
      if (args.tipo) rows = rows.filter((r) => r.tipo === args.tipo);
      if (args.categoria) rows = rows.filter((r) => s(r.categoria).toLowerCase() === s(args.categoria).toLowerCase());
      return page(rows, args.limite, (r) => compact({
        id: r.id, tipo: r.tipo, nombre: r.nombre, sku: r.sku, categoria: r.categoria,
        activo: r.activo === false ? false : undefined,
        modo_precio: r.modo_precio === "Dinamico" ? r.modo_precio : undefined,
        precios_por_rango: r.modo_precio === "Dinamico" ? rangos(r.precios_por_rango) : undefined,
        para_cotizar: autofillFromProducto(r),
      }));
    },
  },
  {
    name: "obtener_producto",
    title: "Obtener producto",
    description: "Producto completo: tasa de impuesto, cantidades, componentes (costeo) y precios por rango.",
    permiso: "lectura",
    inputSchema: obj({ id: id("Id del producto") }, ["id"]),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => {
      const p = await ctx.call("api_get_producto", { p_id: requireArg(args, "id") });
      return { ...productoView(p), para_cotizar: autofillFromProducto(p) };
    },
  },
  {
    name: "crear_producto",
    title: "Crear producto o servicio",
    description: "Crea un producto o servicio con todos los campos del formulario, incluyendo componentes de costo y precios por rango.",
    permiso: "escritura",
    inputSchema: obj(PRODUCTO_FIELDS, ["nombre"]),
    annotations: { readOnlyHint: false, destructiveHint: false },
    run: async (args, ctx) => {
      requireArg(args, "nombre");
      const params = await productoParams(ctx, { activo: true, auto_calcular_costo_base: true }, args);
      delete (params as any).p_id;
      const newId = await ctx.call("upsert_producto", params);
      return { ok: true, mensaje: "Producto creado.", producto: productoView(await ctx.call("api_get_producto", { p_id: newId })) };
    },
  },
  {
    name: "actualizar_producto",
    title: "Actualizar producto o servicio",
    description: "Edita un producto. Solo envía los campos que cambian. 'componentes' y 'precios_por_rango', si se envían, reemplazan la lista completa.",
    permiso: "escritura",
    inputSchema: obj({ id: id("Id del producto"), ...PRODUCTO_FIELDS }, ["id"]),
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const current = await ctx.call("api_get_producto", { p_id: requireArg(args, "id") });
      const params = await productoParams(ctx, current, args);
      await ctx.call("upsert_producto", params);
      return { ok: true, mensaje: "Producto actualizado.", producto: productoView(await ctx.call("api_get_producto", { p_id: current.id })) };
    },
  },
  {
    name: "eliminar_producto",
    title: "Eliminar producto",
    description: "Elimina un producto o servicio de forma permanente.",
    permiso: "eliminacion",
    inputSchema: obj({ id: id("Id del producto") }, ["id"]),
    annotations: { readOnlyHint: false, destructiveHint: true },
    run: async (args, ctx) => {
      await ctx.call("delete_producto", { p_id: requireArg(args, "id") });
      return { ok: true, mensaje: "Producto eliminado." };
    },
  },
];

// -----------------------------------------------------------------------------
// Materiales e insumos
// -----------------------------------------------------------------------------
const MATERIAL_FIELDS = {
  nombre: str("Nombre del material."),
  descripcion: str("Descripción."),
  tipo: str("Tipo o categoría del material (p. ej. PVC, Metal, Tinta)."),
  unidad_medida: str("Unidad de medida (pieza, m2, litro...)."),
  costo_unitario: num("Costo unitario."),
  stock_disponible: num("Existencia disponible."),
  proveedor_id: id("Proveedor del catálogo"),
  proveedor: str("Nombre del proveedor (alternativa a proveedor_id; se busca en el catálogo)."),
  sku: str("SKU / código."),
  activo: bool("Activo (por defecto true)."),
  producto_ids: list({ type: "string" }, "Ids de productos que usan este material. Si se envía, REEMPLAZA la relación completa."),
};

async function materialPayload(ctx: ToolContext, base: any, args: Record<string, any>) {
  const pick = (k: string, fallback: unknown) => (has(args, k) ? args[k] : fallback);
  let proveedorId = base.proveedor_id ?? null;
  let proveedorNombre = s(base.proveedor_nombre);
  if (has(args, "proveedor_id") || has(args, "proveedor")) {
    const prov = await resolveProveedor(ctx, args);
    proveedorId = prov?.id ?? null;
    proveedorNombre = prov ? s(prov.nombre) : "";
  }
  const sync = has(args, "producto_ids");
  return {
    ...(base.id ? { id: base.id } : {}),
    nombre: s(pick("nombre", base.nombre)),
    descripcion: s(pick("descripcion", base.descripcion)),
    tipo_nombre: s(pick("tipo", base.tipo_nombre)),
    unidad_medida: s(pick("unidad_medida", base.unidad_medida)),
    costo_unitario: n(pick("costo_unitario", base.costo_unitario)),
    stock_disponible: n(pick("stock_disponible", base.stock_disponible)),
    proveedor_id: proveedorId,
    proveedor_nombre: proveedorNombre,
    sku: s(pick("sku", base.sku)),
    activo: Boolean(pick("activo", base.activo ?? true)),
    sync_producto_ids: sync,
    ...(sync ? { producto_ids: (args.producto_ids ?? []).filter(isUuid) } : {}),
  };
}

const materialTools: ToolDef[] = [
  {
    name: "buscar_materiales",
    title: "Buscar materiales",
    description: "Busca materiales e insumos por nombre, tipo, SKU o proveedor. Incluye costo y stock.",
    permiso: "lectura",
    inputSchema: obj({ busqueda: str("Texto a buscar (opcional)."), solo_activos: bool("Excluir inactivos."), limite: LIMITE }),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => {
      let rows: any[] = (await ctx.call("list_materiales", { p_query: s(args.busqueda) })) ?? [];
      if (args.solo_activos) rows = rows.filter((r) => r.activo !== false);
      return page(rows, args.limite);
    },
  },
  {
    name: "obtener_material",
    title: "Obtener material",
    description: "Devuelve todos los datos de un material, incluidos los productos que lo usan.",
    permiso: "lectura",
    inputSchema: obj({ id: id("Id del material") }, ["id"]),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => compact(await findIn(ctx, "list_materiales", requireArg(args, "id"), { p_query: "" }, "Material")),
  },
  {
    name: "crear_material",
    title: "Crear material",
    description: "Crea un material o insumo con todos los campos del formulario.",
    permiso: "escritura",
    inputSchema: obj(MATERIAL_FIELDS, ["nombre"]),
    annotations: { readOnlyHint: false, destructiveHint: false },
    run: async (args, ctx) => {
      requireArg(args, "nombre");
      const payload = await materialPayload(ctx, { activo: true }, args);
      const newId = await ctx.call("upsert_material", { p_payload: payload });
      return { ok: true, mensaje: "Material creado.", id: newId, material: compact(payload) };
    },
  },
  {
    name: "actualizar_material",
    title: "Actualizar material",
    description: "Edita un material. Solo envía los campos que cambian.",
    permiso: "escritura",
    inputSchema: obj({ id: id("Id del material"), ...MATERIAL_FIELDS }, ["id"]),
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const current = await findIn(ctx, "list_materiales", requireArg(args, "id"), { p_query: "" }, "Material");
      const payload = await materialPayload(ctx, current, args);
      await ctx.call("upsert_material", { p_payload: payload });
      return { ok: true, mensaje: "Material actualizado.", material: compact(payload) };
    },
  },
  {
    name: "eliminar_material",
    title: "Eliminar material",
    description: "Elimina un material de forma permanente.",
    permiso: "eliminacion",
    inputSchema: obj({ id: id("Id del material") }, ["id"]),
    annotations: { readOnlyHint: false, destructiveHint: true },
    run: async (args, ctx) => {
      await ctx.call("delete_material", { p_id: requireArg(args, "id") });
      return { ok: true, mensaje: "Material eliminado." };
    },
  },
];

// -----------------------------------------------------------------------------
// Cotizaciones
// -----------------------------------------------------------------------------
const LINEA_FIELDS = {
  producto_id: id("Producto del catálogo. Autollena concepto, descripción, precio, unidad, IVA y cantidad sugerida (igual que al seleccionarlo en la app)"),
  producto: str("Nombre o SKU del producto (alternativa a producto_id; se busca en el catálogo)."),
  concepto: str("Concepto de la línea. Obligatorio si no hay producto; si hay producto, reemplaza su nombre."),
  descripcion: str("Descripción de la línea (por defecto la del producto)."),
  cantidad: num("Cantidad (por defecto la cantidad sugerida del producto o 1)."),
  precio_unitario: num("Precio unitario (por defecto el precio base del producto). Puedes cambiarlo libremente."),
  unidad: str("Unidad (por defecto la del producto, o 'pieza')."),
  impuesto_porcentaje: num("IVA de esta línea en % (por defecto el de la tasa del producto; 0 si no tiene)."),
  tasa_impuesto: str("Alternativa a impuesto_porcentaje: nombre o id de una tasa de la empresa (ver listar_impuestos), p. ej. \"IVA 16%\"."),
};

const LINEA_SCHEMA = obj(LINEA_FIELDS, []);

const COTIZACION_FIELDS = {
  cliente_id: id("Cliente del catálogo"),
  cliente: str("Nombre, empresa, correo o RFC del cliente (alternativa a cliente_id; se busca en el catálogo)."),
  lineas: list(LINEA_SCHEMA, "Conceptos de la cotización. Al editar, si lo envías REEMPLAZA todas las líneas (para cambios puntuales usa agregar/actualizar/eliminar_linea_cotizacion)."),
  folio: str("Folio. Si se omite al crear, se usa el siguiente consecutivo (igual que la app)."),
  fecha_emision: date("Fecha de emisión (por defecto hoy)"),
  fecha_vencimiento: date("Válida hasta (por defecto emisión + 7 días)"),
  dias_vigencia: int("Alternativa a fecha_vencimiento: días de vigencia desde la emisión."),
  descuento_tipo: enumOf(TIPOS_DESCUENTO, "Cantidad (monto fijo) o Porcentaje."),
  descuento_valor: num("Valor del descuento: monto en pesos o porcentaje (0-100) según descuento_tipo. 0 para quitarlo."),
  impuesto_general: str("IVA sobre el subtotal (después del descuento): nombre o id de una tasa de la empresa (ver listar_impuestos), un porcentaje como \"16\", o \"ninguno\" para quitarlo. Por defecto ninguno, como en la app."),
  ret_isr: bool("Aplicar retención de ISR (1.25% de la base, RESICO)."),
  deposito_parcial: num("Depósito / anticipo solicitado."),
  orden_numero: str("Número de orden de compra del cliente."),
  notas: str("Notas visibles en la cotización (por defecto las de la empresa)."),
  notas_privadas: str("Notas privadas (no se imprimen)."),
  terminos: str("Términos y condiciones (por defecto los de la empresa)."),
  pie_pagina: str("Pie de página (por defecto el de la empresa)."),
  estatus: enumOf(["borrador", "enviada", "aprobada", "rechazada"], "Estatus (por defecto borrador). Para pagada usa marcar_cotizacion_pagada."),
};

/** Tasas de impuesto activas de la empresa (Configuración › Impuestos). */
async function tasasEmpresa(ctx: ToolContext): Promise<{ id: string; nombre: string; porcentaje: number }[]> {
  const empresa = await getEmpresa(ctx);
  return (empresa?.impuestos?.tasas ?? []).map((t: any) => ({
    id: s(t.id),
    nombre: s(t.nombre),
    porcentaje: n(t.porcentaje ?? t.tasa),
  }));
}

/** Resuelve "16", "16%", "IVA 16%", id de tasa o "ninguno" a un porcentaje. */
async function resolveTasa(ctx: ToolContext, value: unknown, label: string): Promise<number> {
  const raw = s(value);
  if (!raw || ["ninguno", "ninguna", "sin iva", "0", "0%"].includes(raw.toLowerCase())) return 0;
  if (/^\d+(\.\d+)?\s*%?$/.test(raw)) return n(raw.replace("%", ""));
  const tasas = await tasasEmpresa(ctx);
  const match = tasas.find((t) => t.id === raw || t.nombre.toLowerCase() === raw.toLowerCase());
  if (match) return match.porcentaje;
  throw new ToolError(`No existe la tasa "${raw}" para ${label}. Tasas disponibles: ` +
    JSON.stringify(tasas.map((t) => ({ id: t.id, nombre: t.nombre, porcentaje: t.porcentaje }))));
}

/** Lo que la app llena al seleccionar un producto en una línea (_seleccionarProducto). */
function autofillFromProducto(prod: any) {
  const cantidad = n(prod?.cantidad_predeterminada, 1);
  return {
    producto_id: prod?.id ?? null,
    concepto: s(prod?.nombre),
    descripcion: s(prod?.descripcion),
    precio_unitario: n(prod?.precio_base),
    unidad: s(prod?.unidad_medida) || "pieza",
    cantidad: cantidad <= 0 ? 1 : cantidad,
    impuesto_porcentaje: taxFromName(prod?.tasa_impuesto_nombre),
  };
}

/** Construye una línea: autollenado del producto + cambios explícitos del usuario. */
async function buildLinea(ctx: ToolContext, l: Record<string, any>, index: number, base?: any) {
  const changesProduct = has(l, "producto_id") || has(l, "producto");
  const prod = changesProduct ? await resolveProducto(ctx, l) : null;
  const auto = prod ? autofillFromProducto(prod) : null;
  // Prioridad: valor enviado > autollenado del producto nuevo > valor actual de la línea.
  const pick = (k: string, autoValue: unknown, baseValue: unknown) =>
    has(l, k) ? l[k] : auto ? autoValue : baseValue;

  const concepto = s(pick("concepto", auto?.concepto, base?.concepto));
  if (!concepto) throw new ToolError(`La línea ${index + 1} necesita "concepto" o un producto.`);
  const cantidad = n(pick("cantidad", auto?.cantidad, base?.cantidad ?? 1));
  const precio = n(pick("precio_unitario", auto?.precio_unitario, base?.precio_unitario));
  if (cantidad <= 0) throw new ToolError(`La cantidad de la línea ${index + 1} debe ser mayor a 0.`);
  if (precio < 0) throw new ToolError(`El precio de la línea ${index + 1} no puede ser negativo.`);

  let impuesto: number;
  if (has(l, "impuesto_porcentaje")) impuesto = n(l.impuesto_porcentaje);
  else if (has(l, "tasa_impuesto")) impuesto = await resolveTasa(ctx, l.tasa_impuesto, `la línea ${index + 1}`);
  else impuesto = n(auto ? auto.impuesto_porcentaje : base?.impuesto_porcentaje);
  if (impuesto < 0 || impuesto > 100) throw new ToolError(`El IVA de la línea ${index + 1} debe estar entre 0 y 100.`);

  return {
    producto_servicio_id: changesProduct ? (prod?.id ?? null) : (base?.producto_servicio_id ?? null),
    concepto,
    descripcion: s(pick("descripcion", auto?.descripcion, base?.descripcion)),
    precio_unitario: precio,
    unidad: s(pick("unidad", auto?.unidad, base?.unidad)),
    descuento: 0,
    cantidad,
    impuesto_porcentaje: impuesto,
    importe: round2(precio * cantidad), // igual que la app: precio × cantidad
    orden: index,
  };
}

async function buildLineas(ctx: ToolContext, items: any[]) {
  if (!Array.isArray(items)) throw new ToolError("lineas debe ser una lista.");
  const out = [];
  for (let i = 0; i < items.length; i++) out.push(await buildLinea(ctx, items[i] ?? {}, i));
  return out;
}

function lineasFromRow(rows: any[] = []) {
  return rows.map((d, i) => ({
    producto_servicio_id: d.producto_servicio_id ?? null,
    concepto: s(d.concepto),
    descripcion: s(d.descripcion),
    precio_unitario: n(d.precio_unitario),
    unidad: s(d.unidad),
    descuento: n(d.descuento),
    cantidad: n(d.cantidad),
    impuesto_porcentaje: n(d.impuesto_porcentaje),
    importe: n(d.importe),
    orden: i,
  }));
}

// Misma fórmula que upsert_cotizacion + trigger normalize_cotizacion_totals
// (migración 0051): la retención de ISR es 1.25% de la base (RESICO).
const RET_ISR_RATE = 0.0125;
function quoteTotals(lineas: any[], descuentoMonto: number, impuestoGeneral: number, retIsr: boolean) {
  const subtotal = lineas.reduce((a, l) => a + n(l.importe), 0);
  const ivaLineas = lineas.reduce((a, l) => a + n(l.importe) * n(l.impuesto_porcentaje) / 100, 0);
  const base = Math.max(subtotal - descuentoMonto, 0);
  const ivaGeneral = base * Math.max(impuestoGeneral, 0) / 100;
  const retencion = retIsr ? base * RET_ISR_RATE : 0;
  return {
    subtotal: round2(subtotal),
    descuento: round2(descuentoMonto),
    base: round2(base),
    iva_lineas: round2(ivaLineas),
    iva_general: round2(ivaGeneral),
    iva_total: round2(ivaLineas + ivaGeneral),
    retencion_isr: round2(retencion),
    total: round2(base + ivaLineas + ivaGeneral - retencion),
  };
}

function discountAmount(tipo: string, valor: number, subtotal: number) {
  if (valor <= 0 || subtotal <= 0) return 0;
  if (tipo === "Porcentaje") {
    if (valor > 100) throw new ToolError("El descuento porcentual no puede ser mayor a 100.");
    return round2(clamp(subtotal * valor / 100, 0, subtotal));
  }
  return round2(clamp(valor, 0, subtotal));
}

function cotizacionView(q: any) {
  const lineas = q.lineas ?? [];
  const desglose = quoteTotals(lineasFromRow(lineas), n(q.descuento_valor), n(q.impuesto_porcentaje), Boolean(q.ret_isr));
  return compact({
    id: q.id,
    folio: q.folio,
    estatus: q.estatus,
    cliente: q.cliente ? compact(q.cliente) : q.cliente_nombre_snapshot || null,
    fecha_emision: q.fecha_emision,
    fecha_vencimiento: q.fecha_vencimiento,
    orden_numero: q.orden_numero,
    lineas: lineas.map((d: any, i: number) => compact({
      numero: i + 1,
      producto_id: d.producto_servicio_id, concepto: d.concepto, descripcion: d.descripcion,
      cantidad: n(d.cantidad), unidad: d.unidad, precio_unitario: n(d.precio_unitario),
      impuesto_porcentaje: n(d.impuesto_porcentaje), importe: n(d.importe),
    })),
    descuento_tipo: n(q.descuento_valor) > 0 ? q.descuento_tipo : undefined,
    descuento_porcentaje: q.descuento_tipo === "Porcentaje" && n(q.subtotal) > 0
      ? round2(n(q.descuento_valor) / n(q.subtotal) * 100) : undefined,
    impuesto_general_porcentaje: n(q.impuesto_porcentaje),
    ret_isr: q.ret_isr || undefined,
    totales: {
      subtotal: n(q.subtotal),
      descuento: n(q.descuento_total),
      iva_lineas: desglose.iva_lineas,
      iva_general: desglose.iva_general,
      retencion_isr: desglose.retencion_isr,
      total: n(q.total),
      pagado: n(q.pagado_total),
      saldo: n(q.saldo_total),
    },
    deposito_parcial: n(q.deposito_parcial),
    notas: fromRichText(q.notas),
    notas_privadas: fromRichText(q.notas_privadas),
    terminos: fromRichText(q.terminos),
    pie_pagina: fromRichText(q.pie_pagina),
  });
}

/** Calcula todo lo que se guardaría (sin guardar). Base = cotización actual o null. */
async function prepareCotizacion(ctx: ToolContext, base: any | null, args: Record<string, any>, lineasOverride?: any[]) {
  const isNew = !base?.id;
  const hoy = await todayFor(ctx);

  // Cliente
  let clienteId = s(base?.cliente_id);
  let clienteNombre = s(base?.cliente?.nombre || base?.cliente_nombre_snapshot);
  if (has(args, "cliente_id") || has(args, "cliente")) {
    const cliente = await resolveCliente(ctx, args);
    clienteId = cliente?.id ?? "";
    clienteNombre = s(cliente?.nombre || cliente?.empresa);
  }

  // Líneas
  const lineas = lineasOverride ?? (has(args, "lineas") ? await buildLineas(ctx, args.lineas) : lineasFromRow(base?.lineas));
  if (lineas.length === 0) throw new ToolError("La cotización necesita al menos una línea.");
  const subtotal = lineas.reduce((a, l) => a + n(l.importe), 0);

  // Descuento: se guarda como MONTO; la app lo re-expresa como % al abrirla.
  const descuentoTipo = oneOf(
    has(args, "descuento_tipo") ? args.descuento_tipo : base?.descuento_tipo,
    TIPOS_DESCUENTO, "descuento_tipo", "Cantidad",
  );
  let descuentoMonto: number;
  if (has(args, "descuento_valor")) {
    descuentoMonto = discountAmount(descuentoTipo, n(args.descuento_valor), subtotal);
  } else if (base && descuentoTipo === "Porcentaje" && n(base.subtotal) > 0) {
    const pct = n(base.descuento_valor) / n(base.subtotal) * 100;
    descuentoMonto = discountAmount("Porcentaje", pct, subtotal);
  } else {
    descuentoMonto = discountAmount("Cantidad", n(base?.descuento_valor), subtotal);
  }

  const impuestoGeneral = has(args, "impuesto_general")
    ? await resolveTasa(ctx, args.impuesto_general, "el IVA general")
    : n(base?.impuesto_porcentaje);
  const retIsr = has(args, "ret_isr") ? Boolean(args.ret_isr) : Boolean(base?.ret_isr);

  // Fechas
  const emision = has(args, "fecha_emision") ? isoDate(args.fecha_emision, "fecha_emision") : s(base?.fecha_emision).slice(0, 10) || hoy;
  let vencimiento: string;
  if (has(args, "fecha_vencimiento")) vencimiento = isoDate(args.fecha_vencimiento, "fecha_vencimiento");
  else if (has(args, "dias_vigencia")) vencimiento = addDays(emision, Math.trunc(n(args.dias_vigencia)));
  else vencimiento = s(base?.fecha_vencimiento).slice(0, 10) || addDays(emision, 7);
  if (vencimiento < emision) throw new ToolError("La fecha de vencimiento no puede ser anterior a la emisión.");

  // Totales y depósito (misma validación que la app)
  const totales = quoteTotals(lineas, descuentoMonto, impuestoGeneral, retIsr);
  const deposito = has(args, "deposito_parcial") ? n(args.deposito_parcial) : n(base?.deposito_parcial);
  if (deposito > totales.total && totales.total > 0) {
    throw new ToolError("El depósito no puede ser mayor al total de la cotización.");
  }

  // Folio
  let folio = has(args, "folio") ? s(args.folio) : s(base?.folio);
  if (!folio) folio = await ctx.call("api_siguiente_folio");

  // Textos (por defecto los de la empresa al crear, como en la app)
  let defaults: any = {};
  if (isNew) {
    try { defaults = await getEmpresa(ctx); } catch { defaults = {}; }
  }
  const text = (key: string, defaultKey: string) =>
    has(args, key) ? toRichText(args[key]) : isNew && !s(base?.[key]) ? s(defaults?.[defaultKey]) : s(base?.[key]);

  const estatus = has(args, "estatus")
    ? oneOf(args.estatus, ["borrador", "enviada", "aprobada", "rechazada"], "estatus")
    : s(base?.estatus) || "borrador";

  const params = {
    p_id: base?.id ?? null,
    p_cliente_id: clienteId,
    p_fecha_emision: asTimestamp(emision),
    p_fecha_vencimiento: asTimestamp(vencimiento),
    p_deposito_parcial: deposito,
    p_folio: folio,
    p_orden_numero: has(args, "orden_numero") ? s(args.orden_numero) : s(base?.orden_numero),
    p_descuento_tipo: descuentoTipo,
    p_descuento_valor: descuentoMonto,
    p_impuesto_porcentaje: impuestoGeneral,
    p_ret_isr: retIsr,
    p_notas: text("notas", "notas_default"),
    p_notas_privadas: text("notas_privadas", "notas_privadas_default"),
    p_terminos: text("terminos", "terminos_default"),
    p_pie_pagina: text("pie_pagina", "pie_pagina_default"),
    p_estatus: estatus,
    p_lineas: lineas,
  };

  const preview = compact({
    folio,
    estatus,
    cliente: clienteNombre || clienteId || null,
    fecha_emision: emision,
    fecha_vencimiento: vencimiento,
    lineas: lineas.map((l, i) => compact({
      numero: i + 1, producto_id: l.producto_servicio_id, concepto: l.concepto, descripcion: l.descripcion,
      cantidad: l.cantidad, unidad: l.unidad, precio_unitario: l.precio_unitario,
      impuesto_porcentaje: l.impuesto_porcentaje, importe: l.importe,
    })),
    descuento_tipo: descuentoMonto > 0 ? descuentoTipo : undefined,
    impuesto_general_porcentaje: impuestoGeneral,
    ret_isr: retIsr || undefined,
    deposito_parcial: deposito,
    totales,
  });
  return { params, preview };
}

async function saveCotizacion(ctx: ToolContext, base: any | null, args: Record<string, any>, lineasOverride?: any[]) {
  const { params } = await prepareCotizacion(ctx, base, args, lineasOverride);
  const savedId = await ctx.call("upsert_cotizacion", params);
  return cotizacionView(await ctx.call("api_get_cotizacion", { p_id: savedId ?? base?.id }));
}

function lineIndex(q: any, numero: unknown): number {
  const total = (q.lineas ?? []).length;
  const idx = Math.trunc(n(numero, 0)) - 1;
  if (idx < 0 || idx >= total) {
    throw new ToolError(`numero_linea debe estar entre 1 y ${total}. Usa obtener_cotizacion para ver las líneas numeradas.`);
  }
  return idx;
}

const REF_COTIZACION = {
  id: id("Id de la cotización"),
  folio: str("Folio de la cotización (alternativa al id)."),
};

const PDF_NOTE = "Para el PDF usa obtener_pdf_cotizacion.";

const PDF_LINK_MINUTES = 60;


const safeName = (v: unknown) => s(v).replace(/[^A-Za-z0-9._-]+/g, "_").replace(/^_+|_+$/g, "") || "cotizacion";

const pdfTool: ToolDef = {
  name: "obtener_pdf_cotizacion",
  title: "Descargar PDF de cotización",
  description:
    "Genera el PDF de una cotización con el MISMO diseño de Cotimax (plantilla, colores, logo y fuentes de " +
    "Configuración › Diseño de cotización) y devuelve un enlace de descarga temporal (" + PDF_LINK_MINUTES +
    " min). Descarga el archivo desde 'url'; no se envía el PDF en la respuesta para ahorrar tokens.",
  permiso: "lectura",
  inputSchema: obj({
    id: id("Id de la cotización"),
    folio: str("Folio de la cotización (alternativa al id)."),
  }),
  annotations: { readOnlyHint: true },
  run: async (args, ctx) => {
    if (!ctx.services) throw new ToolError("La generación de PDF no está disponible en este servidor.");
    const q = await resolveCotizacion(ctx, args);
    const result = await ctx.services.generatePdf(ctx.key.apiKey, q.id);
    const fileName = `Cotizacion-${safeName(result.folio)}.pdf`;
    const url = await ctx.services.signedUrl(result.path, PDF_LINK_MINUTES * 60, fileName);
    if (!url) throw new ToolError("El PDF se generó pero no se pudo crear el enlace de descarga. Intenta de nuevo.");
    return compact({
      ok: true,
      folio: result.folio,
      archivo: fileName,
      url,
      expira_en_minutos: PDF_LINK_MINUTES,
      generado_ahora: result.generado,
      tamano_kb: result.bytes ? Math.round(result.bytes / 1024) : undefined,
      total: n(result.total),
      estatus: result.estatus,
    });
  },
};

const cotizacionTools: ToolDef[] = [
  pdfTool,
  {
    name: "buscar_cotizaciones",
    title: "Buscar cotizaciones",
    description: "Busca cotizaciones por folio o texto y filtra por estatus, cliente y fechas de emisión. Incluye el nombre del cliente y totales.",
    permiso: "lectura",
    inputSchema: obj({
      busqueda: str("Folio o texto (opcional)."),
      estatus: enumOf(ESTATUS, "Filtrar por estatus."),
      cliente_id: id("Filtrar por cliente"),
      desde: date("Emitidas desde"),
      hasta: date("Emitidas hasta"),
      limite: LIMITE,
    }),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => {
      let rows: any[] = (await ctx.call("list_cotizaciones", { p_query: s(args.busqueda) })) ?? [];
      if (args.estatus) rows = rows.filter((r) => r.estatus === args.estatus);
      if (args.cliente_id) rows = rows.filter((r) => r.cliente_id === args.cliente_id);
      if (args.desde || args.hasta) rows = rows.filter((r) => inRange(r.fecha_emision, args.desde, args.hasta));
      const clientes: any[] = (await ctx.call("list_clientes", { p_query: "" })) ?? [];
      const names = new Map(clientes.map((c) => [c.id, c.nombre || c.empresa]));
      return page(rows, args.limite, (r) => compact({
        id: r.id, folio: r.folio, estatus: r.estatus,
        cliente: names.get(r.cliente_id) ?? r.cliente_id,
        fecha_emision: r.fecha_emision, fecha_vencimiento: r.fecha_vencimiento,
        total: n(r.total), saldo_total: n(r.saldo_total),
      }));
    },
  },
  {
    name: "obtener_cotizacion",
    title: "Obtener cotización",
    description: `Cotización completa (cliente, líneas, totales, notas y términos) por id o folio. ${PDF_NOTE}`,
    permiso: "lectura",
    inputSchema: obj(REF_COTIZACION),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => cotizacionView(await resolveCotizacion(ctx, args)),
  },
  {
    name: "siguiente_folio",
    title: "Siguiente folio",
    description: "Devuelve el siguiente folio consecutivo de cotización (misma regla que la app).",
    permiso: "lectura",
    inputSchema: obj({}),
    annotations: { readOnlyHint: true },
    run: async (_args, ctx) => ({ folio: await ctx.call("api_siguiente_folio") }),
  },
  {
    name: "listar_impuestos",
    title: "Listar impuestos (IVA)",
    description:
      "Tasas de impuesto configuradas en la empresa (Configuración › Impuestos). Úsalas para el IVA de cada línea " +
      "(tasa_impuesto / impuesto_porcentaje) y para el IVA sobre el subtotal de la cotización (impuesto_general).",
    permiso: "lectura",
    inputSchema: obj({}),
    annotations: { readOnlyHint: true },
    run: async (_args, ctx) => {
      const empresa = await getEmpresa(ctx);
      const predeterminada = s(empresa?.impuestos?.tasa_predeterminada);
      return {
        tasas: (await tasasEmpresa(ctx)).map((t) => ({ ...t, predeterminada: t.id === predeterminada || undefined })),
        como_usar: {
          iva_por_linea: "En cada línea: impuesto_porcentaje (número) o tasa_impuesto (nombre/id). Por defecto, el IVA de la tasa del producto.",
          iva_sobre_subtotal: "En la cotización: impuesto_general (nombre/id de tasa, porcentaje o 'ninguno'). Se calcula sobre el subtotal menos el descuento.",
        },
      };
    },
  },
  {
    name: "previsualizar_cotizacion",
    title: "Previsualizar cotización",
    description:
      "Calcula una cotización SIN guardarla: autollena las líneas desde los productos y devuelve el desglose " +
      "(subtotal, descuento, IVA por líneas, IVA general, retención y total). Mismos campos que crear_cotizacion. " +
      "Si envías id, previsualiza los cambios sobre esa cotización existente.",
    permiso: "lectura",
    inputSchema: obj({ id: id("Cotización existente a la que aplicar los cambios (opcional)"), ...COTIZACION_FIELDS }),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => {
      const base = isUuid(args.id) ? await resolveCotizacion(ctx, { id: args.id }) : null;
      const { preview } = await prepareCotizacion(ctx, base, args);
      return { guardada: false, vista_previa: preview };
    },
  },
  {
    name: "agregar_linea_cotizacion",
    title: "Agregar línea a cotización",
    description:
      "Agrega un concepto a una cotización existente. Con producto se autollenan precio, unidad, IVA y cantidad; " +
      "cualquier valor enviado los reemplaza. Los totales se recalculan (el descuento % se conserva).",
    permiso: "escritura",
    inputSchema: obj({ ...REF_COTIZACION, ...LINEA_FIELDS, posicion: int("Posición 1..n donde insertarla (por defecto al final).") }),
    annotations: { readOnlyHint: false, destructiveHint: false },
    run: async (args, ctx) => {
      const q = await resolveCotizacion(ctx, args);
      const lineas = lineasFromRow(q.lineas);
      const nueva = await buildLinea(ctx, args, lineas.length);
      const pos = has(args, "posicion") ? clamp(Math.trunc(n(args.posicion)) - 1, 0, lineas.length) : lineas.length;
      lineas.splice(pos, 0, nueva);
      lineas.forEach((l, i) => (l.orden = i));
      return { ok: true, mensaje: `Línea agregada en la posición ${pos + 1}.`, cotizacion: await saveCotizacion(ctx, q, {}, lineas) };
    },
  },
  {
    name: "actualizar_linea_cotizacion",
    title: "Editar línea de cotización",
    description:
      "Cambia una línea de una cotización existente (numero_linea según obtener_cotizacion): cantidad, precio, " +
      "unidad, descripción, IVA o producto. Si cambias el producto se autollenan sus valores salvo los que envíes.",
    permiso: "escritura",
    inputSchema: obj({ ...REF_COTIZACION, numero_linea: int("Número de línea (1 = primera)."), ...LINEA_FIELDS }, ["numero_linea"]),
    annotations: { readOnlyHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const q = await resolveCotizacion(ctx, args);
      const idx = lineIndex(q, args.numero_linea);
      const lineas = lineasFromRow(q.lineas);
      const { id: _i, folio: _f, numero_linea: _n, ...changes } = args;
      lineas[idx] = await buildLinea(ctx, changes, idx, lineas[idx]);
      return { ok: true, mensaje: `Línea ${idx + 1} actualizada.`, cotizacion: await saveCotizacion(ctx, q, {}, lineas) };
    },
  },
  {
    name: "eliminar_linea_cotizacion",
    title: "Quitar línea de cotización",
    description: "Quita una línea de una cotización existente (la cotización debe conservar al menos una).",
    permiso: "escritura",
    inputSchema: obj({ ...REF_COTIZACION, numero_linea: int("Número de línea (1 = primera).") }, ["numero_linea"]),
    annotations: { readOnlyHint: false, destructiveHint: false },
    run: async (args, ctx) => {
      const q = await resolveCotizacion(ctx, args);
      const idx = lineIndex(q, args.numero_linea);
      const lineas = lineasFromRow(q.lineas);
      const [removed] = lineas.splice(idx, 1);
      lineas.forEach((l, i) => (l.orden = i));
      return { ok: true, mensaje: `Línea ${idx + 1} (${removed.concepto}) eliminada.`, cotizacion: await saveCotizacion(ctx, q, {}, lineas) };
    },
  },
  {
    name: "crear_cotizacion",
    title: "Crear cotización",
    description:
      "Crea una cotización completa en una sola llamada. Puedes indicar cliente y productos por nombre; " +
      "precio, unidad e IVA se toman del catálogo. Folio, vigencia (7 días) y textos por defecto se aplican como en la app. " +
      `Devuelve folio y totales calculados. ${PDF_NOTE}`,
    permiso: "escritura",
    inputSchema: obj(COTIZACION_FIELDS, ["lineas"]),
    annotations: { readOnlyHint: false, destructiveHint: false },
    run: async (args, ctx) => ({ ok: true, mensaje: "Cotización creada.", cotizacion: await saveCotizacion(ctx, null, args) }),
  },
  {
    name: "actualizar_cotizacion",
    title: "Actualizar cotización",
    description: "Edita una cotización por id o folio. Solo envía lo que cambia; si envías 'lineas' se reemplazan todas. Los totales se recalculan.",
    permiso: "escritura",
    inputSchema: obj({ ...REF_COTIZACION, ...COTIZACION_FIELDS }),
    annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const current = await resolveCotizacion(ctx, args);
      const { id: _i, folio: _f, ...rest } = args;
      if (has(args, "folio") && isUuid(args.id)) (rest as any).folio = args.folio; // renombrar folio
      return { ok: true, mensaje: "Cotización actualizada.", cotizacion: await saveCotizacion(ctx, current, rest) };
    },
  },
  {
    name: "duplicar_cotizacion",
    title: "Duplicar cotización",
    description: "Crea una copia en borrador con nuevo folio y fechas de hoy. Opcionalmente para otro cliente.",
    permiso: "escritura",
    inputSchema: obj({
      ...REF_COTIZACION,
      cliente_id: id("Cliente para la copia (opcional)"),
      cliente: str("Nombre del cliente para la copia (opcional)."),
    }),
    annotations: { readOnlyHint: false, destructiveHint: false },
    run: async (args, ctx) => {
      const source = await resolveCotizacion(ctx, args);
      const copy = {
        ...source,
        id: null, folio: "", estatus: "borrador", fecha_emision: "", fecha_vencimiento: "",
        deposito_parcial: 0,
      };
      const overrides: Record<string, any> = {};
      if (has(args, "cliente_id")) overrides.cliente_id = args.cliente_id;
      if (has(args, "cliente")) overrides.cliente = args.cliente;
      // base sin id => se guarda como nueva conservando textos y líneas
      const saved = await saveCotizacion(ctx, { ...copy, id: undefined }, overrides);
      return { ok: true, mensaje: `Cotización duplicada desde ${source.folio}.`, cotizacion: saved };
    },
  },
  {
    name: "cambiar_estatus_cotizacion",
    title: "Cambiar estatus de cotización",
    description: "Cambia el estatus: borrador, enviada, aprobada, rechazada o pagada.",
    permiso: "escritura",
    inputSchema: obj({ ...REF_COTIZACION, estatus: enumOf(ESTATUS, "Nuevo estatus.") }, ["estatus"]),
    annotations: { readOnlyHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const q = await resolveCotizacion(ctx, args);
      const estatus = oneOf(args.estatus, ESTATUS, "estatus");
      if (estatus === "pagada") await ctx.call("mark_cotizacion_pagada", { p_id: q.id });
      else {
        if (q.estatus === "pagada") await ctx.call("desmarcar_cotizacion_pagada", { p_id: q.id });
        await ctx.call("update_cotizacion_status", { p_id: q.id, p_status: estatus });
      }
      const updated = await ctx.call("api_get_cotizacion", { p_id: q.id });
      return { ok: true, folio: updated.folio, estatus: updated.estatus, saldo_total: n(updated.saldo_total) };
    },
  },
  {
    name: "marcar_cotizacion_pagada",
    title: "Marcar cotización como pagada",
    description: "Marca la cotización como pagada (igual que el botón de la app).",
    permiso: "escritura",
    inputSchema: obj(REF_COTIZACION),
    annotations: { readOnlyHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const q = await resolveCotizacion(ctx, args);
      await ctx.call("mark_cotizacion_pagada", { p_id: q.id });
      const updated = await ctx.call("api_get_cotizacion", { p_id: q.id });
      return { ok: true, folio: updated.folio, estatus: updated.estatus, pagado_total: n(updated.pagado_total), saldo_total: n(updated.saldo_total) };
    },
  },
  {
    name: "desmarcar_cotizacion_pagada",
    title: "Quitar marca de pagada",
    description: "Revierte el pago de una cotización marcada como pagada.",
    permiso: "escritura",
    inputSchema: obj(REF_COTIZACION),
    annotations: { readOnlyHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const q = await resolveCotizacion(ctx, args);
      await ctx.call("desmarcar_cotizacion_pagada", { p_id: q.id });
      const updated = await ctx.call("api_get_cotizacion", { p_id: q.id });
      return { ok: true, folio: updated.folio, estatus: updated.estatus, saldo_total: n(updated.saldo_total) };
    },
  },
  {
    name: "eliminar_cotizacion",
    title: "Eliminar cotización",
    description: "Elimina una cotización de forma permanente.",
    permiso: "eliminacion",
    inputSchema: obj(REF_COTIZACION),
    annotations: { readOnlyHint: false, destructiveHint: true },
    run: async (args, ctx) => {
      const q = await resolveCotizacion(ctx, args);
      await ctx.call("delete_cotizacion", { p_id: q.id });
      return { ok: true, mensaje: `Cotización ${q.folio} eliminada.` };
    },
  },
];

// -----------------------------------------------------------------------------
// Ingresos, gastos y sus categorías
// -----------------------------------------------------------------------------
const RECURRENCIA_FIELDS = {
  recurrente: bool("Si es recurrente."),
  recurrencia: enumOf(RECURRENCIAS, "Frecuencia de la recurrencia."),
  fecha_inicio: date("Inicio de la recurrencia (por defecto la fecha del movimiento)"),
  dias_semana: DIAS_SEMANA,
};

const INGRESO_FIELDS = {
  titulo: str("Título del ingreso."),
  monto: num("Monto."),
  fecha: date("Fecha (por defecto hoy)"),
  metodo_pago: enumOf(METODOS_PAGO, "Método de pago (por defecto transferencia)."),
  categoria_id: id("Categoría de ingreso"),
  cliente_id: id("Cliente relacionado"),
  cliente: str("Nombre del cliente (alternativa a cliente_id)."),
  cotizacion_id: id("Cotización relacionada"),
  cotizacion_folio: str("Folio de la cotización relacionada (alternativa a cotizacion_id)."),
  referencia: str("Referencia / número de operación."),
  notas: str("Notas."),
  icon_key: str("Ícono (opcional)."),
  ...RECURRENCIA_FIELDS,
};

const GASTO_FIELDS = {
  titulo: str("Título del gasto."),
  monto: num("Monto."),
  fecha: date("Fecha (por defecto hoy)"),
  descripcion: str("Descripción."),
  categoria_id: id("Categoría de gasto"),
  proveedor_id: id("Proveedor relacionado"),
  proveedor: str("Nombre del proveedor (alternativa a proveedor_id)."),
  referencia: str("Referencia / factura."),
  notas: str("Notas."),
  icon_key: str("Ícono (opcional)."),
  ...RECURRENCIA_FIELDS,
};

function recurrence(args: Record<string, any>, base: any, fecha: string) {
  const recurrente = has(args, "recurrente") ? Boolean(args.recurrente) : Boolean(base?.recurrente);
  const recurrencia = recurrente
    ? oneOf(has(args, "recurrencia") ? args.recurrencia : base?.recurrencia, RECURRENCIAS, "recurrencia", "cadaMes")
    : "ninguna";
  if (recurrente && recurrencia === "ninguna") throw new ToolError("Indica una recurrencia distinta de 'ninguna' para un movimiento recurrente.");
  const inicio = has(args, "fecha_inicio") ? isoDate(args.fecha_inicio, "fecha_inicio") : s(base?.fecha_inicio).slice(0, 10) || fecha;
  const dias = recurrencia === "diasDeLaSemana"
    ? weekdays(has(args, "dias_semana") ? args.dias_semana : base?.dias_semana)
    : [];
  if (recurrencia === "diasDeLaSemana" && dias.length === 0) throw new ToolError("Indica dias_semana para la recurrencia 'diasDeLaSemana'.");
  return { recurrente, recurrencia, fecha_inicio: recurrente ? asTimestamp(inicio) : null, dias_semana: dias };
}

async function ingresoPayload(ctx: ToolContext, base: any, args: Record<string, any>) {
  const pick = (k: string, fallback: unknown) => (has(args, k) ? args[k] : fallback);
  const fecha = has(args, "fecha") ? isoDate(args.fecha, "fecha") : s(base?.fecha).slice(0, 10) || await todayFor(ctx);
  let clienteId = uuidOrNull(base?.cliente_id);
  if (has(args, "cliente_id") || has(args, "cliente")) clienteId = (await resolveCliente(ctx, args))?.id ?? null;
  let cotizacionId = uuidOrNull(base?.cotizacion_id);
  if (has(args, "cotizacion_id") || has(args, "cotizacion_folio")) {
    const ref = s(args.cotizacion_id) || s(args.cotizacion_folio);
    cotizacionId = ref ? (await resolveCotizacion(ctx, isUuid(ref) ? { id: ref } : { folio: ref })).id : null;
  }
  const monto = n(pick("monto", base?.monto));
  if (monto <= 0) throw new ToolError("El monto debe ser mayor a 0.");
  return {
    ...(base?.id ? { id: base.id } : {}),
    titulo: s(pick("titulo", base?.titulo)),
    ingreso_categoria_id: uuidOrNull(pick("categoria_id", base?.ingreso_categoria_id)),
    cliente_id: clienteId,
    cotizacion_id: cotizacionId,
    monto,
    metodo_pago: oneOf(pick("metodo_pago", base?.metodo_pago), METODOS_PAGO, "metodo_pago", "transferencia"),
    fecha: asTimestamp(fecha),
    referencia: s(pick("referencia", base?.referencia)),
    notas: s(pick("notas", base?.notas)),
    icon_key: s(pick("icon_key", base?.icon_key)) || "wallet",
    gasto_fuente_id: uuidOrNull(base?.gasto_fuente_id),
    gasto_fuente_nombre_snapshot: s(base?.gasto_fuente_nombre) || null,
    ...recurrence(args, base, fecha),
  };
}

async function gastoPayload(ctx: ToolContext, base: any, args: Record<string, any>) {
  const pick = (k: string, fallback: unknown) => (has(args, k) ? args[k] : fallback);
  const fecha = has(args, "fecha") ? isoDate(args.fecha, "fecha") : s(base?.fecha).slice(0, 10) || await todayFor(ctx);
  let proveedorId = uuidOrNull(base?.proveedor_id);
  let proveedorNombre = s(base?.proveedor_nombre);
  if (has(args, "proveedor_id") || has(args, "proveedor")) {
    const prov = await resolveProveedor(ctx, args);
    proveedorId = prov?.id ?? null;
    proveedorNombre = s(prov?.nombre);
  }
  const monto = n(pick("monto", base?.monto));
  if (monto <= 0) throw new ToolError("El monto debe ser mayor a 0.");
  return {
    ...(base?.id ? { id: base.id } : {}),
    titulo: s(pick("titulo", base?.titulo)),
    gasto_categoria_id: uuidOrNull(pick("categoria_id", base?.gasto_categoria_id)),
    monto,
    fecha: asTimestamp(fecha),
    descripcion: s(pick("descripcion", base?.descripcion)),
    proveedor_id: proveedorId,
    proveedor_nombre: proveedorNombre,
    referencia: s(pick("referencia", base?.referencia)),
    notas: s(pick("notas", base?.notas)),
    icon_key: s(pick("icon_key", base?.icon_key)) || "receipt",
    ...recurrence(args, base, fecha),
  };
}

const MOV_FILTERS = {
  desde: date("Desde"),
  hasta: date("Hasta"),
  categoria_id: id("Filtrar por categoría"),
  busqueda: str("Texto en título, notas o referencia."),
  limite: LIMITE,
};

function movementList(kind: "ingreso" | "gasto"): ToolDef {
  const listOp = kind === "ingreso" ? "list_ingresos" : "list_gastos";
  const processOp = kind === "ingreso" ? "process_recurrent_ingresos" : "process_recurrent_gastos";
  const catKey = kind === "ingreso" ? "ingreso_categoria_id" : "gasto_categoria_id";
  return {
    name: `listar_${kind}s`,
    title: `Listar ${kind}s`,
    description: `Lista ${kind}s (más recientes primero) con filtros por fecha, categoría${kind === "ingreso" ? ", cliente o cotización" : " o proveedor"}. Incluye la suma del resultado.`,
    permiso: "lectura",
    inputSchema: obj(kind === "ingreso"
      ? { ...MOV_FILTERS, cliente_id: id("Filtrar por cliente"), cotizacion_id: id("Filtrar por cotización") }
      : { ...MOV_FILTERS, proveedor_id: id("Filtrar por proveedor") }),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => {
      // La app genera los movimientos recurrentes pendientes antes de listar.
      if (ctx.can("escritura")) { try { await ctx.call(processOp); } catch { /* opcional */ } }
      let rows: any[] = (await ctx.call(listOp)) ?? [];
      rows = rows.filter((r) => inRange(r.fecha, args.desde, args.hasta));
      if (args.categoria_id) rows = rows.filter((r) => r[catKey] === args.categoria_id);
      if (args.cliente_id) rows = rows.filter((r) => r.cliente_id === args.cliente_id);
      if (args.cotizacion_id) rows = rows.filter((r) => r.cotizacion_id === args.cotizacion_id);
      if (args.proveedor_id) rows = rows.filter((r) => r.proveedor_id === args.proveedor_id);
      if (args.busqueda) rows = rows.filter((r) => matchesText(r, s(args.busqueda), ["titulo", "notas", "referencia", "descripcion", "proveedor_nombre"]));
      rows.sort((a, b) => s(b.fecha).localeCompare(s(a.fecha)));
      const suma = round2(rows.reduce((a, r) => a + n(r.monto), 0));
      return { suma, ...page(rows, args.limite) };
    },
  };
}

function movementTools(kind: "ingreso" | "gasto"): ToolDef[] {
  const listOp = kind === "ingreso" ? "list_ingresos" : "list_gastos";
  const upsertOp = kind === "ingreso" ? "upsert_ingreso" : "upsert_gasto";
  const deleteOp = kind === "ingreso" ? "delete_ingreso" : "delete_gasto";
  const fields = kind === "ingreso" ? INGRESO_FIELDS : GASTO_FIELDS;
  const build = kind === "ingreso" ? ingresoPayload : gastoPayload;
  const Cap = kind === "ingreso" ? "Ingreso" : "Gasto";
  return [
    movementList(kind),
    {
      name: `crear_${kind}`,
      title: `Registrar ${kind}`,
      description: `Registra un ${kind} con todos los campos del formulario, incluida la recurrencia.`,
      permiso: "escritura",
      inputSchema: obj(fields, ["monto"]),
      annotations: { readOnlyHint: false, destructiveHint: false },
      run: async (args, ctx) => {
        const payload = await build(ctx, null, args);
        const newId = await ctx.call(upsertOp, { p_payload: payload });
        return { ok: true, mensaje: `${Cap} registrado.`, id: newId, [kind]: compact(payload) };
      },
    },
    {
      name: `actualizar_${kind}`,
      title: `Actualizar ${kind}`,
      description: `Edita un ${kind}. Solo envía los campos que cambian.`,
      permiso: "escritura",
      inputSchema: obj({ id: id(`Id del ${kind}`), ...fields }, ["id"]),
      annotations: { readOnlyHint: false, destructiveHint: false, idempotentHint: true },
      run: async (args, ctx) => {
        const current = await findIn(ctx, listOp, requireArg(args, "id"), {}, Cap);
        const payload = await build(ctx, current, args);
        await ctx.call(upsertOp, { p_payload: payload });
        return { ok: true, mensaje: `${Cap} actualizado.`, [kind]: compact(payload) };
      },
    },
    {
      name: `eliminar_${kind}`,
      title: `Eliminar ${kind}`,
      description: `Elimina un ${kind} de forma permanente.`,
      permiso: "eliminacion",
      inputSchema: obj({ id: id(`Id del ${kind}`) }, ["id"]),
      annotations: { readOnlyHint: false, destructiveHint: true },
      run: async (args, ctx) => {
        await ctx.call(deleteOp, { p_id: requireArg(args, "id") });
        return { ok: true, mensaje: `${Cap} eliminado.` };
      },
    },
  ];
}

function categoryTools(kind: "ingreso" | "gasto"): ToolDef[] {
  const label = `categoría de ${kind}`;
  return [
    {
      name: `listar_categorias_${kind}`,
      title: `Listar categorías de ${kind}`,
      description: `Lista las categorías de ${kind}s con su id.`,
      permiso: "lectura",
      inputSchema: obj({}),
      annotations: { readOnlyHint: true },
      run: async (_args, ctx) => compact((await ctx.call(`list_${kind}_categorias`)) ?? []),
    },
    {
      name: `crear_categoria_${kind}`,
      title: `Crear ${label}`,
      description: `Crea una ${label}.`,
      permiso: "escritura",
      inputSchema: obj({ nombre: str("Nombre."), descripcion: str("Descripción.") }, ["nombre"]),
      annotations: { readOnlyHint: false },
      run: async (args, ctx) => {
        const newId = await ctx.call(`upsert_${kind}_categoria`, { p_nombre: requireArg(args, "nombre"), p_descripcion: s(args.descripcion) });
        return { ok: true, id: newId, nombre: s(args.nombre) };
      },
    },
    {
      name: `actualizar_categoria_${kind}`,
      title: `Actualizar ${label}`,
      description: `Renombra o cambia la descripción de una ${label}.`,
      permiso: "escritura",
      inputSchema: obj({ id: id("Id de la categoría"), nombre: str("Nombre."), descripcion: str("Descripción.") }, ["id"]),
      annotations: { readOnlyHint: false, idempotentHint: true },
      run: async (args, ctx) => {
        const rows: any[] = (await ctx.call(`list_${kind}_categorias`)) ?? [];
        const current = rows.find((r) => r.id === args.id);
        if (!current) throw new ToolError(`Categoría no encontrada: ${s(args.id)}.`);
        await ctx.call(`update_${kind}_categoria`, {
          p_id: current.id,
          p_nombre: has(args, "nombre") ? s(args.nombre) : s(current.nombre),
          p_descripcion: has(args, "descripcion") ? s(args.descripcion) : s(current.descripcion),
        });
        return { ok: true, mensaje: "Categoría actualizada." };
      },
    },
    {
      name: `eliminar_categoria_${kind}`,
      title: `Eliminar ${label}`,
      description: `Elimina una ${label}.`,
      permiso: "eliminacion",
      inputSchema: obj({ id: id("Id de la categoría") }, ["id"]),
      annotations: { readOnlyHint: false, destructiveHint: true },
      run: async (args, ctx) => {
        await ctx.call(`delete_${kind}_categoria`, { p_id: requireArg(args, "id") });
        return { ok: true, mensaje: "Categoría eliminada." };
      },
    },
  ];
}

const gastosRecurrentesTool: ToolDef = {
  name: "listar_gastos_recurrentes",
  title: "Listar gastos recurrentes",
  description: "Lista las plantillas de gastos recurrentes (frecuencia, próxima fecha, monto).",
  permiso: "lectura",
  inputSchema: obj({ limite: LIMITE }),
  annotations: { readOnlyHint: true },
  run: async (args, ctx) => page((await ctx.call("list_gastos_recurrentes")) ?? [], args.limite),
};

// -----------------------------------------------------------------------------
// Recordatorios
// -----------------------------------------------------------------------------
const RECORDATORIO_FIELDS = {
  nombre: str("Título del recordatorio."),
  descripcion: str("Descripción."),
  fecha: date("Fecha del recordatorio"),
  recurrente: bool("Si se repite."),
  recurrencia: enumOf(RECURRENCIAS, "Frecuencia."),
  fecha_inicio: date("Inicio de la recurrencia (por defecto la fecha)"),
  fecha_fin: date("Fin de la recurrencia (opcional)"),
  dias_semana: DIAS_SEMANA,
  cliente_id: id("Cliente relacionado"),
  cliente: str("Nombre del cliente (alternativa a cliente_id)."),
  cotizacion_id: id("Cotización relacionada"),
  cotizacion_folio: str("Folio de la cotización relacionada."),
  activo: bool("Activo (por defecto true)."),
  icon_key: str("Ícono (opcional)."),
};

async function recordatorioPayload(ctx: ToolContext, base: any, args: Record<string, any>) {
  const pick = (k: string, fallback: unknown) => (has(args, k) ? args[k] : fallback);
  const fecha = has(args, "fecha") ? isoDate(args.fecha, "fecha") : s(base?.fecha).slice(0, 10) || await todayFor(ctx);
  let clienteId = uuidOrNull(base?.cliente_id);
  let clienteNombre = s(base?.cliente_nombre_snapshot);
  if (has(args, "cliente_id") || has(args, "cliente")) {
    const c = await resolveCliente(ctx, args);
    clienteId = c?.id ?? null;
    clienteNombre = s(c?.nombre || c?.empresa);
  }
  let cotizacionId = uuidOrNull(base?.cotizacion_id);
  if (has(args, "cotizacion_id") || has(args, "cotizacion_folio")) {
    const ref = s(args.cotizacion_id) || s(args.cotizacion_folio);
    cotizacionId = ref ? (await resolveCotizacion(ctx, isUuid(ref) ? { id: ref } : { folio: ref })).id : null;
  }
  const recurrente = has(args, "recurrente") ? Boolean(args.recurrente) : s(base?.frecuencia || "ninguna") !== "ninguna";
  const frecuencia = recurrente
    ? oneOf(has(args, "recurrencia") ? args.recurrencia : base?.frecuencia, RECURRENCIAS, "recurrencia", "cadaSemana")
    : "ninguna";
  const dias = frecuencia === "diasDeLaSemana" ? weekdays(pick("dias_semana", base?.dias_semana)) : [];
  if (frecuencia === "diasDeLaSemana" && dias.length === 0) throw new ToolError("Indica dias_semana para 'diasDeLaSemana'.");
  const inicio = has(args, "fecha_inicio") ? isoDate(args.fecha_inicio, "fecha_inicio") : s(base?.fecha_inicio).slice(0, 10) || fecha;
  const finRaw = pick("fecha_fin", base?.fecha_fin);
  return {
    ...(base?.id ? { id: base.id } : {}),
    cliente_id: clienteId,
    cliente_nombre_snapshot: clienteNombre,
    cotizacion_id: cotizacionId,
    nombre: s(pick("nombre", base?.nombre)),
    descripcion: s(pick("descripcion", base?.descripcion)),
    fecha: `${fecha}T00:00:00`,
    fecha_inicio: `${inicio}T00:00:00`,
    fecha_fin: s(finRaw) ? `${isoDate(finRaw, "fecha_fin")}T00:00:00` : null,
    frecuencia,
    activo: Boolean(pick("activo", base?.activo ?? true)),
    icon_key: s(pick("icon_key", base?.icon_key)) || "bell",
    dias_semana: dias,
  };
}

const recordatorioTools: ToolDef[] = [
  {
    name: "listar_recordatorios",
    title: "Listar recordatorios",
    description: "Lista recordatorios con filtros por fecha, cliente y estado.",
    permiso: "lectura",
    inputSchema: obj({
      desde: date("Desde"), hasta: date("Hasta"), cliente_id: id("Filtrar por cliente"),
      solo_activos: bool("Excluir inactivos."), busqueda: str("Texto en título o descripción."), limite: LIMITE,
    }),
    annotations: { readOnlyHint: true },
    run: async (args, ctx) => {
      let rows: any[] = (await ctx.call("list_recordatorios")) ?? [];
      rows = rows.filter((r) => inRange(r.fecha, args.desde, args.hasta));
      if (args.cliente_id) rows = rows.filter((r) => r.cliente_id === args.cliente_id);
      if (args.solo_activos) rows = rows.filter((r) => r.activo !== false);
      if (args.busqueda) rows = rows.filter((r) => matchesText(r, s(args.busqueda), ["nombre", "descripcion", "cliente_nombre_snapshot"]));
      rows.sort((a, b) => s(a.fecha).localeCompare(s(b.fecha)));
      return page(rows, args.limite);
    },
  },
  {
    name: "crear_recordatorio",
    title: "Crear recordatorio",
    description: "Crea un recordatorio (único o recurrente), opcionalmente ligado a un cliente o cotización.",
    permiso: "escritura",
    inputSchema: obj(RECORDATORIO_FIELDS, ["nombre", "fecha"]),
    annotations: { readOnlyHint: false, destructiveHint: false },
    run: async (args, ctx) => {
      requireArg(args, "nombre");
      const payload = await recordatorioPayload(ctx, null, args);
      const newId = await ctx.call("upsert_recordatorio", { p_payload: payload });
      return { ok: true, mensaje: "Recordatorio creado.", id: newId, recordatorio: compact(payload) };
    },
  },
  {
    name: "actualizar_recordatorio",
    title: "Actualizar recordatorio",
    description: "Edita un recordatorio. Solo envía los campos que cambian.",
    permiso: "escritura",
    inputSchema: obj({ id: id("Id del recordatorio"), ...RECORDATORIO_FIELDS }, ["id"]),
    annotations: { readOnlyHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const current = await findIn(ctx, "list_recordatorios", requireArg(args, "id"), {}, "Recordatorio");
      const payload = await recordatorioPayload(ctx, current, args);
      await ctx.call("upsert_recordatorio", { p_payload: payload });
      return { ok: true, mensaje: "Recordatorio actualizado.", recordatorio: compact(payload) };
    },
  },
  {
    name: "eliminar_recordatorio",
    title: "Eliminar recordatorio",
    description: "Elimina un recordatorio.",
    permiso: "eliminacion",
    inputSchema: obj({ id: id("Id del recordatorio") }, ["id"]),
    annotations: { readOnlyHint: false, destructiveHint: true },
    run: async (args, ctx) => {
      await ctx.call("delete_recordatorio", { p_id: requireArg(args, "id") });
      return { ok: true, mensaje: "Recordatorio eliminado." };
    },
  },
];

// -----------------------------------------------------------------------------
// Empresa, equipo y perfil
// -----------------------------------------------------------------------------
const EMPRESA_FIELDS = {
  nombre_comercial: str("Nombre comercial."),
  nombre_fiscal: str("Razón social."),
  rfc: str("RFC."),
  telefono: str("Teléfono."),
  correo: str("Correo."),
  sitio_web: str("Sitio web."),
  direccion: str("Dirección completa en una línea."),
  calle: str("Calle y número."),
  apartamento_suite: str("Interior / suite."),
  ciudad: str("Ciudad."),
  estado_provincia: str("Estado."),
  codigo_postal: str("Código postal."),
  pais: str("País."),
  logo_url: str("URL pública del logo."),
};

const empresaTools: ToolDef[] = [
  {
    name: "cotimax_contexto",
    title: "Contexto de Cotimax",
    description:
      "Llama esto primero. Devuelve usuario, empresa, moneda, tasas de impuesto disponibles, permisos de esta API key, " +
      "la fecha de hoy y los valores válidos de cada lista (estatus, métodos de pago, recurrencias...).",
    permiso: "lectura",
    inputSchema: obj({}),
    annotations: { readOnlyHint: true },
    run: async (_args, ctx) => {
      const [usuario, empresa] = await Promise.all([ctx.call("get_usuario_actual"), getEmpresa(ctx)]);
      return {
        fecha_hoy: await todayFor(ctx),
        api_key: { nombre: ctx.key.nombre, permisos: ctx.key.permisos },
        usuario: compact({ nombre: usuario?.nombre, correo: usuario?.correo, rol: usuario?.rol }),
        empresa: compact({
          nombre_comercial: empresa?.nombre_comercial,
          nombre_fiscal: empresa?.nombre_fiscal,
          rfc: empresa?.rfc,
          moneda: empresa?.localizacion?.moneda,
          zona_horaria: empresa?.localizacion?.huso_horario,
        }),
        tasas_impuesto: await tasasEmpresa(ctx),
        tasa_predeterminada_id: s(empresa?.impuestos?.tasa_predeterminada) || undefined,
        catalogos: {
          estatus_cotizacion: ESTATUS,
          tipos_descuento: TIPOS_DESCUENTO,
          metodos_pago: METODOS_PAGO,
          recurrencias: RECURRENCIAS,
          tipos_producto: ["producto", "servicio"],
          modos_precio: MODOS_PRECIO,
          tipos_componente: TIPOS_COMPONENTE,
          dias_semana: "1 = lunes ... 7 = domingo",
        },
      };
    },
  },
  {
    name: "obtener_empresa",
    title: "Obtener datos de la empresa",
    description: "Datos fiscales, de contacto, localización, impuestos y textos por defecto de la empresa.",
    permiso: "lectura",
    inputSchema: obj({}),
    annotations: { readOnlyHint: true },
    run: async (_args, ctx) => {
      const e = await getEmpresa(ctx);
      const out = compact(e);
      for (const k of ["notas_default", "notas_privadas_default", "terminos_default", "pie_pagina_default"]) {
        if (out[k]) out[k] = fromRichText(out[k]);
      }
      for (const k of ["diseno_quote", "color_primario", "color_secundario", "color_fondo", "color_neutro", "theme_seleccionado"]) delete out[k];
      return out;
    },
  },
  {
    name: "actualizar_datos_empresa",
    title: "Actualizar datos de la empresa",
    description: "Actualiza datos fiscales y de contacto de la empresa. Solo envía lo que cambia. (El diseño del PDF no se modifica.)",
    permiso: "administracion",
    inputSchema: obj(EMPRESA_FIELDS),
    annotations: { readOnlyHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      empresaCache = null;
      const current = await getEmpresa(ctx);
      const payload: Record<string, any> = {};
      for (const k of Object.keys(EMPRESA_FIELDS)) payload[k] = s(has(args, k) ? args[k] : current?.[k]);
      const touchedParts = ["calle", "apartamento_suite", "ciudad", "estado_provincia", "codigo_postal", "pais"].some((k) => has(args, k));
      if (!has(args, "direccion") && touchedParts) payload.direccion = joinAddress(payload) || payload.direccion;
      // El logo no viaja en los datos "ligeros": si no se cambia, no se envía
      // (update_empresa_datos_actual conserva el actual cuando falta la llave).
      if (!has(args, "logo_url")) delete payload.logo_url;
      await ctx.call("update_empresa_datos_actual", { p_payload: payload });
      empresaCache = null;
      return { ok: true, mensaje: "Datos de la empresa actualizados.", empresa: compact(payload) };
    },
  },
  {
    name: "listar_miembros",
    title: "Listar miembros del equipo",
    description: "Lista los usuarios de la empresa con su rol.",
    permiso: "lectura",
    inputSchema: obj({}),
    annotations: { readOnlyHint: true },
    run: async (_args, ctx) => compact((await ctx.call("list_miembros_empresa_actual")) ?? [], ["usuario_id"]),
  },
  {
    name: "invitar_miembro",
    title: "Invitar miembro",
    description: "Invita por correo a un usuario existente de Cotimax a unirse a la empresa.",
    permiso: "administracion",
    inputSchema: obj({ correo: str("Correo del usuario a invitar.") }, ["correo"]),
    annotations: { readOnlyHint: false },
    run: async (args, ctx) => ({
      ok: true,
      resultado: compact(await ctx.call("invite_usuario_by_email_to_current_empresa", { p_email: requireArg(args, "correo") })),
    }),
  },
  {
    name: "cambiar_rol_miembro",
    title: "Cambiar rol de miembro",
    description: "Cambia el rol de un miembro (admin o usuario).",
    permiso: "administracion",
    inputSchema: obj({ usuario_id: id("Id del usuario"), rol: enumOf(ROLES, "Nuevo rol.") }, ["usuario_id", "rol"]),
    annotations: { readOnlyHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      await ctx.call("update_miembro_rol_empresa_actual", {
        p_usuario_id: requireArg(args, "usuario_id"),
        p_rol: oneOf(args.rol, ROLES, "rol"),
      });
      return { ok: true, mensaje: "Rol actualizado." };
    },
  },
  {
    name: "actualizar_mi_nombre",
    title: "Actualizar mi nombre",
    description: "Cambia el nombre visible del usuario dueño de esta API key.",
    permiso: "administracion",
    inputSchema: obj({ nombre: str("Nuevo nombre.") }, ["nombre"]),
    annotations: { readOnlyHint: false, idempotentHint: true },
    run: async (args, ctx) => {
      const usuario = await ctx.call("get_usuario_actual");
      await ctx.call("update_usuario_actual", {
        p_payload: { nombre: requireArg(args, "nombre"), modo_oscuro: Boolean(usuario?.modo_oscuro) },
      });
      return { ok: true, mensaje: "Nombre actualizado." };
    },
  },
];

// -----------------------------------------------------------------------------
// Resumen financiero (lectura agregada para ahorrar llamadas)
// -----------------------------------------------------------------------------
const resumenTool: ToolDef = {
  name: "resumen_financiero",
  title: "Resumen financiero",
  description:
    "Resumen de un periodo en una sola llamada: ingresos, gastos, utilidad, cotizaciones por estatus, " +
    "saldo por cobrar y principales clientes. Por defecto el mes en curso.",
  permiso: "lectura",
  inputSchema: obj({ desde: date("Inicio del periodo"), hasta: date("Fin del periodo") }),
  annotations: { readOnlyHint: true },
  run: async (args, ctx) => {
    const hoy = await todayFor(ctx);
    const desde = args.desde ? isoDate(args.desde, "desde") : `${hoy.slice(0, 7)}-01`;
    const hasta = args.hasta ? isoDate(args.hasta, "hasta") : hoy;
    const [ingresos, gastos, cotizaciones, clientes] = await Promise.all([
      ctx.call("list_ingresos"), ctx.call("list_gastos"),
      ctx.call("list_cotizaciones", { p_query: "" }), ctx.call("list_clientes", { p_query: "" }),
    ]);
    const ing = (ingresos ?? []).filter((r: any) => inRange(r.fecha, desde, hasta));
    const gas = (gastos ?? []).filter((r: any) => inRange(r.fecha, desde, hasta));
    const cot = (cotizaciones ?? []).filter((r: any) => inRange(r.fecha_emision, desde, hasta));
    const sum = (rows: any[], k: string) => round2(rows.reduce((a, r) => a + n(r[k]), 0));
    const porEstatus: Record<string, { cantidad: number; monto: number }> = {};
    for (const q of cot) {
      const e = s(q.estatus) || "borrador";
      porEstatus[e] ??= { cantidad: 0, monto: 0 };
      porEstatus[e].cantidad++;
      porEstatus[e].monto = round2(porEstatus[e].monto + n(q.total));
    }
    const names = new Map((clientes ?? []).map((c: any) => [c.id, c.nombre || c.empresa]));
    const porCliente = new Map<string, number>();
    for (const r of ing) if (r.cliente_id) porCliente.set(r.cliente_id, (porCliente.get(r.cliente_id) ?? 0) + n(r.monto));
    const totalIng = sum(ing, "monto");
    const totalGas = sum(gas, "monto");
    return {
      periodo: { desde, hasta },
      ingresos: { total: totalIng, movimientos: ing.length },
      gastos: { total: totalGas, movimientos: gas.length },
      utilidad: round2(totalIng - totalGas),
      margen_porcentaje: totalIng > 0 ? round2((totalIng - totalGas) / totalIng * 100) : null,
      cotizaciones: { emitidas: cot.length, monto_total: sum(cot, "total"), por_estatus: porEstatus },
      por_cobrar: round2((cotizaciones ?? [])
        .filter((q: any) => ["enviada", "aprobada"].includes(q.estatus))
        .reduce((a: number, q: any) => a + n(q.saldo_total), 0)),
      top_clientes: [...porCliente.entries()].sort((a, b) => b[1] - a[1]).slice(0, 5)
        .map(([cid, monto]) => ({ cliente: names.get(cid) ?? cid, ingresos: round2(monto) })),
    };
  },
};

// -----------------------------------------------------------------------------
export const TOOLS: ToolDef[] = [
  ...empresaTools,
  ...clienteTools,
  ...proveedorTools,
  ...productoTools,
  ...materialTools,
  ...cotizacionTools,
  ...movementTools("ingreso"),
  ...categoryTools("ingreso"),
  ...movementTools("gasto"),
  gastosRecurrentesTool,
  ...categoryTools("gasto"),
  ...recordatorioTools,
  resumenTool,
];

export const SERVER_INSTRUCTIONS = [
  "Eres un operador de Cotimax (cotizaciones, clientes, productos, ingresos y gastos de una empresa mexicana).",
  "1) Llama cotimax_contexto una vez al inicio: empresa, tasas de IVA, fecha de hoy y tus permisos.",
  "2) Flujo de cotización (igual que en la app): buscar_productos devuelve 'para_cotizar' con lo que se autollena al elegir cada producto; " +
    "puedes cambiar precio_unitario, cantidad, unidad, descripción e IVA de cada línea.",
  "3) IVA: por línea con impuesto_porcentaje o tasa_impuesto; sobre el subtotal con impuesto_general. Consulta las tasas con listar_impuestos.",
  "4) Usa previsualizar_cotizacion para mostrar el desglose al usuario antes de guardar; luego crear_cotizacion en una sola llamada.",
  "5) Para cambios puntuales usa agregar_linea_cotizacion, actualizar_linea_cotizacion y eliminar_linea_cotizacion (numero_linea de obtener_cotizacion).",
  "6) Antes de crear un cliente o producto, búscalo para no duplicarlo. En actualizar_* envía solo lo que cambia.",
  "7) Montos en la moneda de la empresa (normalmente MXN). Fechas en AAAA-MM-DD.",
  "8) Las herramientas eliminar_* son permanentes: confirma con el usuario antes de usarlas.",
  "9) Para el PDF usa obtener_pdf_cotizacion: devuelve un enlace temporal; descarga el archivo desde esa URL.",
].join("\n");
