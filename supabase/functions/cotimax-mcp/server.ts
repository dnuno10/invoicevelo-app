// =============================================================================
// Cotimax MCP · Protocolo (Streamable HTTP, JSON-RPC 2.0, sin estado)
// -----------------------------------------------------------------------------
// Independiente del runtime: usa Request/Response estándar, por lo que corre en
// Supabase Edge Functions (Deno) y también se puede probar en Node.
// =============================================================================

// deno-lint-ignore-file no-explicit-any
import {
  type KeyContext,
  type PdfServices,
  type Permiso,
  type Rpc,
  resetRequestCache,
  SERVER_INSTRUCTIONS,
  ToolError,
  type ToolContext,
  TOOLS,
} from "./tools.ts";

const SUPPORTED_VERSIONS = ["2025-06-18", "2025-03-26", "2024-11-05"];
const SERVER_INFO = { name: "cotimax", title: "Cotimax", version: "1.0.0" };

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "POST, GET, DELETE, OPTIONS",
  "Access-Control-Allow-Headers":
    "authorization, x-api-key, content-type, accept, mcp-session-id, mcp-protocol-version",
  "Access-Control-Expose-Headers": "mcp-session-id",
};

function json(body: unknown, status = 200, extra: Record<string, string> = {}) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8", ...CORS_HEADERS, ...extra },
  });
}

/** Acepta la llave en Authorization: Bearer, x-api-key o ?api_key= (último recurso). */
export function extractApiKey(req: Request): string {
  const auth = req.headers.get("authorization") ?? "";
  const bearer = /^Bearer\s+(.+)$/i.exec(auth)?.[1]?.trim() ?? "";
  if (bearer.startsWith("ctmx_")) return bearer;
  const header = req.headers.get("x-api-key")?.trim() ?? "";
  if (header) return header;
  const query = new URL(req.url).searchParams.get("api_key")?.trim() ?? "";
  if (query) return query;
  return bearer;
}

const rpcError = (id: unknown, code: number, message: string, data?: unknown) => ({
  jsonrpc: "2.0",
  id: id ?? null,
  error: data === undefined ? { code, message } : { code, message, data },
});

const rpcResult = (id: unknown, result: unknown) => ({ jsonrpc: "2.0", id, result });

