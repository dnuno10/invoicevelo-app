# Integración de Cotimax con Muse (MCP)

Con esta integración, Muse (o cualquier agente compatible con MCP) opera Cotimax
llamando herramientas en vez de navegar la app clic por clic. Por ejemplo, una
cotización completa se crea con **una sola llamada**:

```json
crear_cotizacion {
  "cliente": "Hannah Kim",
  "lineas": [{ "producto": "Tarjeta NFC PVC", "cantidad": 100 }],
  "descuento_tipo": "Porcentaje", "descuento_valor": 10
}
→ { "folio": "COT-0142", "total": 4748.00, ... }
```

## Cómo funciona

```
Muse ──(MCP + API key)──▶ Edge Function "cotimax-mcp" ──▶ public.api_execute()
                                                              │ valida llave y permiso
                                                              │ actúa como el dueño de la llave
                                                              ▼
                                          mismas funciones RPC que usa la app
                                          (upsert_cotizacion, list_clientes, ...)
```

- Todo vive en tu **mismo proyecto de Supabase** (`eepbwpngzbdeisyxkhop`).
- Cada llamada se ejecuta **como el usuario dueño de la API key**: se aplican las
  mismas reglas que en la app (aislamiento por empresa, roles, cálculo de
  totales, folios). Una llave nunca puede ver otra empresa.
- Solo se guarda el **hash** de cada llave; el texto completo se muestra una vez.
- Cada uso queda en la bitácora `api_key_logs` (operación, éxito/error, duración).

## Archivos

| Archivo | Qué es |
| --- | --- |
| `supabase/sql/0052_api_keys_mcp.sql` | Tablas, funciones y permisos. Listo para ejecutar. |
| `supabase/sql/0053_api_buscar_productos.sql` | Búsqueda de productos con datos de autollenado para cotizar. |
| `supabase/sql/0054_api_pdf_cotizacion.sql` | Datos para el PDF + bucket privado `cotizaciones-pdf`. |
| `supabase/sql/0055_api_robustez.sql` | Idempotencia (reintentos sin duplicar), empresa sin logo pesado, caché de imágenes. |
| `supabase/functions/cotimax-mcp/index.ts` | Entrada de la Edge Function. |
| `supabase/functions/cotimax-mcp/server.ts` | Protocolo MCP (Streamable HTTP / JSON-RPC). |
| `supabase/functions/cotimax-mcp/tools.ts` | Las 67 herramientas (todos los formularios). |
| `supabase/functions/cotimax-pdf/index.ts` | Función aislada que genera los PDF (un PDF pesado nunca afecta otras operaciones). |
| `supabase/functions/_shared/` | Código común: Supabase con reintentos, motor de PDF (`pdf/cotimax_pdf.js`), optimización de imágenes. |
| `tool/mcp/e2e/` | Pruebas de punta a punta (Postgres local + MCP + PDF). Ver sección *Pruebas*. |
| `lib/features/cotizaciones/application/quote_pdf_engine.dart` | Motor de diseño del PDF (Dart puro), compartido por la app y el servidor. |
| `tool/pdf/build_pdf_js.sh` | Compila ese motor a JavaScript para la Edge Function. |
| `lib/features/integraciones/…` | Pantalla **Configuración › Integraciones** para generar llaves. |

---

## Paso a paso

### 1. Ejecutar el SQL (una sola vez, en este orden)

1. Abre **Supabase › tu proyecto › SQL Editor › New query**.
2. Pega el contenido completo de `supabase/sql/0052_api_keys_mcp.sql` y da clic en **Run**.
3. En otra consulta, pega `supabase/sql/0053_api_buscar_productos.sql` y da clic en **Run**.
4. En otra consulta, pega `supabase/sql/0054_api_pdf_cotizacion.sql` y da clic en **Run**.
5. En otra consulta, pega `supabase/sql/0055_api_robustez.sql` y da clic en **Run**.
   Todos terminan sin errores y se pueden volver a ejecutar sin problema.
6. Verifica con esta consulta (debe devolver `56`):

   ```sql
   select count(*) from public.api_operaciones;
   ```

### 2. Desplegar las Edge Functions (son dos)

Desde la terminal, en la carpeta del proyecto (`cotimax/`):

```bash
# a) Inicia sesión (abre el navegador una vez)
supabase login

# b) Despliega. --use-api evita necesitar Docker; --no-verify-jwt es obligatorio
#    porque la autenticación la hace la API key de Cotimax, no el login de Supabase.
supabase functions deploy cotimax-mcp --project-ref eepbwpngzbdeisyxkhop --no-verify-jwt --use-api
supabase functions deploy cotimax-pdf --project-ref eepbwpngzbdeisyxkhop --no-verify-jwt --use-api
```

