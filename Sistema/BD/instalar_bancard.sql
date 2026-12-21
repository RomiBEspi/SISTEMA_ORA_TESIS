-- =====================================================================
-- AGUATERA - Instalacion desde cero, parte 2 (pago en linea con Bancard vPOS)
-- Ejecutar desde esta carpeta, DESPUES de instalar_aguatera.sql. Cambia de usuario varias veces:
-- cada "connect" pide la clave en la terminal (no la escribas en el archivo ni la pegues en ningun chat).
-- Cambiar el servicio de conexion en la linea siguiente si el tuyo se llama distinto.
-- Para AGUATERA_PRUEBA: antes de este script, darle el permiso de red y el EXECUTE sobre AGUA_SECRETOS.PKG_SECRETO
-- (copiar 15 y el grant del 16 reemplazando aguatera por aguatera_prueba); el 18 no hace falta.
-- =====================================================================
set serveroutput on size unlimited
set define off
set sqlblanklines on
whenever sqlerror exit failure

prompt ##### 15 esquema AGUA_SECRETOS y permiso de red (ADMIN)
connect admin@oracloudatp_tp
@@15_secretos_y_red_admin.sql

prompt ##### 16 llave maestra y PKG_SECRETO (AGUA_SECRETOS)
connect agua_secretos@oracloudatp_tp
@@16_secretos_paquete.sql

prompt ##### 17 pago en linea (AGUATERA)
connect aguatera@oracloudatp_tp
@@17_pago_online_bancard.sql

prompt ##### 18 DESCIFRAR solo para el adaptador (AGUA_SECRETOS)
connect agua_secretos@oracloudatp_tp
@@18_secretos_restringir.sql

prompt ##### 19 servicio REST de confirmacion (AGUATERA)
connect aguatera@oracloudatp_tp
@@19_ords_confirmacion_bancard.sql

prompt ##### Recompilar objetos que quedaron invalidos por los reemplazos de 17 y 18 (AGUATERA)
begin
  for r in (select object_type, object_name from user_objects where status <> 'VALID'
             order by decode(object_type, 'PACKAGE', 1, 'PACKAGE BODY', 2, 3)) loop
    begin
      execute immediate 'alter ' || replace(r.object_type, ' BODY', '') || ' ' || r.object_name
                        || ' compile' || case when r.object_type like '% BODY' then ' body' end;
    exception when others then
      dbms_output.put_line('FALLO al recompilar ' || r.object_name || ': ' || sqlerrm);
    end;
  end loop;
end;
/

prompt
prompt ===== Resumen de la parte 2 =====
select (select count(*) from user_objects where object_type = 'PACKAGE')      as paquetes,
       (select count(*) from user_objects where object_type = 'PACKAGE BODY') as cuerpos,
       (select count(*) from user_objects where status <> 'VALID')            as invalidos
  from dual;
prompt Esperado en AGUATERA tras la parte 2: 18 paquetes, 18 cuerpos, 17 vistas, 0 invalidos (PKG_SECRETO vive aparte en AGUA_SECRETOS: 19 en total).
prompt Despues: pruebas de despues_de_instalar/ (P14*, P17*, P18) y comparacion con 07_comparar_instalacion.sql.
