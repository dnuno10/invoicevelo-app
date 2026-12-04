-- =============================================================================
-- 0055 · Robustez de la API/MCP
-- -----------------------------------------------------------------------------
-- 1. Idempotencia: api_execute acepta p_request_id. Si una escritura se
--    reintenta (por un corte de red o un reinicio del servidor), se devuelve el
--    resultado ya guardado en vez de ejecutarla dos veces.
-- 2. Datos de empresa "ligeros" (sin el logo en base64, que puede pesar MB).
-- 3. Logo por separado para el PDF, con su huella (md5) para cachearlo.
-- 4. El bucket cotizaciones-pdf también guarda imágenes ya optimizadas.
-- Requiere 0052, 0053 y 0054. Idempotente.
-- =============================================================================

-- 1) Registro de solicitudes ya ejecutadas --------------------------------------
create table if not exists public.api_requests (
  api_key_id uuid not null references public.api_keys(id) on delete cascade,
  request_id text not null,
  respuesta jsonb not null,
  created_at timestamptz not null default timezone('utc', now()),
  primary key (api_key_id, request_id)
);
create index if not exists api_requests_created_idx on public.api_requests (created_at);
alter table public.api_requests enable row level security;
-- Sin políticas: solo service_role (vía api_execute) la usa.

-- api_execute con p_request_id (reemplaza la versión de 0052).
drop function if exists public.api_execute(text, text, jsonb);

create or replace function public.api_execute(
  p_api_key text,
  p_operacion text,
  p_params jsonb default '{}'::jsonb,
  p_request_id text default null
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
  v_request_id text := nullif(btrim(coalesce(p_request_id, '')), '');
  v_previa jsonb;
  v_proc record;
  v_args text := '';
  v_name text;
  v_type oid;
  v_typname text;
  v_val jsonb;
  v_expr text;
  v_result jsonb;
  v_respuesta jsonb;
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

  -- 3) Idempotencia de escrituras: si esta solicitud ya se ejecutó, devolver
  --    exactamente la misma respuesta (el candado evita carreras entre reintentos).
  if v_request_id is not null and op.permiso <> 'lectura' then
    perform pg_advisory_xact_lock(hashtextextended(k.id::text || ':' || v_request_id, 0));
    select respuesta into v_previa
    from public.api_requests
    where api_key_id = k.id and request_id = v_request_id;
    if found then
      return v_previa || jsonb_build_object('repetida', true);
    end if;
  end if;

  begin
    -- 4) Actuar como el usuario dueño de la llave (solo dura esta transacción).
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

    -- 5) Resolver la función (la versión más reciente que acepte los parámetros).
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

    -- 6) Argumentos nombrados con su tipo real.
    for i in 1 .. v_proc.pronargs loop
      v_name := v_proc.argnames[i];
      continue when v_name is null or not (v_params ? v_name);
      v_type := v_proc.argtypes[i - 1];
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

    -- 7) Ejecutar
    if v_proc.proretset then
      execute format(
        'select coalesce(jsonb_agg(to_jsonb(r)), ''[]''::jsonb) from public.%I(%s) r',
        op.funcion, v_args
      ) into v_result;
    elsif v_proc.prorettype = 'void'::regtype then
      execute format('select public.%I(%s)', op.funcion, v_args);
      v_result := 'true'::jsonb;
    else
      execute format('select to_jsonb(public.%I(%s))', op.funcion, v_args) into v_result;
    end if;

  exception when others then
    v_error := sqlerrm;
  end;

  -- 8) Bitácora (también en errores)
  insert into public.api_key_logs (api_key_id, operacion, ok, error, duracion_ms)
  values (
    k.id, op.operacion, v_error is null, left(v_error, 500),
    (extract(epoch from clock_timestamp() - v_started) * 1000)::integer
  );
  update public.api_keys
     set usos = usos + 1, ultimo_uso_at = timezone('utc', now())
   where id = k.id;

  if v_error is not null then
    -- Los errores no se guardan: un reintento debe poder ejecutarse de nuevo.
    return jsonb_build_object('ok', false, 'error', v_error);
  end if;

  v_respuesta := jsonb_build_object('ok', true, 'data', v_result);
  if v_request_id is not null and op.permiso <> 'lectura' then
    insert into public.api_requests (api_key_id, request_id, respuesta)
    values (k.id, v_request_id, v_respuesta)
    on conflict (api_key_id, request_id) do nothing;
  end if;
  return v_respuesta;
