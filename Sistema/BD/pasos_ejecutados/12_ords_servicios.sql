-- =====================================================================
-- AGUATERA - 12_ords_servicios.sql
-- Servicios REST (ORDS) para la pasarela local. Ejecutar como AGUATERA,
-- DESPUES de 09_procesos.sql (los servicios llaman a PKG_NODO y PKG_CORTE).
-- Se puede repetir: borra y recrea los modulos. No toca la seguridad
-- (eso es 13_ords_seguridad.sql), asi que repetirlo no cambia el secreto
-- del cliente OAuth.
--
--   POST /ords/aguatera/v1/lecturas
--        Recibe la lectura de un nodo y la procesa con PKG_NODO.
--        200 aceptada o reenvio identico | 422 descartada | 400 mensaje invalido
--        403 el cliente OAuth no corresponde a la prestadora indicada
--   POST /ords/aguatera/v1/ordenes/tomar
--        Entrega las ordenes pendientes (CERRAR / ABRIR) y las marca ENVIADA.
--        200 con la lista (vacia si no hay) | 400 mensaje invalido | 403 cliente de otra prestadora
-- =====================================================================

set define off
set serveroutput on

-- Habilita el esquema para REST con proteccion automatica: ninguna ruta
-- queda publica por omision. Repetirlo no cambia nada.
begin
  ords.enable_schema(
    p_enabled             => true,
    p_schema              => 'AGUATERA',
    p_url_mapping_type    => 'BASE_PATH',
    p_url_mapping_pattern => 'aguatera',
    p_auto_rest_auth      => true);
  commit;
end;
/

