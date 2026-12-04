-- =============================================================================
-- 0052 · API keys por usuario + puerta de entrada para el servidor MCP
-- -----------------------------------------------------------------------------
-- Permite que agentes externos (Muse u otros clientes MCP) operen Cotimax con
-- una API key personal, reutilizando EXACTAMENTE las mismas funciones RPC que
-- usa la app. Cada llamada se ejecuta "como" el usuario dueño de la llave, por
-- lo que todas las reglas existentes (aislamiento por empresa, roles, límites,
-- cálculos de totales, folios, etc.) se siguen aplicando sin duplicarlas.
--
-- Contenido:
--   1. Tabla api_keys            (solo se guarda el hash SHA-256 de la llave)
--   2. Tabla api_key_logs        (bitácora de uso, sin parámetros sensibles)
--   3. Tabla api_operaciones     (lista blanca: operación -> función + permiso)
--   4. create_api_key / list_api_keys / revoke_api_key   (para la app)
--   5. Funciones de lectura extra para el MCP (producto, cotización, folio...)
--   6. api_key_context / api_execute  (solo service_role -> Edge Function)
--
-- Es idempotente: se puede ejecutar más de una vez sin romper nada.
-- =============================================================================

create extension if not exists pgcrypto with schema extensions;

-- -----------------------------------------------------------------------------
-- 1. API keys
-- -----------------------------------------------------------------------------
create table if not exists public.api_keys (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references auth.users(id) on delete cascade,
  empresa_id uuid not null references public.empresas(id) on delete cascade,
  nombre text not null,
  prefijo text not null,
  key_hash text not null unique,
  permisos text[] not null default array['lectura', 'escritura']::text[],
  usos bigint not null default 0,
  ultimo_uso_at timestamptz,
  expira_at timestamptz,
  revocada_at timestamptz,
  created_at timestamptz not null default timezone('utc', now()),
  constraint api_keys_nombre_len check (char_length(btrim(nombre)) between 1 and 80),
  constraint api_keys_permisos_validos check (
    permisos <@ array['lectura', 'escritura', 'eliminacion', 'administracion']::text[]
    and cardinality(permisos) > 0
  )
);

create index if not exists api_keys_usuario_idx
  on public.api_keys (usuario_id, empresa_id);

alter table public.api_keys enable row level security;

drop policy if exists api_keys_select_own on public.api_keys;
create policy api_keys_select_own on public.api_keys
  for select to authenticated
  using (usuario_id = auth.uid());
-- Sin políticas de insert/update/delete: solo se modifican vía funciones.

-- -----------------------------------------------------------------------------
-- 2. Bitácora de uso
-- -----------------------------------------------------------------------------
create table if not exists public.api_key_logs (
  id bigserial primary key,
  api_key_id uuid not null references public.api_keys(id) on delete cascade,
  operacion text not null,
  ok boolean not null,
  error text,
  duracion_ms integer,
  created_at timestamptz not null default timezone('utc', now())
);

create index if not exists api_key_logs_key_idx
  on public.api_key_logs (api_key_id, created_at desc);

alter table public.api_key_logs enable row level security;

drop policy if exists api_key_logs_select_own on public.api_key_logs;
create policy api_key_logs_select_own on public.api_key_logs
  for select to authenticated
  using (
    exists (
      select 1 from public.api_keys k
      where k.id = api_key_logs.api_key_id and k.usuario_id = auth.uid()
    )
  );

-- -----------------------------------------------------------------------------
-- 3. Lista blanca de operaciones expuestas por API/MCP
--    permiso: lectura | escritura | eliminacion | administracion
-- -----------------------------------------------------------------------------
create table if not exists public.api_operaciones (
  operacion text primary key,
  funcion text not null,
  permiso text not null check (
    permiso in ('lectura', 'escritura', 'eliminacion', 'administracion')
  ),
  descripcion text not null default ''
);