export function createHandler(rpc: Rpc, services?: PdfServices) {
  async function loadKey(apiKey: string): Promise<KeyContext | string> {
    if (!apiKey) return "Falta la API key. Envíala en el encabezado Authorization: Bearer ctmx_...";
    const ctx = await rpc("api_key_context", { p_api_key: apiKey });
    if (!ctx?.ok) return ctx?.error ?? "API key inválida.";
    return {
      apiKey,
      apiKeyId: ctx.api_key_id,
      nombre: ctx.nombre,
      usuarioId: ctx.usuario_id,
      empresaId: ctx.empresa_id,
      empresaNombre: ctx.empresa_nombre ?? "",
      permisos: (ctx.permisos ?? []) as Permiso[],
    };
  }

  function toolContext(key: KeyContext): ToolContext {
    return {
      key,
      services,
      can: (permiso) => key.permisos.includes(permiso),
      call: async (operacion, params = {}) => {
        // Un id por operación: si la red falla y se reintenta, la base no la
        // ejecuta dos veces (idempotencia, migración 0055).
        const res = await rpc("api_execute", {
          p_api_key: key.apiKey,
          p_operacion: operacion,
          p_params: params,
          p_request_id: crypto.randomUUID(),
        });
        if (!res?.ok) throw new ToolError(res?.error ?? `Error al ejecutar ${operacion}.`);
        return res.data;
      },
    };
  }

  function visibleTools(key: KeyContext) {
    return TOOLS.filter((t) => key.permisos.includes(t.permiso)).map((t) => ({
      name: t.name,
      title: t.title,
      description: t.description,
      inputSchema: t.inputSchema,
      annotations: { title: t.title, openWorldHint: false, ...t.annotations },
    }));
  }

  async function handleMessage(msg: any, key: KeyContext): Promise<unknown | null> {
    const isNotification = msg?.id === undefined || msg?.id === null;
    if (!msg || msg.jsonrpc !== "2.0" || typeof msg.method !== "string") {
      return isNotification ? null : rpcError(msg?.id, -32600, "Solicitud JSON-RPC inválida.");
    }
    const { id, method, params } = msg;

    switch (method) {
      case "initialize": {
        const requested = params?.protocolVersion;
        const protocolVersion = SUPPORTED_VERSIONS.includes(requested) ? requested : SUPPORTED_VERSIONS[0];
        return rpcResult(id, {
          protocolVersion,
          capabilities: { tools: { listChanged: false } },
          serverInfo: SERVER_INFO,
          instructions:
            `${SERVER_INSTRUCTIONS}\nEmpresa conectada: ${key.empresaNombre || "(sin nombre)"}. ` +
            `Permisos de esta llave: ${key.permisos.join(", ")}.`,
        });
      }
      case "ping":
        return rpcResult(id, {});
      case "tools/list":
        return rpcResult(id, { tools: visibleTools(key) });
      case "resources/list":
        return rpcResult(id, { resources: [] });
      case "resources/templates/list":
        return rpcResult(id, { resourceTemplates: [] });
      case "prompts/list":
        return rpcResult(id, { prompts: [] });
      case "tools/call": {
        const name = params?.name;
        const tool = TOOLS.find((t) => t.name === name);
        if (!tool) return rpcError(id, -32602, `Herramienta desconocida: ${name}`);
        if (!key.permisos.includes(tool.permiso)) {
          return rpcResult(id, {
            content: [{ type: "text", text: `Esta API key no tiene el permiso "${tool.permiso}" necesario para ${name}.` }],
            isError: true,
          });
        }
        const args = params?.arguments && typeof params.arguments === "object" ? params.arguments : {};
        try {
          const data = await tool.run(args, toolContext(key));
          return rpcResult(id, { content: [{ type: "text", text: JSON.stringify(data) }] });
        } catch (err) {
          const message = err instanceof ToolError
            ? err.message
            : `Error inesperado: ${err instanceof Error ? err.message : String(err)}`;
          if (!(err instanceof ToolError)) console.error(`[cotimax-mcp] ${name}`, err);
          return rpcResult(id, { content: [{ type: "text", text: `Error: ${message}` }], isError: true });
        }
      }
      default:
        if (method.startsWith("notifications/")) return null;
        return isNotification ? null : rpcError(id, -32601, `Método no soportado: ${method}`);
    }
  }

  return async function handle(req: Request): Promise<Response> {
    if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS_HEADERS });

    if (req.method !== "POST") {
      // Servidor sin estado: no ofrece stream SSE por GET (permitido por la especificación).
      return json(
        { name: SERVER_INFO.name, version: SERVER_INFO.version, transport: "streamable-http", message: "Usa POST con JSON-RPC 2.0." },
        405,
        { Allow: "POST, OPTIONS" },
      );
    }

    resetRequestCache();

    let body: any;
    try {
      body = await req.json();
    } catch {
      return json(rpcError(null, -32700, "JSON inválido."), 400);
    }

    let key: KeyContext | string;
    try {
      key = await loadKey(extractApiKey(req));
    } catch (err) {
      console.error("[cotimax-mcp] api_key_context", err);
      return json(rpcError(null, -32603, "No se pudo validar la API key."), 500);
    }
    if (typeof key === "string") {
      return json(rpcError(Array.isArray(body) ? null : body?.id, -32001, key), 401, {
        "WWW-Authenticate": 'Bearer realm="cotimax"',
      });
    }

    const messages = Array.isArray(body) ? body : [body];
    const responses = [];
    for (const msg of messages) {
      const res = await handleMessage(msg, key);
      if (res) responses.push(res);
    }

    if (responses.length === 0) return new Response(null, { status: 202, headers: CORS_HEADERS });
    return json(Array.isArray(body) ? responses : responses[0]);
  };
}