-- ---------------------------------------------------------------------
-- Modulo lecturas
-- ---------------------------------------------------------------------
begin
  begin
    ords.delete_module(p_module_name => 'lecturas');
  exception when others then
    null;   -- no existia todavia
  end;

  ords.define_module(
    p_module_name    => 'lecturas',
    p_base_path      => '/v1/',
    p_items_per_page => 0,
    p_status         => 'PUBLISHED',
    p_comments       => 'Recepcion de lecturas de los nodos de medicion');

  ords.define_template(
    p_module_name => 'lecturas',
    p_pattern     => 'lecturas');

  ords.define_handler(
    p_module_name    => 'lecturas',
    p_pattern        => 'lecturas',
    p_method         => 'POST',
    p_source_type    => ords.source_type_plsql,
    p_mimes_allowed  => 'application/json',
    p_source         => q'~
declare
  v_id_empresa        number;
  v_codigo_nodo       varchar2(50);
  v_contador          number;
  v_litros_acumulados number;
  v_texto_fecha       varchar2(40);
  v_fecha_medicion    timestamp;
  v_estado_valvula    varchar2(20);
  v_rssi_dbm          number;
  v_snr_db            number;
  v_bateria_mv        number;
  v_version_firmware  varchar2(30);
  v_resultado         varchar2(30);
  v_motivo            varchar2(500);
  v_id_lectura        number;
  v_autorizado        number;
begin
  select id_empresa, codigo_nodo, contador, litros_acumulados, texto_fecha,
         nvl(estado_valvula, 'DESCONOCIDA'), rssi_dbm, snr_db, bateria_mv, version_firmware
    into v_id_empresa, v_codigo_nodo, v_contador, v_litros_acumulados, v_texto_fecha,
         v_estado_valvula, v_rssi_dbm, v_snr_db, v_bateria_mv, v_version_firmware
    from json_table(:body_text, '$'
           columns (
             id_empresa        number        path '$.id_empresa',
             codigo_nodo       varchar2(50)  path '$.codigo_nodo',
             contador          number        path '$.contador',
             litros_acumulados number        path '$.litros_acumulados',
             texto_fecha       varchar2(40)  path '$.fecha_medicion',
             estado_valvula    varchar2(20)  path '$.estado_valvula',
             rssi_dbm          number        path '$.rssi_dbm',
             snr_db            number        path '$.snr_db',
             bateria_mv        number        path '$.bateria_mv',
             version_firmware  varchar2(30)  path '$.version_firmware'));

  -- La fecha llega en UTC con la Z final; la base guarda las horas en UTC
  begin
    v_fecha_medicion := to_timestamp(v_texto_fecha, 'YYYY-MM-DD"T"HH24:MI:SS"Z"');
  exception when others then
    v_fecha_medicion := null;
  end;

  if v_id_empresa is null or v_codigo_nodo is null or v_contador is null
     or v_litros_acumulados is null or v_fecha_medicion is null then
    rollback;
    :status_code := 400;
    owa_util.mime_header('application/json', false);
    owa_util.http_header_close;
    htp.p('{"error":"Faltan campos obligatorios o la fecha no tiene el formato AAAA-MM-DDThh:mm:ssZ"}');
    return;
  end if;

  -- El cliente OAuth solo puede informar por su propia prestadora: su nombre
  -- debe ser pasarela_empresa_<id_empresa>. :current_user es el client_id.
  select count(*) into v_autorizado
    from user_ords_clients
   where client_id = :current_user
     and name = 'pasarela_empresa_' || v_id_empresa;
  if v_autorizado = 0 then
    rollback;
    :status_code := 403;
    owa_util.mime_header('application/json', false);
    owa_util.http_header_close;
    htp.p('{"error":"Este cliente no esta autorizado para esa prestadora"}');
    return;
  end if;

  pkg_nodo.recibir_lectura(
    p_id_empresa        => v_id_empresa,
    p_codigo_nodo       => v_codigo_nodo,
    p_contador          => v_contador,
    p_litros_acumulados => v_litros_acumulados,
    p_fecha_medicion    => v_fecha_medicion,
    p_estado_valvula    => v_estado_valvula,
    p_rssi_dbm          => v_rssi_dbm,
    p_snr_db            => v_snr_db,
    p_bateria_mv        => v_bateria_mv,
    p_version_firmware  => v_version_firmware,
    p_resultado         => v_resultado,
    p_motivo            => v_motivo,
    p_id_lectura        => v_id_lectura);

  commit;

  if v_resultado = pkg_nodo.c_descartada then
    :status_code := 422;
  else
    :status_code := 200;
  end if;

  owa_util.mime_header('application/json', false);
  owa_util.http_header_close;
  htp.p(json_object(
          'resultado'  value v_resultado,
          'motivo'     value v_motivo,
          'id_lectura' value v_id_lectura
          absent on null));
exception
  when others then
    rollback;
    :status_code := 400;
    owa_util.mime_header('application/json', false);
    owa_util.http_header_close;
    htp.p('{"error":"No se pudo procesar la lectura"}');
end;
~',
    p_comments       => 'Recibe una lectura del nodo y la procesa con PKG_NODO');

  commit;
end;
/

-- ---------------------------------------------------------------------
-- Modulo ordenes
-- ---------------------------------------------------------------------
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
  v_autorizado  number;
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
  -- El cliente OAuth solo puede informar por su propia prestadora: su nombre
  -- debe ser pasarela_empresa_<id_empresa>. :current_user es el client_id.
  select count(*) into v_autorizado
    from user_ords_clients
   where client_id = :current_user
     and name = 'pasarela_empresa_' || v_id_empresa;
  if v_autorizado = 0 then
    rollback;
    :status_code := 403;
    owa_util.mime_header('application/json', false);
    owa_util.http_header_close;
    htp.p('{"error":"Este cliente no esta autorizado para esa prestadora"}');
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

  commit;
end;
/

prompt
prompt === Servicios REST publicados ===
column module_name format a12
column uri_template format a10
column method format a8
select m.name as module_name, t.uri_template, h.method
  from user_ords_modules m
  join user_ords_templates t on t.module_id = m.id
  join user_ords_handlers  h on h.template_id = t.id
 where m.name in ('lecturas', 'ordenes')
 order by m.name;

prompt
prompt 12_ords_servicios.sql terminado: 2 servicios publicados (lecturas y ordenes/tomar)
