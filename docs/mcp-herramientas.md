# Herramientas MCP de Cotimax

> Generado automáticamente desde `supabase/functions/cotimax-mcp/tools.ts` con
> `node tool/mcp/generate_tools_doc.mjs`. No lo edites a mano.
>
> **Muse no necesita este documento**: al conectarse por MCP recibe estas mismas
> herramientas y descripciones. Es una referencia para ti.

**Servidor:** `https://eepbwpngzbdeisyxkhop.supabase.co/functions/v1/cotimax-mcp`
**Autenticación:** `Authorization: Bearer ctmx_…` (API key de Configuración › Integraciones)
**Total:** 67 herramientas. Cada API key solo ve las de los permisos que tenga.

## Instrucciones que Muse recibe al conectarse

> Eres un operador de Cotimax (cotizaciones, clientes, productos, ingresos y gastos de una empresa mexicana).
> 1) Llama cotimax_contexto una vez al inicio: empresa, tasas de IVA, fecha de hoy y tus permisos.
> 2) Flujo de cotización (igual que en la app): buscar_productos devuelve 'para_cotizar' con lo que se autollena al elegir cada producto; puedes cambiar precio_unitario, cantidad, unidad, descripción e IVA de cada línea.
> 3) IVA: por línea con impuesto_porcentaje o tasa_impuesto; sobre el subtotal con impuesto_general. Consulta las tasas con listar_impuestos.
> 4) Usa previsualizar_cotizacion para mostrar el desglose al usuario antes de guardar; luego crear_cotizacion en una sola llamada.
> 5) Para cambios puntuales usa agregar_linea_cotizacion, actualizar_linea_cotizacion y eliminar_linea_cotizacion (numero_linea de obtener_cotizacion).
> 6) Antes de crear un cliente o producto, búscalo para no duplicarlo. En actualizar_* envía solo lo que cambia.
> 7) Montos en la moneda de la empresa (normalmente MXN). Fechas en AAAA-MM-DD.
> 8) Las herramientas eliminar_* son permanentes: confirma con el usuario antes de usarlas.
> 9) Para el PDF usa obtener_pdf_cotizacion: devuelve un enlace temporal; descarga el archivo desde esa URL.

## Índice

