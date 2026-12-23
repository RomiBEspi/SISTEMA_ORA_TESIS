-- SIM02: simula dos incidentes de comunicacion de un nodo para generar alertas reales:
--   1) un paquete con formato invalido (senal de radio imposible)  -> alerta PAQUETE_INVALIDO
--   2) un paquete que repite un contador con otros valores         -> alerta REPLAY_DETECTADO
-- Pasan por PKG_NODO.RECIBIR_LECTURA, igual que en el servicio REST. Necesita lecturas previas (SIM01).
-- Ejecutar como AGUATERA:  set define on  y  @despues_de_instalar/SIM02_simular_incidentes.sql
set define on
set serveroutput on size unlimited
set verify off
set feedback off

accept p_nodo char default 'NODO-0002' prompt 'Codigo del nodo [NODO-0002]: '

declare
  v_nodo   varchar2(50) := upper(trim('&p_nodo'));
  v_ahora  timestamp := cast(systimestamp at time zone 'UTC' as timestamp);
  v_res    varchar2(30);
  v_mot    varchar2(500);
  v_id     number;
  v_id_nodo number;
  v_litros number;
begin
  begin
    select id_nodo into v_id_nodo from nodo where id_empresa = 1 and codigo = v_nodo;
  exception when no_data_found then
    dbms_output.put_line('No existe el nodo ' || v_nodo); return;
  end;
  begin
    select litros_acumulados into v_litros from lectura where id_nodo = v_id_nodo and contador_mensaje = 1;
  exception when no_data_found then
    dbms_output.put_line('El nodo no tiene la lectura 1. Corra primero SIM01.'); return;
  end;

  -- 1) Formato invalido: RSSI de +50 dBm no existe
  pkg_nodo.recibir_lectura(1, v_nodo, 9999, 500, v_ahora, 'ABIERTA', 50, 7, 3900, 'SIM-1.0', v_res, v_mot, v_id);
  dbms_output.put_line('Paquete 1: ' || v_res || ' ' || v_mot);

  -- 2) Contador 1 repetido con otro valor de litros
  pkg_nodo.recibir_lectura(1, v_nodo, 1, v_litros + 77, v_ahora - interval '5' minute, 'ABIERTA', -90, 7, 3900, 'SIM-1.0', v_res, v_mot, v_id);
  dbms_output.put_line('Paquete 2: ' || v_res || ' ' || v_mot);
  commit;
end;
/

prompt
prompt === Alertas del nodo ===
set feedback on
select id_alerta, tipo, severidad, estado, ocurrencias, detalle
  from v_app_alerta_nodo where codigo_nodo = upper(trim('&p_nodo')) and id_empresa = 1 order by id_alerta;
