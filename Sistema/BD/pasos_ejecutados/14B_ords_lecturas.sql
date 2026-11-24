-- =====================================================================
-- AGUATERA - Paso 14B: servicio REST de lecturas (ORDS)
-- Ejecutar conectado como AGUATERA. Se puede repetir: borra y recrea el modulo.
--
--   POST /ords/aguatera/v1/lecturas
--
-- Recibe una lectura de un nodo (enviada por la pasarela local), llama a
-- PKG_NODO.RECIBIR_LECTURA y confirma la transaccion.
--   200  ACEPTADA o REPETIDA_IDEMPOTENTE (el reenvio es seguro)
--   422  DESCARTADA (la pasarela no debe reintentar)
--   400  JSON invalido o error interno (mensaje generico, sin detalles)
-- La proteccion (OAuth2) se agrega en el paso 14C; mientras tanto el
-- esquema tiene p_auto_rest_auth = true, por lo que nada queda publico.
-- =====================================================================

set define off
set serveroutput on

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

prompt
prompt === Modulo y manejador creados ===
column module_name format a12
column uri_template format a12
column method format a8
column source_type format a24
select m.name as module_name, t.uri_template, h.method, h.source_type
  from user_ords_modules m
  join user_ords_templates t on t.module_id = m.id
  join user_ords_handlers  h on h.template_id = t.id
 where m.name = 'lecturas';