- **Contexto e impuestos:** [`cotimax_contexto`](#cotimax_contexto), [`listar_impuestos`](#listar_impuestos), [`resumen_financiero`](#resumen_financiero)
- **Clientes:** [`buscar_clientes`](#buscar_clientes), [`obtener_cliente`](#obtener_cliente), [`crear_cliente`](#crear_cliente), [`actualizar_cliente`](#actualizar_cliente), [`cambiar_estado_cliente`](#cambiar_estado_cliente), [`eliminar_cliente`](#eliminar_cliente)
- **Proveedores:** [`buscar_proveedores`](#buscar_proveedores), [`obtener_proveedor`](#obtener_proveedor), [`crear_proveedor`](#crear_proveedor), [`actualizar_proveedor`](#actualizar_proveedor), [`cambiar_estado_proveedor`](#cambiar_estado_proveedor), [`eliminar_proveedor`](#eliminar_proveedor)
- **Productos:** [`buscar_productos`](#buscar_productos), [`obtener_producto`](#obtener_producto), [`crear_producto`](#crear_producto), [`actualizar_producto`](#actualizar_producto), [`eliminar_producto`](#eliminar_producto)
- **Materiales:** [`buscar_materiales`](#buscar_materiales), [`obtener_material`](#obtener_material), [`crear_material`](#crear_material), [`actualizar_material`](#actualizar_material), [`eliminar_material`](#eliminar_material)
- **Cotizaciones:** [`obtener_pdf_cotizacion`](#obtener_pdf_cotizacion), [`buscar_cotizaciones`](#buscar_cotizaciones), [`obtener_cotizacion`](#obtener_cotizacion), [`siguiente_folio`](#siguiente_folio), [`previsualizar_cotizacion`](#previsualizar_cotizacion), [`agregar_linea_cotizacion`](#agregar_linea_cotizacion), [`actualizar_linea_cotizacion`](#actualizar_linea_cotizacion), [`eliminar_linea_cotizacion`](#eliminar_linea_cotizacion), [`crear_cotizacion`](#crear_cotizacion), [`actualizar_cotizacion`](#actualizar_cotizacion), [`duplicar_cotizacion`](#duplicar_cotizacion), [`cambiar_estatus_cotizacion`](#cambiar_estatus_cotizacion), [`marcar_cotizacion_pagada`](#marcar_cotizacion_pagada), [`desmarcar_cotizacion_pagada`](#desmarcar_cotizacion_pagada), [`eliminar_cotizacion`](#eliminar_cotizacion)
- **Ingresos:** [`listar_ingresos`](#listar_ingresos), [`crear_ingreso`](#crear_ingreso), [`actualizar_ingreso`](#actualizar_ingreso), [`eliminar_ingreso`](#eliminar_ingreso), [`listar_categorias_ingreso`](#listar_categorias_ingreso), [`crear_categoria_ingreso`](#crear_categoria_ingreso), [`actualizar_categoria_ingreso`](#actualizar_categoria_ingreso), [`eliminar_categoria_ingreso`](#eliminar_categoria_ingreso)
- **Gastos:** [`listar_gastos`](#listar_gastos), [`crear_gasto`](#crear_gasto), [`actualizar_gasto`](#actualizar_gasto), [`eliminar_gasto`](#eliminar_gasto), [`listar_gastos_recurrentes`](#listar_gastos_recurrentes), [`listar_categorias_gasto`](#listar_categorias_gasto), [`crear_categoria_gasto`](#crear_categoria_gasto), [`actualizar_categoria_gasto`](#actualizar_categoria_gasto), [`eliminar_categoria_gasto`](#eliminar_categoria_gasto)
- **Recordatorios:** [`listar_recordatorios`](#listar_recordatorios), [`crear_recordatorio`](#crear_recordatorio), [`actualizar_recordatorio`](#actualizar_recordatorio), [`eliminar_recordatorio`](#eliminar_recordatorio)
- **Empresa y equipo:** [`obtener_empresa`](#obtener_empresa), [`actualizar_datos_empresa`](#actualizar_datos_empresa), [`listar_miembros`](#listar_miembros), [`invitar_miembro`](#invitar_miembro), [`cambiar_rol_miembro`](#cambiar_rol_miembro), [`actualizar_mi_nombre`](#actualizar_mi_nombre)

## Contexto e impuestos

### cotimax_contexto

**Contexto de Cotimax** · permiso: Lectura

Llama esto primero. Devuelve usuario, empresa, moneda, tasas de impuesto disponibles, permisos de esta API key, la fecha de hoy y los valores válidos de cada lista (estatus, métodos de pago, recurrencias...).

Sin parámetros.

### listar_impuestos

**Listar impuestos (IVA)** · permiso: Lectura

Tasas de impuesto configuradas en la empresa (Configuración › Impuestos). Úsalas para el IVA de cada línea (tasa_impuesto / impuesto_porcentaje) y para el IVA sobre el subtotal de la cotización (impuesto_general).

Sin parámetros.

### resumen_financiero

**Resumen financiero** · permiso: Lectura

Resumen de un periodo en una sola llamada: ingresos, gastos, utilidad, cotizaciones por estatus, saldo por cobrar y principales clientes. Por defecto el mes en curso.

Parámetros:

- `desde` · string — Inicio del periodo (AAAA-MM-DD)
- `hasta` · string — Fin del periodo (AAAA-MM-DD)

## Clientes

### buscar_clientes

**Buscar clientes** · permiso: Lectura

Busca clientes por nombre, empresa, correo, RFC o número. Sin texto devuelve los más recientes.

Parámetros:

- `busqueda` · string — Texto a buscar (opcional).
- `solo_activos` · boolean — Si es true, excluye los inactivos.
- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).

### obtener_cliente

**Obtener cliente** · permiso: Lectura

Devuelve todos los datos de un cliente por su id.

Parámetros:

- `id` · string **(obligatorio)** — Id del cliente (UUID)

### crear_cliente

**Crear cliente** · permiso: Escritura

Crea un cliente con todos los campos del formulario de Cotimax. Si no envías "numero", se asigna el siguiente consecutivo como en la app.

Parámetros:

- `nombre` · string **(obligatorio)** — Nombre (persona o razón social).
- `empresa` · string — Nombre de la empresa.
- `contacto` · string — Persona de contacto.
- `numero` · string — Número interno. Si se omite al crear, se asigna el siguiente consecutivo.
- `id_number` · string — Número de identificación adicional.
- `rfc_cif_nif` · string — RFC / identificación fiscal.
- `telefono` · string — Teléfono.
- `correo` · string — Correo electrónico.
- `direccion` · string — Dirección completa en una línea. Si se omite y envías campos desglosados, se arma automáticamente.
- `notas` · string — Notas internas.
- `activo` · boolean — Activo (por defecto true).
- `calle` · string — Calle y número.
- `apartamento_suite` · string — Interior / departamento / suite.
- `ciudad` · string — Ciudad.
- `estado_provincia` · string — Estado o provincia.
- `codigo_postal` · string — Código postal.
- `pais` · string — País.

### actualizar_cliente

**Actualizar cliente** · permiso: Escritura

Edita un cliente. Solo envía los campos que cambian; el resto se conserva.

Parámetros:

- `id` · string **(obligatorio)** — Id del cliente (UUID)
- `nombre` · string — Nombre (persona o razón social).
- `empresa` · string — Nombre de la empresa.
- `contacto` · string — Persona de contacto.
- `numero` · string — Número interno. Si se omite al crear, se asigna el siguiente consecutivo.
- `id_number` · string — Número de identificación adicional.
- `rfc_cif_nif` · string — RFC / identificación fiscal.
- `telefono` · string — Teléfono.
- `correo` · string — Correo electrónico.
- `direccion` · string — Dirección completa en una línea. Si se omite y envías campos desglosados, se arma automáticamente.
- `notas` · string — Notas internas.
- `activo` · boolean — Activo (por defecto true).
- `calle` · string — Calle y número.
- `apartamento_suite` · string — Interior / departamento / suite.
- `ciudad` · string — Ciudad.
- `estado_provincia` · string — Estado o provincia.
- `codigo_postal` · string — Código postal.
- `pais` · string — País.

### cambiar_estado_cliente

**Activar/desactivar cliente** · permiso: Escritura

Activa o desactiva un cliente.

Parámetros:

- `id` · string **(obligatorio)** — Id del cliente (UUID)
- `activo` · boolean **(obligatorio)** — true = activo, false = inactivo

### eliminar_cliente

**Eliminar cliente** · permiso: Eliminación

Elimina un cliente de forma permanente. Falla si tiene registros relacionados que lo impidan.

Parámetros:

- `id` · string **(obligatorio)** — Id del cliente (UUID)

## Proveedores

### buscar_proveedores

**Buscar proveedores** · permiso: Lectura

Busca proveedores por nombre, empresa, correo, RFC o número. Sin texto devuelve los más recientes.

Parámetros:

- `busqueda` · string — Texto a buscar (opcional).
- `solo_activos` · boolean — Si es true, excluye los inactivos.
- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).

### obtener_proveedor

**Obtener proveedor** · permiso: Lectura

Devuelve todos los datos de un proveedor por su id.

Parámetros:

- `id` · string **(obligatorio)** — Id del proveedor (UUID)

### crear_proveedor

**Crear proveedor** · permiso: Escritura

Crea un proveedor con todos los campos del formulario de Cotimax. Si no envías "numero", se asigna el siguiente consecutivo como en la app.

Parámetros:

- `nombre` · string **(obligatorio)** — Nombre (persona o razón social).
- `empresa` · string — Nombre de la empresa.
- `contacto` · string — Persona de contacto.
- `numero` · string — Número interno. Si se omite al crear, se asigna el siguiente consecutivo.
- `id_number` · string — Número de identificación adicional.
- `rfc_cif_nif` · string — RFC / identificación fiscal.
- `telefono` · string — Teléfono.
- `correo` · string — Correo electrónico.
- `direccion` · string — Dirección completa en una línea.
- `notas` · string — Notas internas.
- `activo` · boolean — Activo (por defecto true).

### actualizar_proveedor

**Actualizar proveedor** · permiso: Escritura

Edita un proveedor. Solo envía los campos que cambian; el resto se conserva.

Parámetros:

- `id` · string **(obligatorio)** — Id del proveedor (UUID)
- `nombre` · string — Nombre (persona o razón social).
- `empresa` · string — Nombre de la empresa.
- `contacto` · string — Persona de contacto.
- `numero` · string — Número interno. Si se omite al crear, se asigna el siguiente consecutivo.
- `id_number` · string — Número de identificación adicional.
- `rfc_cif_nif` · string — RFC / identificación fiscal.
- `telefono` · string — Teléfono.
- `correo` · string — Correo electrónico.
- `direccion` · string — Dirección completa en una línea.
- `notas` · string — Notas internas.
- `activo` · boolean — Activo (por defecto true).

### cambiar_estado_proveedor

**Activar/desactivar proveedor** · permiso: Escritura

Activa o desactiva un proveedor.

Parámetros:

- `id` · string **(obligatorio)** — Id del proveedor (UUID)
- `activo` · boolean **(obligatorio)** — true = activo, false = inactivo

### eliminar_proveedor

**Eliminar proveedor** · permiso: Eliminación

Elimina un proveedor de forma permanente. Falla si tiene registros relacionados que lo impidan.

Parámetros:

- `id` · string **(obligatorio)** — Id del proveedor (UUID)

## Productos

### buscar_productos

**Buscar productos y servicios** · permiso: Lectura

Busca productos/servicios por nombre, descripción, SKU o categoría. Cada resultado trae 'para_cotizar': los valores que la app autollena al seleccionarlo en una cotización (concepto, descripción, precio, unidad, cantidad sugerida, IVA). Todos se pueden cambiar en la línea.

Parámetros:

- `busqueda` · string — Texto a buscar (opcional).
- `tipo` · `producto` \| `servicio` — Filtrar por tipo.
- `categoria` · string — Filtrar por categoría exacta.
- `solo_activos` · boolean — Excluir inactivos.
- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).

### obtener_producto

**Obtener producto** · permiso: Lectura

Producto completo: tasa de impuesto, cantidades, componentes (costeo) y precios por rango.

Parámetros:

- `id` · string **(obligatorio)** — Id del producto (UUID)

### crear_producto

**Crear producto o servicio** · permiso: Escritura

Crea un producto o servicio con todos los campos del formulario, incluyendo componentes de costo y precios por rango.

Parámetros:

- `nombre` · string **(obligatorio)** — Nombre del producto o servicio.
- `tipo` · `producto` \| `servicio` — Tipo (por defecto producto).
- `descripcion` · string — Descripción que aparece en la cotización.
- `precio_base` · number — Precio de venta unitario.
- `costo_base` · number — Costo unitario manual (se ignora si auto_calcular_costo_base es true y hay componentes).
- `auto_calcular_costo_base` · boolean — Calcular el costo a partir de los componentes (por defecto true).
- `modo_precio` · `Fijo` \| `Dinamico` — Fijo o Dinamico (precios por rango de cantidad).
- `cantidad_predeterminada` · number — Cantidad que se propone al agregarlo a una cotización.
- `cantidad_maxima` · number — Cantidad máxima permitida.
- `categoria_nombre` · string — Categoría (se crea si no existe).
- `tasa_impuesto_nombre` · string — Nombre de la tasa de impuesto de línea, p. ej. "IVA 16%". Ver cotimax_contexto.
- `unidad_medida` · string — Unidad de medida (pieza, servicio, hora...).
- `sku` · string — SKU / código.
- `imagen_url` · string — URL pública de la imagen.
- `activo` · boolean — Activo (por defecto true).
- `componentes` · lista de objetos — Materiales, mano de obra y costos indirectos. Al editar, si lo envías REEMPLAZA la lista completa.
  - `tipo` · `Material` \| `Mano de obra` \| `Costo indirecto` **(obligatorio)** — Tipo de componente.
  - `material_id` · string — Material del catálogo (solo tipo Material). Si se envía sin costo, se usa el costo del material (UUID)
  - `nombre` · string — Nombre libre del componente (mano de obra, costo indirecto o material sin catálogo).
  - `cantidad` · number **(obligatorio)** — Cantidad consumida por unidad de producto.
  - `unidad` · string — Unidad de consumo (pieza, m2, hora...).
  - `costo_unitario` · number — Costo unitario del componente.
- `precios_por_rango` · lista de objetos — Solo para modo Dinamico. Al editar, si lo envías REEMPLAZA la lista completa.
  - `cantidad_desde` · number **(obligatorio)** — Desde cantidad.
  - `cantidad_hasta` · number **(obligatorio)** — Hasta cantidad.
  - `precio` · number **(obligatorio)** — Precio unitario en ese rango.

### actualizar_producto

**Actualizar producto o servicio** · permiso: Escritura

Edita un producto. Solo envía los campos que cambian. 'componentes' y 'precios_por_rango', si se envían, reemplazan la lista completa.

Parámetros:

- `id` · string **(obligatorio)** — Id del producto (UUID)
- `nombre` · string — Nombre del producto o servicio.
- `tipo` · `producto` \| `servicio` — Tipo (por defecto producto).
- `descripcion` · string — Descripción que aparece en la cotización.
- `precio_base` · number — Precio de venta unitario.
- `costo_base` · number — Costo unitario manual (se ignora si auto_calcular_costo_base es true y hay componentes).
- `auto_calcular_costo_base` · boolean — Calcular el costo a partir de los componentes (por defecto true).
- `modo_precio` · `Fijo` \| `Dinamico` — Fijo o Dinamico (precios por rango de cantidad).
- `cantidad_predeterminada` · number — Cantidad que se propone al agregarlo a una cotización.
- `cantidad_maxima` · number — Cantidad máxima permitida.
- `categoria_nombre` · string — Categoría (se crea si no existe).
- `tasa_impuesto_nombre` · string — Nombre de la tasa de impuesto de línea, p. ej. "IVA 16%". Ver cotimax_contexto.
- `unidad_medida` · string — Unidad de medida (pieza, servicio, hora...).
- `sku` · string — SKU / código.
- `imagen_url` · string — URL pública de la imagen.
- `activo` · boolean — Activo (por defecto true).
- `componentes` · lista de objetos — Materiales, mano de obra y costos indirectos. Al editar, si lo envías REEMPLAZA la lista completa.
  - `tipo` · `Material` \| `Mano de obra` \| `Costo indirecto` **(obligatorio)** — Tipo de componente.
  - `material_id` · string — Material del catálogo (solo tipo Material). Si se envía sin costo, se usa el costo del material (UUID)
  - `nombre` · string — Nombre libre del componente (mano de obra, costo indirecto o material sin catálogo).
  - `cantidad` · number **(obligatorio)** — Cantidad consumida por unidad de producto.
  - `unidad` · string — Unidad de consumo (pieza, m2, hora...).
  - `costo_unitario` · number — Costo unitario del componente.
- `precios_por_rango` · lista de objetos — Solo para modo Dinamico. Al editar, si lo envías REEMPLAZA la lista completa.
  - `cantidad_desde` · number **(obligatorio)** — Desde cantidad.
  - `cantidad_hasta` · number **(obligatorio)** — Hasta cantidad.
  - `precio` · number **(obligatorio)** — Precio unitario en ese rango.

### eliminar_producto

**Eliminar producto** · permiso: Eliminación

Elimina un producto o servicio de forma permanente.

Parámetros:

- `id` · string **(obligatorio)** — Id del producto (UUID)

## Materiales

### buscar_materiales

**Buscar materiales** · permiso: Lectura

Busca materiales e insumos por nombre, tipo, SKU o proveedor. Incluye costo y stock.

Parámetros:

- `busqueda` · string — Texto a buscar (opcional).
- `solo_activos` · boolean — Excluir inactivos.
- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).

### obtener_material

**Obtener material** · permiso: Lectura

Devuelve todos los datos de un material, incluidos los productos que lo usan.

Parámetros:

- `id` · string **(obligatorio)** — Id del material (UUID)

### crear_material

**Crear material** · permiso: Escritura

Crea un material o insumo con todos los campos del formulario.

Parámetros:

- `nombre` · string **(obligatorio)** — Nombre del material.
- `descripcion` · string — Descripción.
- `tipo` · string — Tipo o categoría del material (p. ej. PVC, Metal, Tinta).
- `unidad_medida` · string — Unidad de medida (pieza, m2, litro...).
- `costo_unitario` · number — Costo unitario.
- `stock_disponible` · number — Existencia disponible.
- `proveedor_id` · string — Proveedor del catálogo (UUID)
- `proveedor` · string — Nombre del proveedor (alternativa a proveedor_id; se busca en el catálogo).
- `sku` · string — SKU / código.
- `activo` · boolean — Activo (por defecto true).
- `producto_ids` · lista de string — Ids de productos que usan este material. Si se envía, REEMPLAZA la relación completa.

### actualizar_material

**Actualizar material** · permiso: Escritura

Edita un material. Solo envía los campos que cambian.

Parámetros:

- `id` · string **(obligatorio)** — Id del material (UUID)
- `nombre` · string — Nombre del material.
- `descripcion` · string — Descripción.
- `tipo` · string — Tipo o categoría del material (p. ej. PVC, Metal, Tinta).
- `unidad_medida` · string — Unidad de medida (pieza, m2, litro...).
- `costo_unitario` · number — Costo unitario.
- `stock_disponible` · number — Existencia disponible.
- `proveedor_id` · string — Proveedor del catálogo (UUID)
- `proveedor` · string — Nombre del proveedor (alternativa a proveedor_id; se busca en el catálogo).
- `sku` · string — SKU / código.
- `activo` · boolean — Activo (por defecto true).
- `producto_ids` · lista de string — Ids de productos que usan este material. Si se envía, REEMPLAZA la relación completa.

### eliminar_material

**Eliminar material** · permiso: Eliminación

Elimina un material de forma permanente.

Parámetros:

- `id` · string **(obligatorio)** — Id del material (UUID)

## Cotizaciones

### obtener_pdf_cotizacion

**Descargar PDF de cotización** · permiso: Lectura

Genera el PDF de una cotización con el MISMO diseño de Cotimax (plantilla, colores, logo y fuentes de Configuración › Diseño de cotización) y devuelve un enlace de descarga temporal (60 min). Descarga el archivo desde 'url'; no se envía el PDF en la respuesta para ahorrar tokens.

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).

### buscar_cotizaciones

**Buscar cotizaciones** · permiso: Lectura

Busca cotizaciones por folio o texto y filtra por estatus, cliente y fechas de emisión. Incluye el nombre del cliente y totales.

Parámetros:

- `busqueda` · string — Folio o texto (opcional).
- `estatus` · `borrador` \| `enviada` \| `aprobada` \| `pagada` \| `rechazada` — Filtrar por estatus.
- `cliente_id` · string — Filtrar por cliente (UUID)
- `desde` · string — Emitidas desde (AAAA-MM-DD)
- `hasta` · string — Emitidas hasta (AAAA-MM-DD)
- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).

### obtener_cotizacion

**Obtener cotización** · permiso: Lectura

Cotización completa (cliente, líneas, totales, notas y términos) por id o folio. Para el PDF usa obtener_pdf_cotizacion.

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).

### siguiente_folio

**Siguiente folio** · permiso: Lectura

Devuelve el siguiente folio consecutivo de cotización (misma regla que la app).

Sin parámetros.

### previsualizar_cotizacion

**Previsualizar cotización** · permiso: Lectura

Calcula una cotización SIN guardarla: autollena las líneas desde los productos y devuelve el desglose (subtotal, descuento, IVA por líneas, IVA general, retención y total). Mismos campos que crear_cotizacion. Si envías id, previsualiza los cambios sobre esa cotización existente.

Parámetros:

- `id` · string — Cotización existente a la que aplicar los cambios (opcional) (UUID)
- `cliente_id` · string — Cliente del catálogo (UUID)
- `cliente` · string — Nombre, empresa, correo o RFC del cliente (alternativa a cliente_id; se busca en el catálogo).
- `lineas` · lista de objetos — Conceptos de la cotización. Al editar, si lo envías REEMPLAZA todas las líneas (para cambios puntuales usa agregar/actualizar/eliminar_linea_cotizacion).
  - `producto_id` · string — Producto del catálogo. Autollena concepto, descripción, precio, unidad, IVA y cantidad sugerida (igual que al seleccionarlo en la app) (UUID)
  - `producto` · string — Nombre o SKU del producto (alternativa a producto_id; se busca en el catálogo).
  - `concepto` · string — Concepto de la línea. Obligatorio si no hay producto; si hay producto, reemplaza su nombre.
  - `descripcion` · string — Descripción de la línea (por defecto la del producto).
  - `cantidad` · number — Cantidad (por defecto la cantidad sugerida del producto o 1).
  - `precio_unitario` · number — Precio unitario (por defecto el precio base del producto). Puedes cambiarlo libremente.
  - `unidad` · string — Unidad (por defecto la del producto, o 'pieza').
  - `impuesto_porcentaje` · number — IVA de esta línea en % (por defecto el de la tasa del producto; 0 si no tiene).
  - `tasa_impuesto` · string — Alternativa a impuesto_porcentaje: nombre o id de una tasa de la empresa (ver listar_impuestos), p. ej. "IVA 16%".
- `folio` · string — Folio. Si se omite al crear, se usa el siguiente consecutivo (igual que la app).
- `fecha_emision` · string — Fecha de emisión (por defecto hoy) (AAAA-MM-DD)
- `fecha_vencimiento` · string — Válida hasta (por defecto emisión + 7 días) (AAAA-MM-DD)
- `dias_vigencia` · integer — Alternativa a fecha_vencimiento: días de vigencia desde la emisión.
- `descuento_tipo` · `Cantidad` \| `Porcentaje` — Cantidad (monto fijo) o Porcentaje.
- `descuento_valor` · number — Valor del descuento: monto en pesos o porcentaje (0-100) según descuento_tipo. 0 para quitarlo.
- `impuesto_general` · string — IVA sobre el subtotal (después del descuento): nombre o id de una tasa de la empresa (ver listar_impuestos), un porcentaje como "16", o "ninguno" para quitarlo. Por defecto ninguno, como en la app.
- `ret_isr` · boolean — Aplicar retención de ISR (1.25% de la base, RESICO).
- `deposito_parcial` · number — Depósito / anticipo solicitado.
- `orden_numero` · string — Número de orden de compra del cliente.
- `notas` · string — Notas visibles en la cotización (por defecto las de la empresa).
- `notas_privadas` · string — Notas privadas (no se imprimen).
- `terminos` · string — Términos y condiciones (por defecto los de la empresa).
- `pie_pagina` · string — Pie de página (por defecto el de la empresa).
- `estatus` · `borrador` \| `enviada` \| `aprobada` \| `rechazada` — Estatus (por defecto borrador). Para pagada usa marcar_cotizacion_pagada.

### agregar_linea_cotizacion

**Agregar línea a cotización** · permiso: Escritura

Agrega un concepto a una cotización existente. Con producto se autollenan precio, unidad, IVA y cantidad; cualquier valor enviado los reemplaza. Los totales se recalculan (el descuento % se conserva).

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).
- `producto_id` · string — Producto del catálogo. Autollena concepto, descripción, precio, unidad, IVA y cantidad sugerida (igual que al seleccionarlo en la app) (UUID)
- `producto` · string — Nombre o SKU del producto (alternativa a producto_id; se busca en el catálogo).
- `concepto` · string — Concepto de la línea. Obligatorio si no hay producto; si hay producto, reemplaza su nombre.
- `descripcion` · string — Descripción de la línea (por defecto la del producto).
- `cantidad` · number — Cantidad (por defecto la cantidad sugerida del producto o 1).
- `precio_unitario` · number — Precio unitario (por defecto el precio base del producto). Puedes cambiarlo libremente.
- `unidad` · string — Unidad (por defecto la del producto, o 'pieza').
- `impuesto_porcentaje` · number — IVA de esta línea en % (por defecto el de la tasa del producto; 0 si no tiene).
- `tasa_impuesto` · string — Alternativa a impuesto_porcentaje: nombre o id de una tasa de la empresa (ver listar_impuestos), p. ej. "IVA 16%".
- `posicion` · integer — Posición 1..n donde insertarla (por defecto al final).

### actualizar_linea_cotizacion

**Editar línea de cotización** · permiso: Escritura

Cambia una línea de una cotización existente (numero_linea según obtener_cotizacion): cantidad, precio, unidad, descripción, IVA o producto. Si cambias el producto se autollenan sus valores salvo los que envíes.

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).
- `numero_linea` · integer **(obligatorio)** — Número de línea (1 = primera).
- `producto_id` · string — Producto del catálogo. Autollena concepto, descripción, precio, unidad, IVA y cantidad sugerida (igual que al seleccionarlo en la app) (UUID)
- `producto` · string — Nombre o SKU del producto (alternativa a producto_id; se busca en el catálogo).
- `concepto` · string — Concepto de la línea. Obligatorio si no hay producto; si hay producto, reemplaza su nombre.
- `descripcion` · string — Descripción de la línea (por defecto la del producto).
- `cantidad` · number — Cantidad (por defecto la cantidad sugerida del producto o 1).
- `precio_unitario` · number — Precio unitario (por defecto el precio base del producto). Puedes cambiarlo libremente.
- `unidad` · string — Unidad (por defecto la del producto, o 'pieza').
- `impuesto_porcentaje` · number — IVA de esta línea en % (por defecto el de la tasa del producto; 0 si no tiene).
- `tasa_impuesto` · string — Alternativa a impuesto_porcentaje: nombre o id de una tasa de la empresa (ver listar_impuestos), p. ej. "IVA 16%".

### eliminar_linea_cotizacion

**Quitar línea de cotización** · permiso: Escritura

Quita una línea de una cotización existente (la cotización debe conservar al menos una).

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).
- `numero_linea` · integer **(obligatorio)** — Número de línea (1 = primera).