end;
$$;

revoke all on function public.api_execute(text, text, jsonb, text) from public, anon, authenticated;
grant execute on function public.api_execute(text, text, jsonb, text) to service_role;

-- Limpieza: las respuestas guardadas solo se necesitan unos minutos.
create or replace function public.api_requests_cleanup(p_hours integer default 24)
returns integer
language sql
security definer
set search_path = public
as $$
  with d as (
    delete from public.api_requests
    where created_at < timezone('utc', now()) - make_interval(hours => greatest(p_hours, 1))
    returning 1
  )
  select count(*)::integer from d;
$$;
revoke all on function public.api_requests_cleanup(integer) from public, anon, authenticated;
grant execute on function public.api_requests_cleanup(integer) to service_role;

-- 2) Empresa sin el logo ---------------------------------------------------------
create or replace function public.api_get_empresa_ligera()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_empresa jsonb := public.get_empresa_actual();
  v_logo text := coalesce(v_empresa ->> 'logo_url', '');
begin
  return (v_empresa - 'logo_url') || jsonb_build_object(
    'tiene_logo', btrim(v_logo) <> '',
    'logo_hash', case when btrim(v_logo) = '' then null else md5(v_logo) end
  );
end;
$$;

-- 3) Logo completo (solo para el servidor de PDF) -------------------------------
create or replace function public.api_pdf_logo()
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_empresa_id uuid := public.app_current_empresa_id();
  v_logo text;
begin
  perform public.app_require_company_access(v_empresa_id);
  select coalesce(e.logo_url, '') into v_logo from public.empresas e where e.id = v_empresa_id;
  return v_logo;
end;
$$;

-- Datos del PDF sin el logo (llega por api_pdf_logo solo si no está en caché).
create or replace function public.api_pdf_cotizacion_datos(p_id uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_empresa_id uuid := public.app_current_empresa_id();
  v_cotizacion public.cotizaciones%rowtype;
begin
  perform public.app_require_company_access(v_empresa_id);

  select * into v_cotizacion
  from public.cotizaciones q
  where q.id = p_id and q.empresa_id = v_empresa_id;

  if not found then
    raise exception 'Cotización no encontrada.' using errcode = 'P0002';
  end if;

  return jsonb_build_object(
    'cotizacion', to_jsonb(v_cotizacion),
    'cliente', (
      select to_jsonb(c)
      from public.clientes c
      where c.id = v_cotizacion.cliente_id
        and c.empresa_id = v_empresa_id
    ),
    'detalles', coalesce((
      select jsonb_agg(to_jsonb(d) order by d.orden)
      from public.list_cotizacion_detalles(p_id) d
    ), '[]'::jsonb),
    'empresa', public.api_get_empresa_ligera()
  );
end;
$$;

revoke all on function public.api_get_empresa_ligera() from public, anon;
revoke all on function public.api_pdf_logo() from public, anon;
grant execute on function public.api_get_empresa_ligera() to authenticated, service_role;
grant execute on function public.api_pdf_logo() to authenticated, service_role;

insert into public.api_operaciones (operacion, funcion, permiso, descripcion) values
  ('api_get_empresa_ligera', 'api_get_empresa_ligera', 'lectura', 'Datos de la empresa sin el logo'),
  ('api_pdf_logo', 'api_pdf_logo', 'lectura', 'Logo de la empresa para el PDF')
on conflict (operacion) do update
  set funcion = excluded.funcion,
      permiso = excluded.permiso,
      descripcion = excluded.descripcion;

-- 4) El bucket también guarda imágenes optimizadas para el PDF ----------------
update storage.buckets
   set allowed_mime_types = array['application/pdf', 'image/png', 'image/jpeg']
 where id = 'cotizaciones-pdf';
