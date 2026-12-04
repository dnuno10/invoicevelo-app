\pset format unaligned
\pset tuples_only on
\set QUIET on
insert into auth.users (id, email, raw_user_meta_data) values ('11111111-1111-1111-1111-111111111111','daniel@test.com','{"nombre":"Daniel"}');
select set_config('request.jwt.claims','{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}',false) \g /dev/null
select public.create_empresa_inicial('CardMax', '') \g /dev/null
update public.empresas set notas_default = '[{"insert":"Gracias por su preferencia\n"}]', terminos_default = 'Precios más IVA. Anticipo 50%.';
insert into public.empresa_tasas_impuesto (empresa_id, nombre, porcentaje) select id, 'IVA 16%', 16 from public.empresas;
insert into public.empresa_tasas_impuesto (empresa_id, nombre, porcentaje) select id, 'IVA 8% frontera', 8 from public.empresas;
select 'RW=' || ((public.create_api_key('Muse', array['lectura','escritura','eliminacion','administracion']))->>'api_key');
select 'RO=' || ((public.create_api_key('Lectura', array['lectura']))->>'api_key');