### crear_cotizacion

**Crear cotización** · permiso: Escritura

Crea una cotización completa en una sola llamada. Puedes indicar cliente y productos por nombre; precio, unidad e IVA se toman del catálogo. Folio, vigencia (7 días) y textos por defecto se aplican como en la app. Devuelve folio y totales calculados. Para el PDF usa obtener_pdf_cotizacion.

Parámetros:

- `cliente_id` · string — Cliente del catálogo (UUID)
- `cliente` · string — Nombre, empresa, correo o RFC del cliente (alternativa a cliente_id; se busca en el catálogo).
- `lineas` · lista de objetos **(obligatorio)** — Conceptos de la cotización. Al editar, si lo envías REEMPLAZA todas las líneas (para cambios puntuales usa agregar/actualizar/eliminar_linea_cotizacion).
  - `producto_id` · string — Producto del catálogo. Autollena concepto, descripción, precio, unidad, IVA y cantidad sugerida (igual que al seleccionarlo en la app) (UUID)
  - `producto` · string — Nombre o SKU del producto (alternativa a producto_id; se busca en el catálogo).
  - `concepto` · string — Concepto de la línea. Obligatorio si no hay producto; si hay producto, reemplaza su nombre.
  - `descripcion` · string — Descripción de la línea (por defecto la del producto).
  - `cantidad` · number — Cantidad (por defecto la cantidad sugerida del producto o 1).
  - `precio_unitario` · number — Precio unitario (por defecto el precio base del producto). Puedes cambiarlo libremente.
  - `unidad` · string — Unidad (por defecto la del producto, o 'pieza').
  - `impuesto_porcentaje` · number — IVA de esta línea en % (por defecto el de la tasa del producto; 0 si no tiene).
  - `tasa_impuesto` · string — Alternativa a impuesto_porcentaje: nombre o id de una tasa de la empresa (ver listar_impuestos), p. ej. "IVA 16%".
