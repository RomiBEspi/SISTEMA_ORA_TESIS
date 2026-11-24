-- =====================================================================
-- AGUATERA - Instalacion desde cero (esquema, reglas, datos, auditoria, procesos y pruebas)
-- Ejecutar como AGUATERA (o AGUATERA_PRUEBA) desde esta carpeta, DESPUES de 00_crear_usuario.sql como ADMIN.
-- Si un archivo falla, se detiene: corregir la causa y volver a empezar con un esquema limpio.
-- No incluye los servicios REST (12 y 13): se ejecutan aparte, solo en el esquema real.
-- =====================================================================
set serveroutput on size unlimited
set define off
set sqlblanklines on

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
prompt ##### 11 pruebas de procesos (193 pruebas)
@@11_pruebas_procesos.sql
prompt ##### 10 job diario
@@10_job_diario.sql

prompt
prompt ===== Resumen de la instalacion =====
select (select count(*) from user_tables)   as tablas,
       (select count(*) from user_indexes)  as indices,
       (select count(*) from user_triggers) as triggers,
       (select count(*) from user_objects where object_type = 'PACKAGE')      as paquetes,
       (select count(*) from user_objects where object_type = 'PACKAGE BODY') as cuerpos,
       (select count(*) from user_objects where object_type = 'VIEW')         as vistas,
       (select count(*) from user_objects where status <> 'VALID')            as invalidos
  from dual;
prompt Esperado: 57 tablas, 266 indices, 65 triggers, 9 paquetes, 9 cuerpos, 7 vistas, 0 invalidos