alter table public.api_operaciones enable row level security;
drop policy if exists api_operaciones_read on public.api_operaciones;
create policy api_operaciones_read on public.api_operaciones
  for select to authenticated using (true);

insert into public.api_operaciones (operacion, funcion, permiso, descripcion) values
  -- Contexto
  ('get_usuario_actual',               'get_usuario_actual',               'lectura',        'Usuario dueño de la llave'),
  ('get_empresa_actual',               'get_empresa_actual',               'lectura',        'Empresa, localización, impuestos y textos por defecto'),
  ('list_miembros_empresa_actual',     'list_miembros_empresa_actual',     'lectura',        'Miembros del equipo'),
  -- Clientes
  ('list_clientes',                    'list_clientes',                    'lectura',        'Buscar/listar clientes'),
  ('upsert_cliente',                   'upsert_cliente',                   'escritura',      'Crear o actualizar cliente'),
  ('toggle_cliente_activo',            'toggle_cliente_activo',            'escritura',      'Activar/desactivar cliente'),
  ('delete_cliente',                   'delete_cliente',                   'eliminacion',    'Eliminar cliente'),
  -- Proveedores
  ('list_proveedores',                 'list_proveedores',                 'lectura',        'Buscar/listar proveedores'),
  ('upsert_proveedor',                 'upsert_proveedor',                 'escritura',      'Crear o actualizar proveedor'),
  ('toggle_proveedor_activo',          'toggle_proveedor_activo',          'escritura',      'Activar/desactivar proveedor'),
  ('delete_proveedor',                 'delete_proveedor',                 'eliminacion',    'Eliminar proveedor'),
  -- Productos
  ('list_productos',                   'list_productos',                   'lectura',        'Buscar/listar productos y servicios'),
  ('api_get_producto',                 'api_get_producto',                 'lectura',        'Producto completo con componentes y precios por rango'),
  ('upsert_producto',                  'upsert_producto',                  'escritura',      'Crear o actualizar producto/servicio'),
  ('delete_producto',                  'delete_producto',                  'eliminacion',    'Eliminar producto/servicio'),
  -- Materiales
  ('list_materiales',                  'list_materiales',                  'lectura',        'Buscar/listar materiales e insumos'),
  ('upsert_material',                  'upsert_material',                  'escritura',      'Crear o actualizar material'),
  ('delete_material',                  'delete_material',                  'eliminacion',    'Eliminar material'),
  -- Cotizaciones
  ('list_cotizaciones',                'list_cotizaciones',                'lectura',        'Buscar/listar cotizaciones'),
  ('list_cotizacion_detalles',         'list_cotizacion_detalles',         'lectura',        'Líneas de cotizaciones'),
  ('api_get_cotizacion',               'api_get_cotizacion',               'lectura',        'Cotización completa con cliente y líneas'),
  ('api_siguiente_folio',              'api_siguiente_folio',              'lectura',        'Siguiente folio sugerido'),
  ('api_siguiente_numero',             'api_siguiente_numero',             'lectura',        'Siguiente número de cliente/proveedor'),
  ('upsert_cotizacion',                'upsert_cotizacion',                'escritura',      'Crear o actualizar cotización'),
  ('update_cotizacion_status',         'update_cotizacion_status',         'escritura',      'Cambiar estatus de cotización'),
  ('mark_cotizacion_pagada',           'mark_cotizacion_pagada',           'escritura',      'Marcar cotización como pagada'),
  ('desmarcar_cotizacion_pagada',      'desmarcar_cotizacion_pagada',      'escritura',      'Quitar marca de pagada'),
  ('delete_cotizacion',                'delete_cotizacion',                'eliminacion',    'Eliminar cotización'),
  -- Ingresos
  ('list_ingresos',                    'list_ingresos',                    'lectura',        'Listar ingresos'),
  ('list_ingreso_categorias',          'list_ingreso_categorias',          'lectura',        'Categorías de ingresos'),
  ('upsert_ingreso',                   'upsert_ingreso',                   'escritura',      'Crear o actualizar ingreso'),
  ('upsert_ingreso_categoria',         'upsert_ingreso_categoria',         'escritura',      'Crear categoría de ingreso'),
  ('update_ingreso_categoria',         'update_ingreso_categoria',         'escritura',      'Editar categoría de ingreso'),
  ('process_recurrent_ingresos',       'process_recurrent_ingresos',       'escritura',      'Generar ingresos recurrentes pendientes'),
  ('delete_ingreso',                   'delete_ingreso',                   'eliminacion',    'Eliminar ingreso'),
  ('delete_ingreso_categoria',         'delete_ingreso_categoria',         'eliminacion',    'Eliminar categoría de ingreso'),
  -- Gastos
  ('list_gastos',                      'list_gastos',                      'lectura',        'Listar gastos'),
  ('list_gastos_recurrentes',          'list_gastos_recurrentes',          'lectura',        'Listar plantillas de gastos recurrentes'),
  ('list_gasto_categorias',            'list_gasto_categorias',            'lectura',        'Categorías de gastos'),
  ('upsert_gasto',                     'upsert_gasto',                     'escritura',      'Crear o actualizar gasto'),
  ('upsert_gasto_categoria',           'upsert_gasto_categoria',           'escritura',      'Crear categoría de gasto'),
  ('update_gasto_categoria',           'update_gasto_categoria',           'escritura',      'Editar categoría de gasto'),
  ('process_recurrent_gastos',         'process_recurrent_gastos',         'escritura',      'Generar gastos recurrentes pendientes'),
  ('delete_gasto',                     'delete_gasto',                     'eliminacion',    'Eliminar gasto'),
  ('delete_gasto_categoria',           'delete_gasto_categoria',           'eliminacion',    'Eliminar categoría de gasto'),
  -- Recordatorios
  ('list_recordatorios',               'list_recordatorios',               'lectura',        'Listar recordatorios'),
  ('upsert_recordatorio',              'upsert_recordatorio',              'escritura',      'Crear o actualizar recordatorio'),
  ('delete_recordatorio',              'delete_recordatorio',              'eliminacion',    'Eliminar recordatorio'),
  -- Administración (empresa / equipo / perfil)
  ('update_empresa_datos_actual',      'update_empresa_datos_actual',      'administracion', 'Actualizar datos fiscales y de contacto de la empresa'),
  ('update_usuario_actual',            'update_usuario_actual',            'administracion', 'Actualizar nombre del usuario'),
  ('invite_usuario_by_email_to_current_empresa', 'invite_usuario_by_email_to_current_empresa', 'administracion', 'Invitar miembro por correo'),
  ('update_miembro_rol_empresa_actual','update_miembro_rol_empresa_actual','administracion', 'Cambiar rol de un miembro')
