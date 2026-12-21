set serveroutput on size unlimited
set define off
set sqlblanklines on
whenever sqlerror exit failure
prompt ##### 15 (ADMIN)
connect admin@oracloudatp_tp
@@15_secretos_y_red_admin.sql
prompt ##### 16 (AGUA_SECRETOS_PRUEBA)
connect agua_secretos_prueba@oracloudatp_tp
@@16_secretos_paquete.sql
prompt ##### 17 (AGUATERA_PRUEBA)
connect aguatera_prueba@oracloudatp_tp
@@17_pago_online_bancard.sql
prompt ##### 18 (AGUA_SECRETOS_PRUEBA)
connect agua_secretos_prueba@oracloudatp_tp
@@18_secretos_restringir.sql
connect aguatera_prueba@oracloudatp_tp
select (select count(*) from user_objects where object_type='PACKAGE') paquetes,
       (select count(*) from user_objects where object_type='PACKAGE BODY') cuerpos,
       (select count(*) from user_views) vistas,
       (select count(*) from user_objects where status <> 'VALID') invalidos from dual;
prompt Esperado: 17 paquetes, 17 cuerpos, 16 vistas, 0 invalidos.