- `folio` · string — Folio. Si se omite al crear, se usa el siguiente consecutivo (igual que la app).
- `fecha_emision` · string — Fecha de emisión (por defecto hoy) (AAAA-MM-DD)
- `fecha_vencimiento` · string — Válida hasta (por defecto emisión + 7 días) (AAAA-MM-DD)
- `dias_vigencia` · integer — Alternativa a fecha_vencimiento: días de vigencia desde la emisión.
- `descuento_tipo` · `Cantidad` \| `Porcentaje` — Cantidad (monto fijo) o Porcentaje.
- `descuento_valor` · number — Valor del descuento: monto en pesos o porcentaje (0-100) según descuento_tipo. 0 para quitarlo.
- `impuesto_general` · string — IVA sobre el subtotal (después del descuento): nombre o id de una tasa de la empresa (ver listar_impuestos), un porcentaje como "16", o "ninguno" para quitarlo. Por defecto ninguno, como en la app.
- `ret_isr` · boolean — Aplicar retención de ISR (1.25% de la base, RESICO).
- `deposito_parcial` · number — Depósito / anticipo solicitado.
- `orden_numero` · string — Número de orden de compra del cliente.
- `notas` · string — Notas visibles en la cotización (por defecto las de la empresa).
- `notas_privadas` · string — Notas privadas (no se imprimen).
- `terminos` · string — Términos y condiciones (por defecto los de la empresa).
- `pie_pagina` · string — Pie de página (por defecto el de la empresa).
- `estatus` · `borrador` \| `enviada` \| `aprobada` \| `rechazada` — Estatus (por defecto borrador). Para pagada usa marcar_cotizacion_pagada.