`cotimax-pdf` solo acepta llamadas de `cotimax-mcp` (con la llave de servicio);
nadie más puede usarla.

Al terminar verás la URL:

```
https://eepbwpngzbdeisyxkhop.supabase.co/functions/v1/cotimax-mcp
```

> **Si tu proyecto usa las nuevas "Secret keys" de Supabase** (empiezan con
> `sb_secret_`) y desactivaste las llaves legacy, agrega la llave de servicio
> como secreto y vuelve a desplegar:
>
> ```bash
> supabase secrets set COTIMAX_SERVICE_KEY=sb_secret_xxx --project-ref eepbwpngzbdeisyxkhop
> ```
>
> La encuentras en **Project Settings › API Keys**. Nunca la pongas en la app.

### 3. Generar tu API key en Cotimax

1. Publica la nueva versión de la app (`flutter build web --release` → Vercel) o córrela localmente.
2. Entra a **Configuración › Integraciones**.
3. **Generar API key** → nombre `Muse` → permisos recomendados: **Lectura + Escritura**.
   - *Eliminación*: solo si quieres que Muse pueda borrar registros.
   - *Administración*: datos de empresa, invitar miembros y roles (solo administradores).
4. **Copia la llave** (`ctmx_…`). Solo se muestra una vez.

### 4. Probar la conexión (opcional, 30 segundos)

```bash
curl -s https://eepbwpngzbdeisyxkhop.supabase.co/functions/v1/cotimax-mcp \
  -H "Authorization: Bearer ctmx_TU_LLAVE" \
  -H "Content-Type: application/json" \
  -H "Accept: application/json, text/event-stream" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"cotimax_contexto","arguments":{}}}'
```

Debe responder con el nombre de tu empresa, tus tasas de impuesto y tus permisos.

### 5. Conectar Muse

En Muse: **Settings › Connectors › agregar conector MCP personalizado**:

| Campo | Valor |
| --- | --- |
| Nombre | `Cotimax` |
| URL | `https://eepbwpngzbdeisyxkhop.supabase.co/functions/v1/cotimax-mcp` |
| Transporte | Streamable HTTP (o "HTTP") |
| Autenticación | Header `Authorization: Bearer ctmx_TU_LLAVE` (tipo *Bearer token* / *API key*) |

Si Muse solo permite pegar una URL sin encabezados, usa como último recurso:
`https://eepbwpngzbdeisyxkhop.supabase.co/functions/v1/cotimax-mcp?api_key=ctmx_TU_LLAVE`
(funciona igual, pero la llave queda dentro de la URL: no la compartas).

Después dile a Muse algo como:

> *"Usa el conector de Cotimax para crear una cotización para Hannah Kim con 100
> tarjetas NFC PVC a $38 y 10% de descuento."*

### 6. Revocar o rotar una llave

**Configuración › Integraciones › Revocar.** Deja de funcionar al instante.

---

## Catálogo de herramientas

Muse solo ve las herramientas que permite su llave. La referencia completa, con
todos los parámetros de cada herramienta, está en
[`mcp-herramientas.md`](mcp-herramientas.md). Se genera desde el código con
`node tool/mcp/generate_tools_doc.mjs`; vuelve a correrlo si cambias el MCP.

| Módulo | Lectura | Escritura | Eliminación |
| --- | --- | --- | --- |
| Contexto | `cotimax_contexto`, `resumen_financiero` | | |
| Clientes | `buscar_clientes`, `obtener_cliente` | `crear_cliente`, `actualizar_cliente`, `cambiar_estado_cliente` | `eliminar_cliente` |
| Proveedores | `buscar_proveedores`, `obtener_proveedor` | `crear_proveedor`, `actualizar_proveedor`, `cambiar_estado_proveedor` | `eliminar_proveedor` |
| Impuestos | `listar_impuestos` | | |
| Productos | `buscar_productos`, `obtener_producto` | `crear_producto`, `actualizar_producto` | `eliminar_producto` |
| Materiales | `buscar_materiales`, `obtener_material` | `crear_material`, `actualizar_material` | `eliminar_material` |
| Cotizaciones | `buscar_cotizaciones`, `obtener_cotizacion`, `obtener_pdf_cotizacion`, `siguiente_folio`, `previsualizar_cotizacion` | `crear_cotizacion`, `actualizar_cotizacion`, `agregar_linea_cotizacion`, `actualizar_linea_cotizacion`, `eliminar_linea_cotizacion`, `duplicar_cotizacion`, `cambiar_estatus_cotizacion`, `marcar_cotizacion_pagada`, `desmarcar_cotizacion_pagada` | `eliminar_cotizacion` |
| Ingresos | `listar_ingresos`, `listar_categorias_ingreso` | `crear_ingreso`, `actualizar_ingreso`, `crear_categoria_ingreso`, `actualizar_categoria_ingreso` | `eliminar_ingreso`, `eliminar_categoria_ingreso` |
| Gastos | `listar_gastos`, `listar_gastos_recurrentes`, `listar_categorias_gasto` | `crear_gasto`, `actualizar_gasto`, `crear_categoria_gasto`, `actualizar_categoria_gasto` | `eliminar_gasto`, `eliminar_categoria_gasto` |
| Recordatorios | `listar_recordatorios` | `crear_recordatorio`, `actualizar_recordatorio` | `eliminar_recordatorio` |
| Empresa / equipo | `obtener_empresa`, `listar_miembros` | *(Administración)* `actualizar_datos_empresa`, `invitar_miembro`, `cambiar_rol_miembro`, `actualizar_mi_nombre` | |

