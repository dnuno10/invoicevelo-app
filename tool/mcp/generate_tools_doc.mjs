// Genera docs/mcp-herramientas.md a partir de las herramientas reales del MCP
// (supabase/functions/cotimax-mcp/tools.ts). Uso: node tool/mcp/generate_tools_doc.mjs
import { writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../../", import.meta.url));
const { TOOLS, SERVER_INSTRUCTIONS } = await import(`${root}supabase/functions/cotimax-mcp/tools.ts`);

const PERMISO = { lectura: "Lectura", escritura: "Escritura", eliminacion: "Eliminación", administracion: "Administración" };
const GROUPS = [
  ["Contexto e impuestos", /^(cotimax_contexto|resumen_financiero|listar_impuestos)$/],
  ["Clientes", /cliente/], ["Proveedores", /proveedor/], ["Productos", /producto/], ["Materiales", /material/],
  ["Cotizaciones", /cotizacion|folio/], ["Ingresos", /ingreso/], ["Gastos", /gasto/],
  ["Recordatorios", /recordatorio/], ["Empresa y equipo", /empresa|miembro|mi_nombre/],
];

function typeOf(schema) {
  if (schema.enum) return schema.enum.map((v) => `\`${v}\``).join(" \\| ");
  if (schema.type === "array") {
    const it = schema.items ?? {};
    return it.type === "object" ? "lista de objetos" : `lista de ${it.type ?? "valores"}`;
  }
  return schema.type ?? "";
}

function params(schema, indent = "") {
  const props = schema?.properties ?? {};
  const required = new Set(schema?.required ?? []);
  const lines = [];
  for (const [name, p] of Object.entries(props)) {
    const req = required.has(name) ? " **(obligatorio)**" : "";
    lines.push(`${indent}- \`${name}\` · ${typeOf(p)}${req} — ${(p.description ?? "").replace(/\n/g, " ")}`);
    if (p.type === "array" && p.items?.type === "object") lines.push(...params(p.items, indent + "  "));
  }
  return lines;
}

const used = new Set();
let md = `# Herramientas MCP de Cotimax

> Generado automáticamente desde \`supabase/functions/cotimax-mcp/tools.ts\` con
> \`node tool/mcp/generate_tools_doc.mjs\`. No lo edites a mano.
>
> **Muse no necesita este documento**: al conectarse por MCP recibe estas mismas
> herramientas y descripciones. Es una referencia para ti.

**Servidor:** \`https://eepbwpngzbdeisyxkhop.supabase.co/functions/v1/cotimax-mcp\`
**Autenticación:** \`Authorization: Bearer ctmx_…\` (API key de Configuración › Integraciones)
**Total:** ${TOOLS.length} herramientas. Cada API key solo ve las de los permisos que tenga.

## Instrucciones que Muse recibe al conectarse

${SERVER_INSTRUCTIONS.split("\n").map((l) => `> ${l}`).join("\n")}

## Índice

`;
const sections = [];
for (const [title, re] of GROUPS) {
  const tools = TOOLS.filter((t) => !used.has(t.name) && re.test(t.name));
  tools.forEach((t) => used.add(t.name));
  if (tools.length) sections.push([title, tools]);
}
const rest = TOOLS.filter((t) => !used.has(t.name));
if (rest.length) sections.push(["Otras", rest]);

for (const [title, tools] of sections) {
  md += `- **${title}:** ${tools.map((t) => `[\`${t.name}\`](#${t.name})`).join(", ")}\n`;
}
for (const [title, tools] of sections) {
  md += `\n## ${title}\n`;
  for (const t of tools) {
    md += `\n### ${t.name}\n\n**${t.title}** · permiso: ${PERMISO[t.permiso]}\n\n${t.description}\n\n`;
    const p = params(t.inputSchema);
    md += p.length ? `Parámetros:\n\n${p.join("\n")}\n` : "Sin parámetros.\n";
  }
}
writeFileSync(`${root}docs/mcp-herramientas.md`, md);
console.log(`docs/mcp-herramientas.md: ${TOOLS.length} herramientas, ${md.split("\n").length} líneas`);