### actualizar_cotizacion

**Actualizar cotización** · permiso: Escritura

Edita una cotización por id o folio. Solo envía lo que cambia; si envías 'lineas' se reemplazan todas. Los totales se recalculan.

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio. Si se omite al crear, se usa el siguiente consecutivo (igual que la app).
- `cliente_id` · string — Cliente del catálogo (UUID)
- `cliente` · string — Nombre, empresa, correo o RFC del cliente (alternativa a cliente_id; se busca en el catálogo).
- `lineas` · lista de objetos — Conceptos de la cotización. Al editar, si lo envías REEMPLAZA todas las líneas (para cambios puntuales usa agregar/actualizar/eliminar_linea_cotizacion).
  - `producto_id` · string — Producto del catálogo. Autollena concepto, descripción, precio, unidad, IVA y cantidad sugerida (igual que al seleccionarlo en la app) (UUID)
  - `producto` · string — Nombre o SKU del producto (alternativa a producto_id; se busca en el catálogo).
  - `concepto` · string — Concepto de la línea. Obligatorio si no hay producto; si hay producto, reemplaza su nombre.
  - `descripcion` · string — Descripción de la línea (por defecto la del producto).
  - `cantidad` · number — Cantidad (por defecto la cantidad sugerida del producto o 1).
  - `precio_unitario` · number — Precio unitario (por defecto el precio base del producto). Puedes cambiarlo libremente.
  - `unidad` · string — Unidad (por defecto la del producto, o 'pieza').
  - `impuesto_porcentaje` · number — IVA de esta línea en % (por defecto el de la tasa del producto; 0 si no tiene).
  - `tasa_impuesto` · string — Alternativa a impuesto_porcentaje: nombre o id de una tasa de la empresa (ver listar_impuestos), p. ej. "IVA 16%".
