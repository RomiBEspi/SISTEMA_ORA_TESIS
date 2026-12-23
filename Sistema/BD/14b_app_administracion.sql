-- =====================================================================
-- AGUATERA - 14b: administracion de la aplicacion (consolida M02 a M14)
-- Ejecutar como AGUATERA, DESPUES de 14_app_gestion.sql (lo hace instalar_aguatera.sql).
-- Reemplaza o agrega paquetes y vistas que usan las paginas de APEX de gestion:
--   M02 PKG_ANULACION (version consolidada)      M03 PKG_USUARIOS: registro publico de solicitudes (CU-001)
--   M04 PKG_SEGURIDAD.AUTENTICAR avisa el estado M05/M06 PKG_PERSONAS y V_APP_PERSONA (CU-006)
--   M07 clave temporal: agrega USUARIO.DEBE_CAMBIAR_CLAVE (unico cambio de tabla) y su auditoria (CU-005)
--   M08 PKG_USUARIOS: administracion de usuarios y roles (CU-005)
--   M09 PKG_DISPOSITIVO   M10 PKG_PASARELA   M11 PKG_NODO_ADMIN   (CU-007)
--   M12 PKG_CALIBRACION (CU-007)   M13 V_APP_LECTURA y V_APP_ALERTA_NODO   M14 PKG_ALERTA_NODO (CU-011)
-- Requisito: AGUATERA debe tener EXECUTE sobre SYS.DBMS_CRYPTO (lo concede 00_crear_usuario.sql).
-- M01 (quitar SMS) no se incluye: las instalaciones nuevas ya salen sin SMS.
-- Los archivos M02 a M14 se quedan en despues_de_instalar/ (son repetibles) y este script solo los llama.
-- =====================================================================
set serveroutput on size unlimited
set define off
set sqlblanklines on
whenever sqlerror exit failure

prompt ##### M02 actualizar pkg anulacion
@@despues_de_instalar/M02_actualizar_pkg_anulacion.sql
set define off

prompt ##### M03 pkg usuarios registro
@@despues_de_instalar/M03_pkg_usuarios_registro.sql
set define off

prompt ##### M04 autenticar avisa estado
@@despues_de_instalar/M04_autenticar_avisa_estado.sql
set define off

prompt ##### M05 pkg personas
@@despues_de_instalar/M05_pkg_personas.sql
set define off

prompt ##### M06 vista personas
@@despues_de_instalar/M06_vista_personas.sql
set define off

prompt ##### M07 clave temporal
@@despues_de_instalar/M07_clave_temporal.sql
set define off

prompt ##### M08 usuarios administracion
@@despues_de_instalar/M08_usuarios_administracion.sql
set define off

prompt ##### M09 pkg dispositivo
@@despues_de_instalar/M09_pkg_dispositivo.sql
set define off

prompt ##### M10 pkg pasarela
@@despues_de_instalar/M10_pkg_pasarela.sql
set define off

prompt ##### M11 pkg nodo admin
@@despues_de_instalar/M11_pkg_nodo_admin.sql
set define off

prompt ##### M12 pkg calibracion
@@despues_de_instalar/M12_pkg_calibracion.sql
set define off

prompt ##### M13 vistas lecturas
@@despues_de_instalar/M13_vistas_lecturas.sql
set define off

prompt ##### M14 pkg alerta nodo
@@despues_de_instalar/M14_pkg_alerta_nodo.sql
set define off

prompt ##### 14b terminado
