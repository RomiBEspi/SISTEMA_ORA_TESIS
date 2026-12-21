-- =====================================================================
-- AGUATERA - 24A: permite a AGUATERA generar claves aleatorias seguras (DBMS_CRYPTO.RANDOMBYTES)
-- Ejecutar conectada como ADMIN (la contrasena se escribe solo en el prompt de la terminal).
-- Repetible. Es necesario antes de M09_pkg_dispositivo.sql.
-- =====================================================================
grant execute on sys.dbms_crypto to aguatera;

prompt === Verificacion (esperado: 1 fila EXECUTE) ===
select grantee, table_name, privilege from dba_tab_privs
 where grantee = 'AGUATERA' and table_name = 'DBMS_CRYPTO';