- `fecha_emision` · string — Fecha de emisión (por defecto hoy) (AAAA-MM-DD)
- `fecha_vencimiento` · string — Válida hasta (por defecto emisión + 7 días) (AAAA-MM-DD)
- `dias_vigencia` · integer — Alternativa a fecha_vencimiento: días de vigencia desde la emisión.
- `descuento_tipo` · `Cantidad` \| `Porcentaje` — Cantidad (monto fijo) o Porcentaje.
- `descuento_valor` · number — Valor del descuento: monto en pesos o porcentaje (0-100) según descuento_tipo. 0 para quitarlo.
- `impuesto_general` · string — IVA sobre el subtotal (después del descuento): nombre o id de una tasa de la empresa (ver listar_impuestos), un porcentaje como "16", o "ninguno" para quitarlo. Por defecto ninguno, como en la app.
- `ret_isr` · boolean — Aplicar retención de ISR (1.25% de la base, RESICO).
- `deposito_parcial` · number — Depósito / anticipo solicitado.
- `orden_numero` · string — Número de orden de compra del cliente.
- `notas` · string — Notas visibles en la cotización (por defecto las de la empresa).
- `notas_privadas` · string — Notas privadas (no se imprimen).
- `terminos` · string — Términos y condiciones (por defecto los de la empresa).
- `pie_pagina` · string — Pie de página (por defecto el de la empresa).
- `estatus` · `borrador` \| `enviada` \| `aprobada` \| `rechazada` — Estatus (por defecto borrador). Para pagada usa marcar_cotizacion_pagada.

### duplicar_cotizacion

**Duplicar cotización** · permiso: Escritura

Crea una copia en borrador con nuevo folio y fechas de hoy. Opcionalmente para otro cliente.

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).
- `cliente_id` · string — Cliente para la copia (opcional) (UUID)
- `cliente` · string — Nombre del cliente para la copia (opcional).

### cambiar_estatus_cotizacion

**Cambiar estatus de cotización** · permiso: Escritura

Cambia el estatus: borrador, enviada, aprobada, rechazada o pagada.

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).
- `estatus` · `borrador` \| `enviada` \| `aprobada` \| `pagada` \| `rechazada` **(obligatorio)** — Nuevo estatus.

### marcar_cotizacion_pagada

**Marcar cotización como pagada** · permiso: Escritura

Marca la cotización como pagada (igual que el botón de la app).

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).

### desmarcar_cotizacion_pagada

**Quitar marca de pagada** · permiso: Escritura

Revierte el pago de una cotización marcada como pagada.

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).

### eliminar_cotizacion

**Eliminar cotización** · permiso: Eliminación

Elimina una cotización de forma permanente.

Parámetros:

- `id` · string — Id de la cotización (UUID)
- `folio` · string — Folio de la cotización (alternativa al id).

## Ingresos

### listar_ingresos

**Listar ingresos** · permiso: Lectura

Lista ingresos (más recientes primero) con filtros por fecha, categoría, cliente o cotización. Incluye la suma del resultado.

Parámetros:

- `desde` · string — Desde (AAAA-MM-DD)
- `hasta` · string — Hasta (AAAA-MM-DD)
- `categoria_id` · string — Filtrar por categoría (UUID)
- `busqueda` · string — Texto en título, notas o referencia.
- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).
- `cliente_id` · string — Filtrar por cliente (UUID)
- `cotizacion_id` · string — Filtrar por cotización (UUID)

### crear_ingreso

**Registrar ingreso** · permiso: Escritura

Registra un ingreso con todos los campos del formulario, incluida la recurrencia.

Parámetros:

- `titulo` · string — Título del ingreso.
- `monto` · number **(obligatorio)** — Monto.
- `fecha` · string — Fecha (por defecto hoy) (AAAA-MM-DD)
- `metodo_pago` · `transferencia` \| `efectivo` \| `tarjeta` \| `deposito` \| `otro` — Método de pago (por defecto transferencia).
- `categoria_id` · string — Categoría de ingreso (UUID)
- `cliente_id` · string — Cliente relacionado (UUID)
- `cliente` · string — Nombre del cliente (alternativa a cliente_id).
- `cotizacion_id` · string — Cotización relacionada (UUID)
- `cotizacion_folio` · string — Folio de la cotización relacionada (alternativa a cotizacion_id).
- `referencia` · string — Referencia / número de operación.
- `notas` · string — Notas.
- `icon_key` · string — Ícono (opcional).
- `recurrente` · boolean — Si es recurrente.
- `recurrencia` · `ninguna` \| `cadaDia` \| `diasDeLaSemana` \| `finDeSemana` \| `cadaSemana` \| `cadaDosSemanas` \| `cadaCuatroSemanas` \| `cadaMes` \| `cadaDosMeses` \| `cadaTresMeses` \| `cadaCuatroMeses` \| `cadaSeisMeses` \| `cadaAnio` — Frecuencia de la recurrencia.
- `fecha_inicio` · string — Inicio de la recurrencia (por defecto la fecha del movimiento) (AAAA-MM-DD)
- `dias_semana` · lista de integer — Solo para recurrencia 'diasDeLaSemana': días 1-7 (1 = lunes, 7 = domingo).

### actualizar_ingreso

