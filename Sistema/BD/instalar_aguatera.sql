-- =====================================================================
-- AGUATERA - Instalacion desde cero, parte 1 (esquema, reglas, datos, auditoria, procesos, aplicacion y pruebas)
-- Ejecutar como AGUATERA (o AGUATERA_PRUEBA) desde esta carpeta, DESPUES de 00_crear_usuario.sql como ADMIN.
-- Si un archivo falla, se detiene: corregir la causa y volver a empezar con un esquema limpio.
-- No incluye los servicios REST (12 y 13) ni el pago en linea con Bancard: ver instalar_bancard.sql (parte 2).
-- =====================================================================
set serveroutput on size unlimited
set define off
set sqlblanklines on
whenever sqlerror exit failure

prompt ##### 01 esquema
@@01_esquema.sql
prompt ##### 02 programacion
@@02_programacion.sql
prompt ##### 03 catalogos
@@03_catalogos.sql
prompt ##### 04 caso Pytyvora
@@04_caso_pytyvora.sql
prompt ##### 05 comentarios
@@05_comentarios.sql
prompt ##### 06 auditoria
@@06_auditoria.sql
prompt ##### 08 prueba de humo (89 pruebas)
@@08_prueba_humo.sql
prompt ##### 09 procesos
@@09_procesos.sql
prompt ##### 11 pruebas de procesos (193 pruebas; se ejecutan antes del 17, que reemplaza dos paquetes)
@@11_pruebas_procesos.sql
prompt ##### 14 vistas y paquetes de la aplicacion
@@14_app_gestion.sql
prompt ##### 14b administracion de la aplicacion (consolida M02 a M14)
@@14b_app_administracion.sql
prompt ##### 10 job diario
@@10_job_diario.sql

prompt
prompt ===== Resumen de la parte 1 =====
select (select count(*) from user_tables)   as tablas,
       (select count(*) from user_indexes)  as indices,
       (select count(*) from user_triggers) as triggers,
       (select count(*) from user_objects where object_type = 'PACKAGE')      as paquetes,
       (select count(*) from user_objects where object_type = 'PACKAGE BODY') as cuerpos,
       (select count(*) from user_objects where object_type = 'VIEW')         as vistas,
       (select count(*) from permiso)                                         as permisos,
       (select count(*) from user_objects where status <> 'VALID')            as invalidos
  from dual;
prompt Esperado: 57 tablas, 266 indices, 65 triggers, 43 permisos y 0 invalidos. Los paquetes y las vistas se verifican al terminar instalar_bancard.sql (el sistema completo tiene 25 vistas).
prompt Siguiente: instalar_bancard.sql (parte 2) y, en el esquema real, 12_ords_servicios y 13_ords_seguridad.
