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
prompt ##### Recompilar objetos invalidos por los reemplazos de 17 y 18 (AGUATERA_PRUEBA)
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

select (select count(*) from user_objects where object_type='PACKAGE') paquetes,
       (select count(*) from user_objects where object_type='PACKAGE BODY') cuerpos,
       (select count(*) from user_views) vistas,
       (select count(*) from user_objects where status <> 'VALID') invalidos from dual;
prompt Esperado (con instalar_aguatera.sql incluido el 14b): 23 paquetes, 23 cuerpos, 25 vistas, 0 invalidos.