**Actualizar ingreso** · permiso: Escritura

Edita un ingreso. Solo envía los campos que cambian.

Parámetros:

- `id` · string **(obligatorio)** — Id del ingreso (UUID)
- `titulo` · string — Título del ingreso.
- `monto` · number — Monto.
- `fecha` · string — Fecha (por defecto hoy) (AAAA-MM-DD)
- `metodo_pago` · `transferencia` \| `efectivo` \| `tarjeta` \| `deposito` \| `otro` — Método de pago (por defecto transferencia).
- `categoria_id` · string — Categoría de ingreso (UUID)
- `cliente_id` · string — Cliente relacionado (UUID)
- `cliente` · string — Nombre del cliente (alternativa a cliente_id).
- `cotizacion_id` · string — Cotización relacionada (UUID)
- `cotizacion_folio` · string — Folio de la cotización relacionada (alternativa a cotizacion_id).
- `referencia` · string — Referencia / número de operación.
- `notas` · string — Notas.
- `icon_key` · string — Ícono (opcional).
- `recurrente` · boolean — Si es recurrente.
- `recurrencia` · `ninguna` \| `cadaDia` \| `diasDeLaSemana` \| `finDeSemana` \| `cadaSemana` \| `cadaDosSemanas` \| `cadaCuatroSemanas` \| `cadaMes` \| `cadaDosMeses` \| `cadaTresMeses` \| `cadaCuatroMeses` \| `cadaSeisMeses` \| `cadaAnio` — Frecuencia de la recurrencia.
- `fecha_inicio` · string — Inicio de la recurrencia (por defecto la fecha del movimiento) (AAAA-MM-DD)
- `dias_semana` · lista de integer — Solo para recurrencia 'diasDeLaSemana': días 1-7 (1 = lunes, 7 = domingo).

### eliminar_ingreso

**Eliminar ingreso** · permiso: Eliminación

Elimina un ingreso de forma permanente.

Parámetros:

- `id` · string **(obligatorio)** — Id del ingreso (UUID)

### listar_categorias_ingreso

**Listar categorías de ingreso** · permiso: Lectura

Lista las categorías de ingresos con su id.

Sin parámetros.

### crear_categoria_ingreso

**Crear categoría de ingreso** · permiso: Escritura

Crea una categoría de ingreso.

Parámetros:

- `nombre` · string **(obligatorio)** — Nombre.
- `descripcion` · string — Descripción.

### actualizar_categoria_ingreso

**Actualizar categoría de ingreso** · permiso: Escritura

Renombra o cambia la descripción de una categoría de ingreso.

Parámetros:

- `id` · string **(obligatorio)** — Id de la categoría (UUID)
- `nombre` · string — Nombre.
- `descripcion` · string — Descripción.

### eliminar_categoria_ingreso

**Eliminar categoría de ingreso** · permiso: Eliminación

Elimina una categoría de ingreso.

Parámetros:

- `id` · string **(obligatorio)** — Id de la categoría (UUID)

## Gastos

### listar_gastos

**Listar gastos** · permiso: Lectura

Lista gastos (más recientes primero) con filtros por fecha, categoría o proveedor. Incluye la suma del resultado.

Parámetros:

- `desde` · string — Desde (AAAA-MM-DD)
- `hasta` · string — Hasta (AAAA-MM-DD)
- `categoria_id` · string — Filtrar por categoría (UUID)
- `busqueda` · string — Texto en título, notas o referencia.
- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).
- `proveedor_id` · string — Filtrar por proveedor (UUID)

### crear_gasto

**Registrar gasto** · permiso: Escritura

Registra un gasto con todos los campos del formulario, incluida la recurrencia.

Parámetros:

- `titulo` · string — Título del gasto.
- `monto` · number **(obligatorio)** — Monto.
- `fecha` · string — Fecha (por defecto hoy) (AAAA-MM-DD)
- `descripcion` · string — Descripción.
- `categoria_id` · string — Categoría de gasto (UUID)
- `proveedor_id` · string — Proveedor relacionado (UUID)
- `proveedor` · string — Nombre del proveedor (alternativa a proveedor_id).
- `referencia` · string — Referencia / factura.
- `notas` · string — Notas.
- `icon_key` · string — Ícono (opcional).
- `recurrente` · boolean — Si es recurrente.
- `recurrencia` · `ninguna` \| `cadaDia` \| `diasDeLaSemana` \| `finDeSemana` \| `cadaSemana` \| `cadaDosSemanas` \| `cadaCuatroSemanas` \| `cadaMes` \| `cadaDosMeses` \| `cadaTresMeses` \| `cadaCuatroMeses` \| `cadaSeisMeses` \| `cadaAnio` — Frecuencia de la recurrencia.
- `fecha_inicio` · string — Inicio de la recurrencia (por defecto la fecha del movimiento) (AAAA-MM-DD)
- `dias_semana` · lista de integer — Solo para recurrencia 'diasDeLaSemana': días 1-7 (1 = lunes, 7 = domingo).

### actualizar_gasto

**Actualizar gasto** · permiso: Escritura

Edita un gasto. Solo envía los campos que cambian.

Parámetros:

- `id` · string **(obligatorio)** — Id del gasto (UUID)
- `titulo` · string — Título del gasto.
- `monto` · number — Monto.
- `fecha` · string — Fecha (por defecto hoy) (AAAA-MM-DD)
- `descripcion` · string — Descripción.
- `categoria_id` · string — Categoría de gasto (UUID)
- `proveedor_id` · string — Proveedor relacionado (UUID)
- `proveedor` · string — Nombre del proveedor (alternativa a proveedor_id).
- `referencia` · string — Referencia / factura.
- `notas` · string — Notas.
- `icon_key` · string — Ícono (opcional).
- `recurrente` · boolean — Si es recurrente.
- `recurrencia` · `ninguna` \| `cadaDia` \| `diasDeLaSemana` \| `finDeSemana` \| `cadaSemana` \| `cadaDosSemanas` \| `cadaCuatroSemanas` \| `cadaMes` \| `cadaDosMeses` \| `cadaTresMeses` \| `cadaCuatroMeses` \| `cadaSeisMeses` \| `cadaAnio` — Frecuencia de la recurrencia.
- `fecha_inicio` · string — Inicio de la recurrencia (por defecto la fecha del movimiento) (AAAA-MM-DD)
- `dias_semana` · lista de integer — Solo para recurrencia 'diasDeLaSemana': días 1-7 (1 = lunes, 7 = domingo).

### eliminar_gasto

**Eliminar gasto** · permiso: Eliminación

Elimina un gasto de forma permanente.

Parámetros:

- `id` · string **(obligatorio)** — Id del gasto (UUID)

### listar_gastos_recurrentes

**Listar gastos recurrentes** · permiso: Lectura

Lista las plantillas de gastos recurrentes (frecuencia, próxima fecha, monto).

Parámetros:

- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).

