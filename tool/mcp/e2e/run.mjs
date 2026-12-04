// =============================================================================
// Pruebas de punta a punta del MCP de Cotimax contra un Postgres local con todas
// las migraciones. Primero: bash tool/mcp/e2e/setup.sh   Luego: node tool/mcp/e2e/run.mjs
// Habla con el servidor MCP igual que Muse (JSON-RPC) y genera PDFs reales.
// =============================================================================
import { spawn } from "node:child_process";
import { readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { homedir } from "node:os";

const ROOT = new URL("../../../", import.meta.url).pathname;
const E2E_HOME = process.env.E2E_HOME ?? `${homedir()}/.cache/cotimax-e2e`;
const env = Object.fromEntries(readFileSync(`${E2E_HOME}/env`, "utf8").trim().split("\n").map((l) => l.split("=")));
const keys = Object.fromEntries(readFileSync(`${E2E_HOME}/keys.env`, "utf8").trim().split("\n").map((l) => l.split("=")));
const imagescript = createRequire(`${E2E_HOME}/`)("imagescript");

globalThis.self ??= globalThis; // dart2js espera `self` (Deno ya lo define)
const { createHandler } = await import(`${ROOT}supabase/functions/cotimax-mcp/server.ts`);
const { generateQuotePdf, normalizeImage } = await import(`${ROOT}supabase/functions/_shared/pdf/pipeline.ts`);
const { withRetry, TransientError } = await import(`${ROOT}supabase/functions/_shared/supabase.ts`);

// --- RPC como PostgREST: select public.fn(params nombrados) como service_role
const q = (v) => "$x$" + v + "$x$";
// El SQL va por stdin: los logos en base64 no caben como argumento.
function sql(text) {
  return new Promise((resolve, reject) => {
    const p = spawn(env.PSQL, ["-h", "127.0.0.1", "-p", env.PORT, "-U", "postgres", "-d", "cotimax_test", "-tAq", "-v", "ON_ERROR_STOP=1", "-f", "-"]);
    let out = "", err = "";
    p.stdout.on("data", (d) => (out += d));
    p.stderr.on("data", (d) => (err += d));
    p.on("close", (code) => (code === 0 ? resolve(out.trim()) : reject(new Error(err))));
    p.stdin.end(text);
  });
}
let rpcFailures = 0; // inyección de fallas de red para probar reintentos
async function rpc(fn, params) {
  return await withRetry(async () => {
    if (rpcFailures > 0) { rpcFailures--; throw new TypeError("fetch failed (simulado)"); }
    const args = Object.entries(params).map(([k, v]) => `${k} => ${typeof v === "object" ? q(JSON.stringify(v)) + "::jsonb" : q(String(v))}`).join(", ");
    return JSON.parse(await sql(`set role service_role; select public.${fn}(${args});`));
  }, 4, 10);
}

// --- Storage en memoria y PDF por la misma tubería que la función cotimax-pdf
const storage = new Map();
let pdfRenders = 0;
const lastPdfCpu = { ms: 0 };
let pdfSteps = [];
// Igual que cotimax-mcp: si un paso solo prepara imágenes, se vuelve a pedir.
async function pdfStep(apiKey, cotizacionId) {
    const c = process.cpuUsage();
    const result = await generateQuotePdf({
      call: async (operacion, params = {}) => {
        const res = await rpc("api_execute", { p_api_key: apiKey, p_operacion: operacion, p_params: params });
        if (!res?.ok) throw new Error(res?.error);
        return res.data;
      },
      exists: async (p) => storage.has(p),
      download: async (p) => storage.get(p) ?? null,
      upload: async (p, bytes) => { storage.set(p, bytes); },
      imageLib: imagescript,
      splitAfterImagePrep: true,
    }, cotizacionId);
    const u = process.cpuUsage(c);
    pdfSteps.push({ cpu: (u.user + u.system) / 1000, preparando: !!result.preparando });
    if (result.generado) pdfRenders++;
    return result;
}
const services = {
  generatePdf: async (apiKey, cotizacionId) => {
    pdfSteps = [];
    for (let paso = 0; paso < 4; paso++) {
      const r = await pdfStep(apiKey, cotizacionId);
      if (!r.preparando) { lastPdfCpu.ms = Math.max(...pdfSteps.map((s) => s.cpu)); return r; }
    }
    throw new Error("No se pudo preparar el PDF");
  },
  signedUrl: async (p, secs, name) => storage.has(p) ? `https://x.supabase.co/storage/v1/object/sign/cotizaciones-pdf/${p}?token=t&download=${name}` : null,
};
const handle = createHandler(rpc, services);

let nextId = 1;
async function mcp(method, params, key = keys.RW) {
  const res = await handle(new Request("https://x.supabase.co/functions/v1/cotimax-mcp", {
    method: "POST",
    headers: { "content-type": "application/json", authorization: `Bearer ${key}` },
    body: JSON.stringify({ jsonrpc: "2.0", id: nextId++, method, params }),
  }));
  return { status: res.status, body: res.status === 202 ? null : await res.json() };
}
async function tool(name, args = {}, key) {
  const { body } = await mcp("tools/call", { name, arguments: args }, key);
  const text = body.result.content[0].text;
  return body.result.isError ? { error: text } : JSON.parse(text);
}
let fails = 0, passes = 0;
const check = (label, cond, extra = "") => {
  console.log(`${cond ? "✔" : "✘"} ${label}${extra ? "  → " + extra : ""}`);
  cond ? passes++ : fails++;
};
const section = (t) => console.log(`\n== ${t}`);

// =============================================================================
section("Protocolo");
const init = await mcp("initialize", { protocolVersion: "2025-06-18", capabilities: {}, clientInfo: { name: "e2e", version: "1" } });
check("initialize", init.body.result?.serverInfo?.name === "cotimax", init.body.result?.protocolVersion);
check("notifications/initialized → 202", (await mcp("notifications/initialized")).status === 202);
const all = (await mcp("tools/list", {})).body.result.tools;
check("tools/list (llave completa)", all.length > 60, `${all.length} herramientas`);
const ro = (await mcp("tools/list", {}, keys.RO)).body.result.tools;
check("tools/list (solo lectura) solo herramientas de lectura", ro.every((t) => t.annotations.readOnlyHint), `${ro.length} herramientas`);
const bad = await mcp("tools/list", {}, "ctmx_noexiste");
check("llave inválida → 401", bad.status === 401);

section("Contexto");
const ctx = await tool("cotimax_contexto");
check("cotimax_contexto", ctx.empresa?.nombre_comercial === "CardMax" && ctx.tasas_impuesto?.length === 2, `hoy=${ctx.fecha_hoy}`);

section("Clientes, proveedores, materiales, productos");
const c1 = await tool("crear_cliente", { nombre: "Hannah Kim", empresa: "Aevitas", correo: "hannah@aevitas.mx", calle: "Av. Reforma 222", ciudad: "CDMX", codigo_postal: "06600", pais: "México" });
check("crear_cliente (número automático + dirección armada)", c1.ok && c1.cliente.numero === "1" && c1.cliente.direccion.includes("Reforma"));
const c2 = await tool("crear_cliente", { nombre: "Luz Gutiérrez", empresa: "Aevitas Norte" });
check("segundo cliente número 2", c2.cliente?.numero === "2");
await tool("actualizar_cliente", { id: c1.id, telefono: "5512345678" });
const c1b = await tool("obtener_cliente", { id: c1.id });
check("actualizar_cliente parcial conserva demás campos", c1b.telefono === "5512345678" && c1b.correo === "hannah@aevitas.mx");
await tool("cambiar_estado_cliente", { id: c2.id, activo: false });
check("cambiar_estado_cliente + filtro activos", (await tool("buscar_clientes", { solo_activos: true })).total === 1);
const p1 = await tool("crear_proveedor", { nombre: "Plásticos del Norte" });
check("crear_proveedor", p1.ok);
const m1 = await tool("crear_material", { nombre: "Lámina PVC", tipo: "PVC", unidad_medida: "pieza", costo_unitario: 6.5, proveedor: "Plásticos del Norte" });
check("crear_material con proveedor por nombre", m1.ok && m1.material.proveedor_nombre === "Plásticos del Norte");
const pr = await tool("crear_producto", {
  nombre: "Tarjeta NFC PVC", descripcion: "Tarjeta NFC personalizada", precio_base: 45, unidad_medida: "pieza", tasa_impuesto_nombre: "IVA 16%",
  cantidad_predeterminada: 50, modo_precio: "Dinamico",
  componentes: [{ tipo: "Material", material_id: m1.id, cantidad: 1 }, { tipo: "Mano de obra", nombre: "Impresión", cantidad: 1, costo_unitario: 8 }],
  precios_por_rango: [{ cantidad_desde: 1, cantidad_hasta: 99, precio: 45 }, { cantidad_desde: 100, cantidad_hasta: 999, precio: 38 }],
});
check("crear_producto con componentes y rangos", pr.ok && pr.producto.componentes.length === 2 && pr.producto.componentes[0].costo_unitario === 6.5);
await tool("crear_producto", { nombre: "Diseño de arte", tipo: "servicio", precio_base: 800, unidad_medida: "servicio" });
const prUpd = await tool("actualizar_producto", { id: pr.producto.id, precio_base: 44 });
check("actualizar_producto parcial conserva componentes y rangos", prUpd.producto?.precio_base == 44 && prUpd.producto.componentes.length === 2);

section("Cotizaciones");
const cot = await tool("crear_cotizacion", { cliente: "Hannah", lineas: [{ producto: "Tarjeta NFC PVC", cantidad: 100, precio_unitario: 38 }, { producto: "Diseño de arte" }], descuento_tipo: "Porcentaje", descuento_valor: 10 });
const qv = cot.cotizacion;
check("crear_cotizacion por nombres: folio y totales", qv?.folio === "COT-0001" && qv.totales.total === 4748, JSON.stringify(qv?.totales ?? cot.error));
check("vigencia 7 días y textos de la empresa", qv && (new Date(qv.fecha_vencimiento) - new Date(qv.fecha_emision)) / 864e5 === 7 && qv.notas === "Gracias por su preferencia");
const upq = await tool("actualizar_cotizacion", { folio: "COT-0001", lineas: [{ producto: "Tarjeta NFC PVC", cantidad: 200, precio_unitario: 38 }] });
check("actualizar_cotizacion conserva el 10%", upq.cotizacion?.totales.descuento === 760 && upq.cotizacion?.totales.total === 8056);
const upq2 = await tool("actualizar_cotizacion", { folio: "COT-0001", impuesto_general: "16", ret_isr: true });
check("IVA general + retención ISR 1.25%", upq2.cotizacion?.totales.total === 9064.9);
const dup = await tool("duplicar_cotizacion", { folio: "COT-0001", cliente: "Luz" });
check("duplicar_cotizacion", dup.cotizacion?.folio === "COT-0002" && dup.cotizacion?.cliente?.nombre === "Luz Gutiérrez");
check("cambiar_estatus → enviada", (await tool("cambiar_estatus_cotizacion", { folio: "COT-0001", estatus: "enviada" })).estatus === "enviada");
const paid = await tool("marcar_cotizacion_pagada", { folio: "COT-0001" });
check("marcar_cotizacion_pagada", paid.estatus === "pagada" && paid.saldo_total === 0);
check("validación: depósito mayor al total", (await tool("crear_cotizacion", { cliente_id: c1.id, lineas: [{ concepto: "Envío", precio_unitario: 100 }], deposito_parcial: 500 })).error?.includes("depósito"));
check("cliente ambiguo devuelve candidatos", (await tool("crear_cotizacion", { cliente: "Aev", lineas: [{ concepto: "x", precio_unitario: 1 }] })).error?.includes("Candidatos"));
const imp = await tool("listar_impuestos");
check("listar_impuestos", imp.tasas?.length === 2);
const bp = await tool("buscar_productos", { busqueda: "nfc" });
check("buscar_productos con autollenado", bp.resultados?.[0]?.para_cotizar?.precio_unitario === 44 && bp.resultados[0].para_cotizar.impuesto_porcentaje === 16);
const nCot = (await tool("buscar_cotizaciones", {})).total;
const pv = await tool("previsualizar_cotizacion", { lineas: [{ concepto: "Servicio", cantidad: 2, precio_unitario: 1000 }], impuesto_general: "IVA 16%", descuento_tipo: "Cantidad", descuento_valor: 200 });
check("previsualizar: IVA general sobre subtotal y no guarda", pv.vista_previa?.totales?.total === 2088 && (await tool("buscar_cotizaciones", {})).total === nCot);
check("tasa inexistente se rechaza", (await tool("previsualizar_cotizacion", { lineas: [{ concepto: "x", precio_unitario: 1, tasa_impuesto: "IVA 99 x" }] })).error?.includes("Tasas disponibles"));
const det = await tool("crear_cotizacion", { cliente: "Hannah", descuento_tipo: "Porcentaje", descuento_valor: 10, lineas: [{ producto: "Tarjeta NFC PVC", cantidad: 100, precio_unitario: 38 }] });
const folioDet = det.cotizacion?.folio;
const add = await tool("agregar_linea_cotizacion", { folio: folioDet, producto: "Diseño de arte", precio_unitario: 500 });
check("agregar_linea_cotizacion conserva el %", add.cotizacion?.totales.total === 4478);
const edl = await tool("actualizar_linea_cotizacion", { folio: folioDet, numero_linea: 1, cantidad: 200, tasa_impuesto: "IVA 8% frontera" });
check("actualizar_linea_cotizacion", edl.cotizacion?.totales.total === 7898);
check("eliminar_linea_cotizacion", (await tool("eliminar_linea_cotizacion", { folio: folioDet, numero_linea: 2 })).cotizacion?.lineas?.length === 1);
check("no deja cotización sin líneas", (await tool("eliminar_linea_cotizacion", { folio: folioDet, numero_linea: 1 })).error?.includes("al menos una línea"));

section("Ingresos, gastos, recordatorios, empresa");
const cat = await tool("crear_categoria_ingreso", { nombre: "Ventas NFC" });
const ing = await tool("crear_ingreso", { titulo: "Anticipo", monto: 2000, categoria_id: cat.id, cliente: "Hannah", cotizacion_folio: "COT-0002" });
check("crear_ingreso ligado por folio", ing.ok, ing.error);
check("crear_gasto con proveedor", (await tool("crear_gasto", { titulo: "Compra PVC", monto: 1500, proveedor: "Plásticos del Norte" })).ok);
check("crear_gasto recurrente", (await tool("crear_gasto", { titulo: "Renta", monto: 9000, recurrente: true, recurrencia: "cadaMes" })).ok);
check("listar_ingresos con suma", (await tool("listar_ingresos", {})).suma >= 2000);
check("actualizar_ingreso parcial", (await tool("actualizar_ingreso", { id: ing.id, monto: 2500 })).ingreso?.monto === 2500);
check("crear_recordatorio por días de la semana", (await tool("crear_recordatorio", { nombre: "Seguimiento", fecha: "2026-12-01", cliente: "Luz", recurrente: true, recurrencia: "diasDeLaSemana", dias_semana: [1, 3, 5] })).ok);
check("resumen_financiero", (await tool("resumen_financiero", { desde: "2026-01-01", hasta: "2026-12-31" })).cotizaciones?.emitidas >= 2);

section("Robustez: idempotencia y reintentos");
const reqId = "e2e-idem-1";
const payload = { p_payload: { nombre: "Cliente Idempotente", activo: true } };
const r1 = await rpc("api_execute", { p_api_key: keys.RW, p_operacion: "upsert_cliente", p_params: payload, p_request_id: reqId });
const r2 = await rpc("api_execute", { p_api_key: keys.RW, p_operacion: "upsert_cliente", p_params: payload, p_request_id: reqId });
const count = Number(await sql("select count(*) from public.clientes where nombre = 'Cliente Idempotente'"));
check("misma escritura repetida NO se duplica", r1.ok && r2.repetida === true && r1.data === r2.data && count === 1, `clientes=${count}`);
rpcFailures = 2; // las 2 siguientes llamadas fallan por "red"
const conFallas = await tool("crear_cliente", { nombre: "Cliente Con Red Inestable" });
const cnt2 = Number(await sql("select count(*) from public.clientes where nombre = 'Cliente Con Red Inestable'"));
check("se recupera sola de fallas de red, sin duplicar", conFallas.ok && cnt2 === 1, `clientes=${cnt2}`);
let calls = 0;
const w = await withRetry(async () => { if (++calls < 3) throw new TransientError("503"); return "ok"; }, 4, 1);
check("withRetry reintenta errores pasajeros", w === "ok" && calls === 3);
calls = 0;
let threw = false;
try { await withRetry(async () => { calls++; throw new Error("negocio"); }, 4, 1); } catch { threw = true; }
check("withRetry NO reintenta errores de negocio", threw && calls === 1);

section("PDF");
const pdf1 = await tool("obtener_pdf_cotizacion", { folio: folioDet });
check("obtener_pdf_cotizacion genera y da enlace", pdf1.ok && pdf1.generado_ahora === true && pdf1.url?.includes("download=Cotizacion-"), pdf1.error);
const pdf2 = await tool("obtener_pdf_cotizacion", { folio: folioDet });
check("segunda llamada reutiliza el PDF", pdf2.generado_ahora === false && pdf2.url === pdf1.url && pdfRenders === 1);
await tool("actualizar_linea_cotizacion", { folio: folioDet, numero_linea: 1, cantidad: 250 });
check("si la cotización cambia, se regenera", (await tool("obtener_pdf_cotizacion", { folio: folioDet })).generado_ahora === true);
check("llave de solo lectura puede descargar el PDF", (await tool("obtener_pdf_cotizacion", { folio: folioDet }, keys.RO)).ok === true);

// Logo gigante (5000 px) guardado como data URL, igual que la app.
const { Image } = imagescript;
// Degradado + ruido + transparencia: comprime mal, como un logo/foto real pesado.
const huge = new Image(5000, 1250);
const bm = huge.bitmap;
for (let i = 0, p = 0; p < 5000 * 1250; p++, i += 4) {
  const x = p % 5000, y = (p / 5000) | 0, r = (Math.random() * 40) | 0;
  bm[i] = (x * 255 / 5000 + r) & 255; bm[i + 1] = (y * 255 / 1250 + r) & 255; bm[i + 2] = 200; bm[i + 3] = x < 300 ? 0 : 255;
}
const hugePng = await huge.encode(1);
const hugeDataUrl = "data:image/png;base64," + Buffer.from(hugePng).toString("base64");
await sql(`update public.empresas set logo_url = ${q(hugeDataUrl)}`);
const emp = await tool("obtener_empresa");
check("los datos de empresa ya no cargan el logo de MB", !("logo_url" in emp) && emp.tiene_logo === true, `logo base64=${(hugeDataUrl.length / 1024).toFixed(0)} KB`);
await tool("actualizar_linea_cotizacion", { folio: folioDet, numero_linea: 1, cantidad: 260 });
const big1 = await tool("obtener_pdf_cotizacion", { folio: folioDet });
const cpuFirst = lastPdfCpu.ms;
const stepsFirst = pdfSteps.map((s) => `${s.preparando ? "preparar" : "render"} ${s.cpu.toFixed(0)} ms`).join(" + ");
const pdfBytes = [...storage.entries()].filter(([k]) => k.endsWith(".pdf")).at(-1)[1];
check("PDF con logo de 5000 px: se genera", big1.ok && big1.generado_ahora === true, big1.error);
check("logo optimizado guardado en caché", [...storage.keys()].some((k) => k.includes("/logo-")));
await tool("actualizar_linea_cotizacion", { folio: folioDet, numero_linea: 1, cantidad: 270 });
await tool("obtener_pdf_cotizacion", { folio: folioDet });
const cpuCached = lastPdfCpu.ms;
check("primer PDF con logo gigante: cada invocación < 1 s de CPU", cpuFirst < 1000 && pdfSteps.length >= 1, `${stepsFirst} (límite Supabase 2000 ms por invocación)`);
check("con el logo en caché, el PDF cuesta poco CPU", cpuCached < 700, `${cpuCached.toFixed(0)} ms`);
check("PDF pequeño aun con logo gigante", pdfBytes.length < 400 * 1024, `${(pdfBytes.length / 1024).toFixed(0)} KB`);
await tool("actualizar_datos_empresa", { telefono: "8110000000" });
const logoAfter = await sql("select length(logo_url) from public.empresas");
check("actualizar_datos_empresa NO borra el logo", Number(logoAfter) === hugeDataUrl.length, `${logoAfter} caracteres`);
const svg = new TextEncoder().encode("<svg xmlns='http://www.w3.org/2000/svg'/>");
check("imagen ilegible (SVG) se omite sin romper", (await normalizeImage(imagescript, svg, 800)) === null);

section("Permisos y eliminación");
check("solo lectura no puede escribir", (await tool("crear_cliente", { nombre: "X" }, keys.RO)).error?.includes("permiso"));
check("eliminar_cotizacion", (await tool("eliminar_cotizacion", { folio: "COT-0002" })).ok);

console.log(`\n${passes} pasaron, ${fails} fallaron`);
process.exit(fails ? 1 : 0);