### Cotizar a detalle (igual que en el formulario)

1. **Consultar productos**: `buscar_productos` devuelve en cada resultado `para_cotizar`,
   que son los valores que la app llena al seleccionar el producto: concepto, descripción,
   precio base, unidad (o "pieza"), cantidad sugerida (o 1) e IVA de la tasa del producto.
2. **Ajustar cada línea**: cualquier campo enviado reemplaza al autollenado
   (`precio_unitario`, `cantidad`, `unidad`, `descripcion`, `concepto`).
3. **IVA por línea**: `impuesto_porcentaje` (número) o `tasa_impuesto` (nombre o id de
   una tasa de tu empresa). Una tasa que no existe se rechaza mostrando las válidas.
4. **IVA sobre el subtotal**: `impuesto_general` con nombre/id de tasa, porcentaje o
   `"ninguno"`. Se calcula sobre el subtotal menos el descuento, igual que la app.
   Consulta tus tasas con `listar_impuestos`.
5. **Revisar antes de guardar**: `previsualizar_cotizacion` devuelve el desglose
   (subtotal, descuento, IVA de líneas, IVA general, retención, total) sin guardar nada.
6. **Guardar**: `crear_cotizacion`. Después, cambios puntuales con
   `agregar_linea_cotizacion`, `actualizar_linea_cotizacion` (por `numero_linea`) y
   `eliminar_linea_cotizacion`. Al cambiar el producto de una línea se vuelve a
   autollenar, salvo los campos que envíes.

Ejemplo:

```json
crear_cotizacion {
  "cliente": "Hannah Kim",
  "lineas": [
    { "producto": "Tarjeta NFC PVC", "cantidad": 200, "precio_unitario": 38 },
    { "producto": "Diseño de arte", "tasa_impuesto": "IVA 8% frontera" },
    { "concepto": "Envío express", "cantidad": 1, "precio_unitario": 250, "unidad": "servicio" }
  ],
  "descuento_tipo": "Porcentaje", "descuento_valor": 10,
  "impuesto_general": "ninguno"
}
```

### Reglas que replica igual que la app

- **Folio**: si no se indica, el siguiente consecutivo (`COT-0001` → `COT-0002`).
- **Número de cliente/proveedor**: siguiente consecutivo si no se indica.
- **Vigencia**: emisión + 7 días. **Notas, notas privadas, términos y pie**: los de la empresa.
- **Líneas**: con producto, se toman nombre, descripción, precio base, unidad,
  IVA (de la tasa del producto) y cantidad sugerida. Importe = precio × cantidad.
- **Descuento**: `Cantidad` (monto) o `Porcentaje`; al editar líneas se conserva el %.
- **Retención ISR**: 1.25 % de la base (igual que el trigger de la migración 0051).
- **Validaciones**: descuento ≤ 100 %, depósito ≤ total, al menos una línea.
- **Editar** (`actualizar_*`): solo cambia lo que se envía; el resto se conserva.
- **Búsqueda por nombre**: cliente, producto y proveedor se pueden indicar por
  nombre; si hay varias coincidencias, la herramienta devuelve candidatos.
- Las respuestas omiten campos técnicos y vacíos para gastar menos tokens.

### PDF de la cotización

`obtener_pdf_cotizacion` (por folio o id) genera el PDF con **el mismo diseño de la app**:
plantilla, colores, logo, fuente, tamaño de página y sello de pagada de
Configuración › Diseño de cotización. Devuelve un enlace de descarga que caduca en
60 minutos (`url`), que Muse descarga directamente.