### listar_categorias_gasto

**Listar categorías de gasto** · permiso: Lectura

Lista las categorías de gastos con su id.

Sin parámetros.

### crear_categoria_gasto

**Crear categoría de gasto** · permiso: Escritura

Crea una categoría de gasto.

Parámetros:

- `nombre` · string **(obligatorio)** — Nombre.
- `descripcion` · string — Descripción.

### actualizar_categoria_gasto

**Actualizar categoría de gasto** · permiso: Escritura

Renombra o cambia la descripción de una categoría de gasto.

Parámetros:

- `id` · string **(obligatorio)** — Id de la categoría (UUID)
- `nombre` · string — Nombre.
- `descripcion` · string — Descripción.

### eliminar_categoria_gasto

**Eliminar categoría de gasto** · permiso: Eliminación

Elimina una categoría de gasto.

Parámetros:

- `id` · string **(obligatorio)** — Id de la categoría (UUID)

## Recordatorios

### listar_recordatorios

**Listar recordatorios** · permiso: Lectura

Lista recordatorios con filtros por fecha, cliente y estado.

Parámetros:

- `desde` · string — Desde (AAAA-MM-DD)
- `hasta` · string — Hasta (AAAA-MM-DD)
- `cliente_id` · string — Filtrar por cliente (UUID)
- `solo_activos` · boolean — Excluir inactivos.
- `busqueda` · string — Texto en título o descripción.
- `limite` · integer — Máximo de resultados a devolver (1-200, por defecto 20).

### crear_recordatorio

**Crear recordatorio** · permiso: Escritura

Crea un recordatorio (único o recurrente), opcionalmente ligado a un cliente o cotización.

Parámetros:

- `nombre` · string **(obligatorio)** — Título del recordatorio.
- `descripcion` · string — Descripción.
- `fecha` · string **(obligatorio)** — Fecha del recordatorio (AAAA-MM-DD)
- `recurrente` · boolean — Si se repite.
- `recurrencia` · `ninguna` \| `cadaDia` \| `diasDeLaSemana` \| `finDeSemana` \| `cadaSemana` \| `cadaDosSemanas` \| `cadaCuatroSemanas` \| `cadaMes` \| `cadaDosMeses` \| `cadaTresMeses` \| `cadaCuatroMeses` \| `cadaSeisMeses` \| `cadaAnio` — Frecuencia.
- `fecha_inicio` · string — Inicio de la recurrencia (por defecto la fecha) (AAAA-MM-DD)
- `fecha_fin` · string — Fin de la recurrencia (opcional) (AAAA-MM-DD)
- `dias_semana` · lista de integer — Solo para recurrencia 'diasDeLaSemana': días 1-7 (1 = lunes, 7 = domingo).
- `cliente_id` · string — Cliente relacionado (UUID)
- `cliente` · string — Nombre del cliente (alternativa a cliente_id).
- `cotizacion_id` · string — Cotización relacionada (UUID)
- `cotizacion_folio` · string — Folio de la cotización relacionada.
- `activo` · boolean — Activo (por defecto true).
- `icon_key` · string — Ícono (opcional).

### actualizar_recordatorio

**Actualizar recordatorio** · permiso: Escritura

Edita un recordatorio. Solo envía los campos que cambian.

Parámetros:

- `id` · string **(obligatorio)** — Id del recordatorio (UUID)
- `nombre` · string — Título del recordatorio.
- `descripcion` · string — Descripción.
- `fecha` · string — Fecha del recordatorio (AAAA-MM-DD)
- `recurrente` · boolean — Si se repite.
- `recurrencia` · `ninguna` \| `cadaDia` \| `diasDeLaSemana` \| `finDeSemana` \| `cadaSemana` \| `cadaDosSemanas` \| `cadaCuatroSemanas` \| `cadaMes` \| `cadaDosMeses` \| `cadaTresMeses` \| `cadaCuatroMeses` \| `cadaSeisMeses` \| `cadaAnio` — Frecuencia.
- `fecha_inicio` · string — Inicio de la recurrencia (por defecto la fecha) (AAAA-MM-DD)
- `fecha_fin` · string — Fin de la recurrencia (opcional) (AAAA-MM-DD)
- `dias_semana` · lista de integer — Solo para recurrencia 'diasDeLaSemana': días 1-7 (1 = lunes, 7 = domingo).
- `cliente_id` · string — Cliente relacionado (UUID)
- `cliente` · string — Nombre del cliente (alternativa a cliente_id).
- `cotizacion_id` · string — Cotización relacionada (UUID)
- `cotizacion_folio` · string — Folio de la cotización relacionada.
- `activo` · boolean — Activo (por defecto true).
- `icon_key` · string — Ícono (opcional).

### eliminar_recordatorio

**Eliminar recordatorio** · permiso: Eliminación

Elimina un recordatorio.

Parámetros:

- `id` · string **(obligatorio)** — Id del recordatorio (UUID)

## Empresa y equipo

### obtener_empresa

**Obtener datos de la empresa** · permiso: Lectura

Datos fiscales, de contacto, localización, impuestos y textos por defecto de la empresa.

Sin parámetros.

### actualizar_datos_empresa

**Actualizar datos de la empresa** · permiso: Administración

Actualiza datos fiscales y de contacto de la empresa. Solo envía lo que cambia. (El diseño del PDF no se modifica.)

Parámetros:

- `nombre_comercial` · string — Nombre comercial.
- `nombre_fiscal` · string — Razón social.
- `rfc` · string — RFC.
- `telefono` · string — Teléfono.
- `correo` · string — Correo.
- `sitio_web` · string — Sitio web.
- `direccion` · string — Dirección completa en una línea.
- `calle` · string — Calle y número.
- `apartamento_suite` · string — Interior / suite.
- `ciudad` · string — Ciudad.
- `estado_provincia` · string — Estado.
- `codigo_postal` · string — Código postal.
- `pais` · string — País.
- `logo_url` · string — URL pública del logo.

### listar_miembros

**Listar miembros del equipo** · permiso: Lectura

Lista los usuarios de la empresa con su rol.

Sin parámetros.

### invitar_miembro

**Invitar miembro** · permiso: Administración

Invita por correo a un usuario existente de Cotimax a unirse a la empresa.

Parámetros:

- `correo` · string **(obligatorio)** — Correo del usuario a invitar.

### cambiar_rol_miembro

**Cambiar rol de miembro** · permiso: Administración

Cambia el rol de un miembro (admin o usuario).

Parámetros:

- `usuario_id` · string **(obligatorio)** — Id del usuario (UUID)
- `rol` · `admin` \| `usuario` **(obligatorio)** — Nuevo rol.

### actualizar_mi_nombre

**Actualizar mi nombre** · permiso: Administración

Cambia el nombre visible del usuario dueño de esta API key.

Parámetros:

- `nombre` · string **(obligatorio)** — Nuevo nombre.
