-- =============================================================================
-- 0053 · Búsqueda de productos para cotizar vía API/MCP
-- -----------------------------------------------------------------------------
-- Devuelve en una sola llamada todo lo que la app usa para autollenar una línea
-- de cotización: precio base, unidad, tasa de IVA, cantidad sugerida y precios
-- por rango. Requiere haber ejecutado 0052_api_keys_mcp.sql. Idempotente.
-- =============================================================================

create or replace function public.api_buscar_productos(
  p_query text default '',
  p_solo_activos boolean default false
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_empresa_id uuid := public.app_current_empresa_id();
  v_query text := '%' || lower(btrim(coalesce(p_query, ''))) || '%';
begin
  perform public.app_require_company_access(v_empresa_id);

  return coalesce((
    select jsonb_agg(item order by item ->> 'nombre')
    from (
      select jsonb_build_object(
        'id', p.id,
        'tipo', p.tipo,
        'nombre', p.nombre,
        'descripcion', p.descripcion,
        'precio_base', p.precio_base,
        'costo_base', p.costo_base,
        'unidad_medida', p.unidad_medida,
        'sku', p.sku,
        'categoria', p.categoria_nombre_snapshot,
        'tasa_impuesto_nombre', p.tasa_impuesto_nombre,
        'cantidad_predeterminada', p.cantidad_predeterminada,
        'cantidad_maxima', p.cantidad_maxima,
        'modo_precio', p.modo_precio,
        'activo', p.activo,
        'precios_por_rango', coalesce((
          select jsonb_agg(
            jsonb_build_object(
              'cantidad_desde', r.cantidad_desde,
              'cantidad_hasta', r.cantidad_hasta,
              'precio', r.precio
            )
            order by r.cantidad_desde
          )
          from public.producto_precios_rango r
          where r.producto_id = p.id
        ), '[]'::jsonb)
      ) as item
      from public.productos_servicios p
      where p.empresa_id = v_empresa_id
        and (not coalesce(p_solo_activos, false) or p.activo)
        and (
          btrim(coalesce(p_query, '')) = ''
          or lower(p.nombre) like v_query
          or lower(p.descripcion) like v_query
          or lower(p.sku) like v_query
          or lower(p.categoria_nombre_snapshot) like v_query
        )
    ) s
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.api_buscar_productos(text, boolean) from public, anon;
grant execute on function public.api_buscar_productos(text, boolean) to authenticated, service_role;

insert into public.api_operaciones (operacion, funcion, permiso, descripcion) values
  ('api_buscar_productos', 'api_buscar_productos', 'lectura',
   'Productos con datos de autollenado para cotizar (precio, unidad, IVA, cantidad, rangos)')
on conflict (operacion) do update
  set funcion = excluded.funcion,
      permiso = excluded.permiso,
      descripcion = excluded.descripcion;
