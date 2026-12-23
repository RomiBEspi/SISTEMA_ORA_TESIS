-- M13: vistas de la aplicacion para lecturas y alertas de los nodos (CU-008 / CU-010).
-- Opcion A de calibracion: la lectura se guarda en crudo; el factor se aplica solo al mostrar.
-- Ejecutar como AGUATERA:  set define on  y  @despues_de_instalar/M13_vistas_lecturas.sql
set define on
set serveroutput on

create or replace view v_app_lectura (
  id_empresa, id_lectura, id_nodo, codigo_nodo, id_conexion, codigo_conexion, contador, fecha_local,
  litros_acumulados_crudo, consumo_crudo_l, factor_calibracion, calibrada,
  litros_acumulados_calibrado, consumo_calibrado_l,
  estado_valvula, reinicio_contador, rssi_dbm, snr_db, bateria_mv, version_firmware
) as
select l.id_empresa, l.id_lectura, l.id_nodo, n.codigo, n.id_conexion, c.codigo, l.contador_mensaje,
       cast(from_tz(l.fecha_medicion, 'UTC') at time zone 'America/Asuncion' as timestamp),
       l.litros_acumulados, l.consumo_intervalo_l,
       nvl(k.factor_calibracion, 1),
       case when k.id_calibracion is null then 'N' else 'S' end,
       round(l.litros_acumulados * nvl(k.factor_calibracion, 1), 3),
       round(l.consumo_intervalo_l * nvl(k.factor_calibracion, 1), 3),
       l.estado_valvula, l.reinicio_contador, l.rssi_dbm, l.snr_db, l.bateria_mv, l.version_firmware
  from lectura l
  join nodo n on n.id_nodo = l.id_nodo and n.id_empresa = l.id_empresa
  join conexion c on c.id_conexion = n.id_conexion
  left join calibracion k on k.id_calibracion = l.id_calibracion;

create or replace view v_app_alerta_nodo (
  id_empresa, id_alerta, id_nodo, codigo_nodo, codigo_tipo, tipo, severidad, estado,
  ocurrencias, detalle, fecha_deteccion, fecha_ultima, observacion
) as
select a.id_empresa, a.id_alerta, a.id_nodo, n.codigo, t.codigo, t.nombre, t.severidad, a.estado,
       a.ocurrencias, a.detalle,
       cast(from_tz(a.fecha_deteccion, 'UTC') at time zone 'America/Asuncion' as timestamp),
       cast(from_tz(a.fecha_ultima,    'UTC') at time zone 'America/Asuncion' as timestamp),
       a.observacion
  from alerta_nodo a
  join nodo n on n.id_nodo = a.id_nodo and n.id_empresa = a.id_empresa
  join tipo_alerta t on t.id_tipo_alerta = a.id_tipo_alerta;

prompt === Verificacion ===
select object_name, status from user_objects
 where object_name in ('V_APP_LECTURA','V_APP_ALERTA_NODO') order by 1;

select codigo_nodo, contador, to_char(fecha_local,'DD/MM HH24:MI') fecha_py,
       consumo_crudo_l, factor_calibracion factor, consumo_calibrado_l, calibrada
  from v_app_lectura where codigo_nodo = 'NODO-0002' and id_empresa = 1
 order by contador fetch first 4 rows only;

select count(*) as alertas_en_la_vista from v_app_alerta_nodo;
