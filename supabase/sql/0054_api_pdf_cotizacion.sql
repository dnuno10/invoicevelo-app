-- =============================================================================
-- 0054 · PDF de cotizaciones desde la API/MCP
-- -----------------------------------------------------------------------------
-- 1. api_pdf_cotizacion_datos(p_id): todo lo que el motor de PDF necesita en una
--    sola llamada (cotización, cliente, líneas y empresa con su diseño).
-- 2. Operación 'api_pdf_cotizacion_datos' (permiso: lectura) en la lista blanca.
-- 3. Bucket privado 'cotizaciones-pdf' donde la Edge Function guarda los PDF
--    generados; se entregan con enlaces firmados que caducan.
-- Requiere 0052 y 0053. Idempotente.
-- =============================================================================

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
    -- Misma consulta que la app: clientes.* filtrado por empresa.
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
    'empresa', public.get_empresa_actual()
  );
end;
$$;

revoke all on function public.api_pdf_cotizacion_datos(uuid) from public, anon;
grant execute on function public.api_pdf_cotizacion_datos(uuid) to authenticated, service_role;

insert into public.api_operaciones (operacion, funcion, permiso, descripcion) values
  ('api_pdf_cotizacion_datos', 'api_pdf_cotizacion_datos', 'lectura',
   'Datos completos para generar el PDF de una cotización')
on conflict (operacion) do update
  set funcion = excluded.funcion,
      permiso = excluded.permiso,
      descripcion = excluded.descripcion;

-- Bucket privado: solo la Edge Function (service_role) escribe y firma enlaces.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('cotizaciones-pdf', 'cotizaciones-pdf', false, 10485760, array['application/pdf'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;