- El motor de diseño es el mismo código Dart de la app, compilado a JavaScript.
  Se comprobó que el PDF del servidor y el de la app son idénticos píxel por píxel
  en las 5 plantillas.
- Los PDF se guardan en el bucket privado `cotizaciones-pdf`, por empresa y por
  versión de la cotización. Si la cotización no cambió, se reutiliza el archivo; si
  cambió, se genera uno nuevo.
- Basta con permiso de **Lectura**.
- **Imágenes optimizadas una sola vez.** El logo (guardado en la base como imagen
  incrustada) y las fotos de producto se reducen al tamaño que realmente se imprime
  (logo 800 px, miniaturas 240 px) y se guardan en caché en el mismo bucket. Así el
  costo no depende de qué tan grande se haya subido la imagen: un logo de 17 MB
  genera su PDF con menos de 0.4 s de CPU por invocación (el límite de Supabase es 2 s).
- Si una imagen no se puede leer (p. ej. SVG), se omite y el PDF se genera igual.
- Además, la app ya reduce los logos nuevos a 1200 px al subirlos.

**Si cambias el diseño del PDF en el código** (`quote_pdf_engine.dart`), vuelve a
compilar el motor y redespliega:

```bash
bash tool/pdf/build_pdf_js.sh
supabase functions deploy cotimax-pdf --project-ref eepbwpngzbdeisyxkhop --no-verify-jwt --use-api
```

Los cambios de diseño que haces desde la app (plantilla, colores, logo, fuente) no
requieren nada: se leen de la base en cada PDF.

### Limitaciones actuales
- **Imágenes**: los productos aceptan `imagen_url`, pero no subir archivos.
- **Diseño de cotización** (plantillas/colores): intencionalmente no se expone.

---

## Seguridad

- `api_execute` y `api_key_context` solo los puede ejecutar `service_role`
  (la Edge Function). Un usuario con sesión normal recibe *permission denied*.
- Lista blanca: solo las 56 operaciones de `public.api_operaciones`.
- **Reintentos sin duplicados.** Cada operación lleva un identificador único. Si una
  llamada falla por red o por un reinicio de Supabase, se reintenta sola; si la
  escritura ya se había guardado, la base devuelve el mismo resultado en vez de
  repetirla (`api_requests`). Limpieza: `select public.api_requests_cleanup(24);`
- Máximo 20 llaves activas por usuario; expiración opcional (30/90/365 días).
- Si el dueño de la llave cambia de empresa, la llave deja de funcionar.
- Bitácora: `select * from api_key_logs order by created_at desc;`
  Limpieza de más de 90 días: `select public.api_key_logs_cleanup(90);`

## Solución de problemas

| Síntoma | Causa / solución |
| --- | --- |
| `401 API key inválida` | Llave mal copiada, revocada o expirada. Genera otra. |
| `401` sin mensaje de Cotimax | La función se desplegó sin `--no-verify-jwt`. Vuelve a desplegar con la bandera. |
| `500 No se pudo validar la API key` | Falta la llave de servicio. Ver nota de `COTIMAX_SERVICE_KEY` en el paso 2. Logs: **Edge Functions › cotimax-mcp › Logs**. |
| `Operación no permitida` | No ejecutaste el SQL 0052 o lo ejecutaste antes de una migración nueva. Vuelve a correrlo. |
| `no tiene el permiso "escritura"` | La llave es de solo lectura. Genera una con más permisos. |
| Configuración › Integraciones muestra error | Falta ejecutar el SQL 0052 en Supabase. |
| `obtener_pdf_cotizacion`: "Operación no permitida" | Falta ejecutar el SQL 0054. |
| `obtener_pdf_cotizacion`: error de Storage | Falta el bucket `cotizaciones-pdf` (lo crea el SQL 0054). |
| "El motor de PDF no se cargó" | Falta `_shared/pdf/cotimax_pdf.js`: corre `bash tool/pdf/build_pdf_js.sh` y redespliega `cotimax-pdf`. |
| `obtener_pdf_cotizacion`: "cotimax-pdf respondió 404" | No desplegaste la función `cotimax-pdf` (paso 2). |
| HTTP 546 | La función se quedó sin recursos. Con 0055 + `cotimax-pdf` ya no debería ocurrir; revisa **Edge Functions › Logs** y avísame qué imagen/cotización era. |

## Pruebas

Antes de desplegar cambios al MCP, corre las pruebas de punta a punta (Postgres local
con todas las migraciones, el servidor MCP hablando como Muse y PDFs reales):

```bash
bash tool/mcp/e2e/setup.sh   # primera vez ~1 min; instala todo en ~/.cache/cotimax-e2e
node tool/mcp/e2e/run.mjs    # debe terminar con "0 fallaron"
```