on conflict (operacion) do update
  set funcion = excluded.funcion,
      permiso = excluded.permiso,
      descripcion = excluded.descripcion;

-- -----------------------------------------------------------------------------
-- 4. Gestión de llaves desde la app (usuario autenticado)
-- -----------------------------------------------------------------------------
create or replace function public.create_api_key(
  p_nombre text,
  p_permisos text[] default array['lectura', 'escritura']::text[],
  p_expira_dias integer default null
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_usuario_id uuid := auth.uid();
  v_empresa_id uuid := public.app_current_empresa_id();
  v_nombre text := btrim(coalesce(p_nombre, ''));
  v_permisos text[];
  v_key text;
  v_id uuid;
  v_expira timestamptz;
  v_activas integer;
begin
  if v_usuario_id is null then
    raise exception 'Debes iniciar sesión para crear una API key.' using errcode = '28000';
  end if;
  if v_empresa_id is null then
    raise exception 'No tienes una empresa activa.' using errcode = '42501';
  end if;
  if v_nombre = '' then
    raise exception 'Escribe un nombre para identificar la API key.' using errcode = '22023';
  end if;

  select coalesce(array_agg(distinct x order by x), '{}')
    into v_permisos
  from unnest(coalesce(p_permisos, array['lectura']::text[])) x
  where x in ('lectura', 'escritura', 'eliminacion', 'administracion');

  if cardinality(v_permisos) = 0 then
    raise exception 'Selecciona al menos un permiso válido.' using errcode = '22023';
  end if;

  -- 'administracion' solo para administradores de la empresa.
  if 'administracion' = any(v_permisos)
     and not public.app_is_admin_for_empresa(v_empresa_id) then
    raise exception 'Solo un administrador puede crear llaves con permiso de administración.'
      using errcode = '42501';
  end if;

  select count(*) into v_activas
  from public.api_keys
  where usuario_id = v_usuario_id and revocada_at is null;
  if v_activas >= 20 then
    raise exception 'Alcanzaste el máximo de 20 API keys activas. Revoca alguna primero.'
      using errcode = '54000';
  end if;

  if p_expira_dias is not null and p_expira_dias > 0 then
    v_expira := timezone('utc', now()) + make_interval(days => p_expira_dias);
  end if;

  v_key := 'ctmx_' || encode(extensions.gen_random_bytes(24), 'hex');

  insert into public.api_keys (usuario_id, empresa_id, nombre, prefijo, key_hash, permisos, expira_at)
  values (
    v_usuario_id,
    v_empresa_id,
    v_nombre,
    left(v_key, 13),
    encode(extensions.digest(v_key, 'sha256'), 'hex'),
    v_permisos,
    v_expira
  )
  returning id into v_id;

  -- La llave en texto plano SOLO se devuelve aquí, una única vez.
  return jsonb_build_object(
    'id', v_id,
    'nombre', v_nombre,
    'api_key', v_key,
    'prefijo', left(v_key, 13),
    'permisos', to_jsonb(v_permisos),
    'expira_at', v_expira
  );
end;
$$;

create or replace function public.list_api_keys()
returns table (
  id uuid,
  nombre text,
  prefijo text,
  permisos text[],
  usos bigint,
  ultimo_uso_at timestamptz,
  expira_at timestamptz,
  revocada_at timestamptz,
  created_at timestamptz
)
language sql
stable
security definer
set search_path = public
as $$
  select k.id, k.nombre, k.prefijo, k.permisos, k.usos, k.ultimo_uso_at,
         k.expira_at, k.revocada_at, k.created_at
  from public.api_keys k
  where k.usuario_id = auth.uid()
    and k.empresa_id = public.app_current_empresa_id()
  order by (k.revocada_at is null) desc, k.created_at desc;
$$;

create or replace function public.revoke_api_key(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  update public.api_keys
     set revocada_at = coalesce(revocada_at, timezone('utc', now()))
   where id = p_id and usuario_id = auth.uid();
  if not found then
    raise exception 'API key no encontrada.' using errcode = 'P0002';
  end if;
end;
$$;

revoke all on function public.create_api_key(text, text[], integer) from public, anon;
revoke all on function public.list_api_keys() from public, anon;
revoke all on function public.revoke_api_key(uuid) from public, anon;
grant execute on function public.create_api_key(text, text[], integer) to authenticated;
grant execute on function public.list_api_keys() to authenticated;
grant execute on function public.revoke_api_key(uuid) to authenticated;

-- -----------------------------------------------------------------------------
-- 5. Lecturas adicionales que necesita el MCP (respetan la empresa activa)
-- -----------------------------------------------------------------------------

-- Producto completo: incluye tasa de impuesto, cantidades, componentes y rangos.
create or replace function public.api_get_producto(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_empresa_id uuid := public.app_current_empresa_id();
  v_result jsonb;
begin
  perform public.app_require_company_access(v_empresa_id);

  select to_jsonb(p)
    || jsonb_build_object(
      'componentes', coalesce((
        select jsonb_agg(
          to_jsonb(c) || jsonb_build_object('material_nombre', m.nombre)
          order by c.orden
        )
        from public.producto_componentes c
        left join public.materiales_insumos m on m.id = c.material_id
        where c.producto_id = p.id
      ), '[]'::jsonb),
      'precios_por_rango', coalesce((
        select jsonb_agg(to_jsonb(r) order by r.cantidad_desde)
        from public.producto_precios_rango r
        where r.producto_id = p.id
      ), '[]'::jsonb)
    )
  into v_result
  from public.productos_servicios p
  where p.id = p_id and p.empresa_id = v_empresa_id;

  if v_result is null then
    raise exception 'Producto no encontrado.' using errcode = 'P0002';
  end if;
  return v_result;
end;
$$;

-- Cotización completa: encabezado + cliente + líneas.
create or replace function public.api_get_cotizacion(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_empresa_id uuid := public.app_current_empresa_id();
  v_result jsonb;
begin
  perform public.app_require_company_access(v_empresa_id);

  select to_jsonb(q)
    || jsonb_build_object(
      'cliente', (
        select jsonb_build_object(
          'id', cl.id, 'nombre', cl.nombre, 'empresa', cl.empresa,
          'correo', cl.correo, 'telefono', cl.telefono, 'rfc_cif_nif', cl.rfc_cif_nif
        )
        from public.clientes cl where cl.id = q.cliente_id
      ),
      'lineas', coalesce((
        select jsonb_agg(to_jsonb(d) order by d.orden)
        from public.cotizacion_detalles d
        where d.cotizacion_id = q.id
      ), '[]'::jsonb)
    )
  into v_result
  from public.cotizaciones q
  where q.id = p_id and q.empresa_id = v_empresa_id;

  if v_result is null then
    raise exception 'Cotización no encontrada.' using errcode = 'P0002';
  end if;
  return v_result;
end;
$$;

-- Siguiente folio con la MISMA regla que la app (_nextQuoteFolioSuggestion):
-- toma el número más alto encontrado en los folios y conserva su ancho.
create or replace function public.api_siguiente_folio()
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_empresa_id uuid := public.app_current_empresa_id();
  v_max bigint := 0;
  v_width integer := 4;
  r record;
begin
  perform public.app_require_company_access(v_empresa_id);
  for r in
    select m[1] as digits
    from public.cotizaciones q,
         regexp_matches(q.folio, '(\d+)', 'g') as m
    where q.empresa_id = v_empresa_id
      and length(m[1]) <= 18
  loop
    if r.digits::bigint > v_max then
      v_max := r.digits::bigint;
      v_width := length(r.digits);
    end if;
  end loop;
  return 'COT-' || lpad((v_max + 1)::text, v_width, '0');
end;
$$;

-- Siguiente número de cliente o proveedor (misma regla que nextSequentialValue).
create or replace function public.api_siguiente_numero(p_entidad text)
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_empresa_id uuid := public.app_current_empresa_id();
  v_max bigint := 0;
  v_width integer := 1;
  v_digits text;
begin
  perform public.app_require_company_access(v_empresa_id);
  for v_digits in
    execute format(
      'select regexp_replace(coalesce(numero, %L), %L, %L, %L) from public.%I where empresa_id = $1',
      '', '[^0-9]', '', 'g',
      case lower(coalesce(p_entidad, ''))
        when 'proveedor' then 'proveedores'
        when 'proveedores' then 'proveedores'
        else 'clientes'
      end
    ) using v_empresa_id
  loop
    if v_digits <> '' and length(v_digits) <= 18 then
      if v_digits::bigint > v_max then v_max := v_digits::bigint; end if;
      if length(v_digits) > v_width then v_width := length(v_digits); end if;
    end if;
  end loop;
  return lpad((v_max + 1)::text, v_width, '0');
end;
$$;

revoke all on function public.api_get_producto(uuid) from public, anon;
revoke all on function public.api_get_cotizacion(uuid) from public, anon;
revoke all on function public.api_siguiente_folio() from public, anon;
revoke all on function public.api_siguiente_numero(text) from public, anon;
grant execute on function public.api_get_producto(uuid) to authenticated, service_role;
grant execute on function public.api_get_cotizacion(uuid) to authenticated, service_role;
grant execute on function public.api_siguiente_folio() to authenticated, service_role;
grant execute on function public.api_siguiente_numero(text) to authenticated, service_role;

-- -----------------------------------------------------------------------------
-- 6. Puerta de entrada para la Edge Function (SOLO service_role)
-- -----------------------------------------------------------------------------

-- Valida la llave y devuelve su contexto (no ejecuta ninguna operación).
create or replace function public.api_key_context(p_api_key text)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  k public.api_keys%rowtype;
begin
  select * into k
  from public.api_keys
  where key_hash = encode(extensions.digest(coalesce(p_api_key, ''), 'sha256'), 'hex');

  if not found then
    return jsonb_build_object('ok', false, 'error', 'API key inválida.');
  end if;
  if k.revocada_at is not null then
    return jsonb_build_object('ok', false, 'error', 'Esta API key fue revocada.');
  end if;
  if k.expira_at is not null and k.expira_at < timezone('utc', now()) then
    return jsonb_build_object('ok', false, 'error', 'Esta API key expiró.');
  end if;

  return jsonb_build_object(
    'ok', true,
    'api_key_id', k.id,
    'nombre', k.nombre,
    'usuario_id', k.usuario_id,
    'empresa_id', k.empresa_id,
    'permisos', to_jsonb(k.permisos),
    'empresa_nombre', (select coalesce(nullif(e.nombre_comercial, ''), e.nombre_fiscal)
                       from public.empresas e where e.id = k.empresa_id)
  );
end;
$$;

-- Ejecuta una operación de la lista blanca como el usuario dueño de la llave.
-- Construye la llamada con parámetros nombrados a partir de p_params (jsonb),
-- tipando cada argumento con la firma real de la función en pg_proc.
create or replace function public.api_execute(
  p_api_key text,
  p_operacion text,
  p_params jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  k public.api_keys%rowtype;
  op public.api_operaciones%rowtype;
  v_params jsonb := coalesce(p_params, '{}'::jsonb);
  v_proc record;
  v_args text := '';
  v_name text;
  v_type oid;
  v_typname text;
  v_val jsonb;
  v_expr text;
  v_sql text;
  v_result jsonb;
  v_started timestamptz := clock_timestamp();
  v_error text;
  i integer;
begin
  if jsonb_typeof(v_params) <> 'object' then
    return jsonb_build_object('ok', false, 'error', 'Los parámetros deben ser un objeto JSON.');
  end if;

  -- 1) Llave
  select * into k
  from public.api_keys
  where key_hash = encode(extensions.digest(coalesce(p_api_key, ''), 'sha256'), 'hex');
  if not found or k.revocada_at is not null
     or (k.expira_at is not null and k.expira_at < timezone('utc', now())) then
    return jsonb_build_object('ok', false, 'error', 'API key inválida, revocada o expirada.');
  end if;

  -- 2) Operación permitida y permiso
  select * into op from public.api_operaciones where operacion = p_operacion;
  if not found then
    return jsonb_build_object('ok', false, 'error', format('Operación no permitida: %s', p_operacion));
  end if;
  if not (op.permiso = any(k.permisos)) then
    return jsonb_build_object(
      'ok', false,
      'error', format('Esta API key no tiene el permiso "%s" requerido por %s.', op.permiso, op.operacion)
    );
  end if;

  begin
    -- 3) Actuar como el usuario dueño de la llave (solo dura esta transacción).
    perform set_config(
      'request.jwt.claims',
      jsonb_build_object('sub', k.usuario_id, 'role', 'authenticated', 'aud', 'authenticated')::text,
      true
    );
    perform set_config('request.jwt.claim.sub', k.usuario_id::text, true);
    perform set_config('request.jwt.claim.role', 'authenticated', true);

    if public.app_current_empresa_id() is distinct from k.empresa_id then
      raise exception 'La API key pertenece a otra empresa. Genera una nueva desde Cotimax.'
        using errcode = '42501';
    end if;

    -- 4) Resolver la función (si hay varias versiones, la más reciente que
    --    acepte todos los parámetros enviados).
    select p.oid, p.pronargs, p.proretset, p.prorettype,
           p.proargtypes::oid[] as argtypes,
           coalesce(p.proargnames, '{}'::text[]) as argnames
      into v_proc
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = op.funcion
      and not exists (
        select 1
        from jsonb_object_keys(v_params) as key
        where not key = any(coalesce((p.proargnames)[1:p.pronargs], '{}'::text[]))
      )
    order by p.oid desc
    limit 1;

    if not found then
      raise exception 'Parámetros no válidos para %: %',
        op.operacion, (select string_agg(x, ', ') from jsonb_object_keys(v_params) x)
        using errcode = '22023';
    end if;

    -- 5) Construir argumentos nombrados con su tipo real.
    for i in 1 .. v_proc.pronargs loop
      v_name := v_proc.argnames[i];
      continue when v_name is null or not (v_params ? v_name);
      v_type := v_proc.argtypes[i - 1];          -- oidvector -> oid[] es base 0
      v_typname := format_type(v_type, null);
      v_val := v_params -> v_name;

      if v_type in ('jsonb'::regtype, 'json'::regtype) then
        v_expr := format('%L::%s', v_val::text, v_typname);
      elsif jsonb_typeof(v_val) = 'null' then
        v_expr := format('NULL::%s', v_typname);
      elsif jsonb_typeof(v_val) = 'array' then
        v_expr := format(
          '(select array_agg(x) from jsonb_array_elements_text(%L::jsonb) x)::%s',
          v_val::text, v_typname
        );
      else
        v_expr := format('%L::%s', v_params ->> v_name, v_typname);
      end if;

      v_args := v_args || case when v_args = '' then '' else ', ' end
                || format('%I => %s', v_name, v_expr);
    end loop;

    -- 6) Ejecutar
    if v_proc.proretset then
      v_sql := format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I(%s) r',
        op.funcion, v_args
      );
      execute v_sql into v_result;
    elsif v_proc.prorettype = 'void'::regtype then
      execute format('select public.%I(%s)', op.funcion, v_args);
      v_result := 'true'::jsonb;
    else
      execute format('select to_jsonb(public.%I(%s))', op.funcion, v_args) into v_result;
    end if;

  exception when others then
    v_error := sqlerrm;
  end;

  -- 7) Bitácora (fuera del bloque para que se guarde también en errores)
  insert into public.api_key_logs (api_key_id, operacion, ok, error, duracion_ms)
  values (
    k.id, op.operacion, v_error is null, left(v_error, 500),
    (extract(epoch from clock_timestamp() - v_started) * 1000)::integer
  );
  update public.api_keys
     set usos = usos + 1, ultimo_uso_at = timezone('utc', now())
   where id = k.id;

  if v_error is not null then
    return jsonb_build_object('ok', false, 'error', v_error);
  end if;
  return jsonb_build_object('ok', true, 'data', v_result);
end;
$$;

revoke all on function public.api_key_context(text) from public, anon, authenticated;
revoke all on function public.api_execute(text, text, jsonb) from public, anon, authenticated;
grant execute on function public.api_key_context(text) to service_role;
grant execute on function public.api_execute(text, text, jsonb) to service_role;

-- Limpieza opcional de bitácora (> 90 días). Puedes programarla con pg_cron.
create or replace function public.api_key_logs_cleanup(p_days integer default 90)
returns integer
language sql
security definer
set search_path = public
as $$
  with d as (
    delete from public.api_key_logs
    where created_at < timezone('utc', now()) - make_interval(days => greatest(p_days, 7))
    returning 1
  )
  select count(*)::integer from d;
$$;
revoke all on function public.api_key_logs_cleanup(integer) from public, anon, authenticated;
grant execute on function public.api_key_logs_cleanup(integer) to service_role;
