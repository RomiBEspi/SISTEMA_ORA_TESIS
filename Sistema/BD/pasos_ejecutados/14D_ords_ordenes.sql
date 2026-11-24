-- =====================================================================
-- AGUATERA - Paso 14D: servicio REST de ordenes para la pasarela local
-- Ejecutar conectado como AGUATERA. Se puede repetir.
--
--   POST /ords/aguatera/v1/ordenes/tomar
--   Cuerpo: {"id_empresa": 1, "maximo": 20}      ("maximo" es opcional: 20 por defecto, tope 100)
--
-- Entrega las ordenes PENDIENTES (CERRAR / ABRIR) de la prestadora y las
-- pasa a ENVIADA en la misma transaccion, de modo que no se entregan dos
-- veces. La orden se confirma cuando el nodo informa la valvula en su
-- siguiente lectura (POST /v1/lecturas). Si no la confirma a tiempo, el
-- proceso diario la expira (PKG_CORTE.EXPIRAR_ORDENES).
--   200  {"ordenes":[{"id_orden":..,"codigo_nodo":"..","tipo":"CERRAR","contador_orden":..}]}
--        (lista vacia si no hay nada pendiente)
--   400  JSON invalido o error interno (mensaje generico)
-- Se protege con el mismo privilegio y rol de la pasarela (priv_lecturas).
-- =====================================================================

set define off
set serveroutput on

begin
  begin
    ords.delete_module(p_module_name => 'ordenes');
  exception when others then
    null;
  end;

  ords.define_module(
    p_module_name    => 'ordenes',
    p_base_path      => '/v1/ordenes/',
    p_items_per_page => 0,
    p_status         => 'PUBLISHED',
    p_comments       => 'Entrega de ordenes de valvula a la pasarela local');

  ords.define_template(
    p_module_name => 'ordenes',
    p_pattern     => 'tomar');

  ords.define_handler(
    p_module_name   => 'ordenes',
    p_pattern       => 'tomar',
    p_method        => 'POST',
    p_source_type   => ords.source_type_plsql,
    p_mimes_allowed => 'application/json',
    p_source        => q'~
declare
  v_id_empresa  number;
  v_maximo      number;
  v_cantidad    number := 0;
  v_lista       json_array_t := json_array_t();
  v_orden       json_object_t;
  v_respuesta   json_object_t := json_object_t();
begin
  select id_empresa, nvl(maximo, 20)
    into v_id_empresa, v_maximo
    from json_table(:body_text, '$'
           columns (
             id_empresa number path '$.id_empresa',
             maximo     number path '$.maximo'));

  if v_id_empresa is null or v_maximo < 1 then
    rollback;
    :status_code := 400;
    owa_util.mime_header('application/json', false);
    owa_util.http_header_close;
    htp.p('{"error":"Falta id_empresa o el maximo es invalido"}');
    return;
  end if;
  if v_maximo > 100 then
    v_maximo := 100;
  end if;

  for r_orden in (
    select o.id_orden, n.codigo as codigo_nodo, o.tipo, o.contador_orden
      from orden_nodo o
      join nodo n on n.id_nodo = o.id_nodo
     where o.id_empresa = v_id_empresa
       and o.estado = 'PENDIENTE'
     order by o.id_orden
       for update of o.estado skip locked)
  loop
    exit when v_cantidad >= v_maximo;

    pkg_corte.marcar_orden_enviada(r_orden.id_orden);

    v_orden := json_object_t();
    v_orden.put('id_orden',       r_orden.id_orden);
    v_orden.put('codigo_nodo',    r_orden.codigo_nodo);
    v_orden.put('tipo',           r_orden.tipo);
    v_orden.put('contador_orden', r_orden.contador_orden);
    v_lista.append(v_orden);
    v_cantidad := v_cantidad + 1;
  end loop;

  commit;

  v_respuesta.put('ordenes', v_lista);
  :status_code := 200;
  owa_util.mime_header('application/json', false);
  owa_util.http_header_close;
  htp.p(v_respuesta.to_string);
exception
  when others then
    rollback;
    :status_code := 400;
    owa_util.mime_header('application/json', false);
    owa_util.http_header_close;
    htp.p('{"error":"No se pudieron entregar las ordenes"}');
end;
~',
    p_comments      => 'Entrega las ordenes pendientes y las marca como enviadas');

  -- Misma proteccion que las lecturas: privilegio y rol de la pasarela local
  begin
    ords.delete_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/ordenes/*');
  exception when others then
    null;
  end;
  ords.create_privilege_mapping(
    p_privilege_name => 'priv_lecturas',
    p_pattern        => '/v1/ordenes/*');

  commit;
end;
/

prompt
prompt === Modulo, manejador y proteccion ===
column module_name format a12
column uri_template format a10
column method format a8
select m.name as module_name, t.uri_template, h.method
  from user_ords_modules m
  join user_ords_templates t on t.module_id = m.id
  join user_ords_handlers  h on h.template_id = t.id
 where m.name in ('lecturas', 'ordenes');

column name format a28
column pattern format a20
select name, pattern from user_ords_privilege_mappings where name = 'priv_lecturas';
