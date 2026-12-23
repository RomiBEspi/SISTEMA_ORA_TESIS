-- =====================================================================
-- AGUATERA - Archivo 00: usuario del proyecto
-- Ejecutar como ADMIN (Autonomous Database ORACLOUDATP).
--
-- Antes de ejecutar:
--   1. Reemplazar CAMBIAR_POR_TU_CLAVE por una clave de 12 a 30 caracteres
--      con mayuscula, minuscula y numero, sin comillas dobles y sin la
--      palabra "admin".
--   2. Para el esquema de prueba de instalacion, reemplazar AGUATERA por
--      AGUATERA_PRUEBA en este archivo.
-- =====================================================================

create user aguatera_prueba identified by "Service_Aqu4"
  default tablespace data
  quota unlimited on data;

grant create session, create table, create view, create sequence,
      create procedure, create trigger, create job,
      create synonym, create type to aguatera_prueba;

grant dwrole to aguatera_prueba;

-- Necesario para PKG_DISPOSITIVO (genera la clave LoRa con DBMS_CRYPTO.RANDOMBYTES). Si el esquema se llama AGUATERA, cambiar el nombre.
grant execute on sys.dbms_crypto to aguatera_prueba;
