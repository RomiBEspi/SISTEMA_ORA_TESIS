-- 24C_1: crea el esquema AGUA_SECRETOS, que guardara la llave maestra con la que se cifran las claves privadas
-- de Bancard. Va aparte de AGUATERA para que la llave no viaje con los datos (exportaciones, copias, consultas).
-- Ejecutar como ADMIN (connect admin@oracloudatp_tp). Pide la clave nueva sin mostrarla: NO la pegues en el chat.
-- Reglas de la clave: 12 a 30 caracteres, con mayuscula, minuscula y numero, sin comillas ni la palabra admin.
-- Es repetible: si el usuario ya existe, no cambia su clave.
set serveroutput on
set verify off
set define on

accept clave char prompt 'Clave nueva para AGUA_SECRETOS: ' hide

declare
  v_existe number;
begin
  select count(*) into v_existe from dba_users where username = 'AGUA_SECRETOS';
  if v_existe = 0 then
    execute immediate 'create user agua_secretos identified by "&clave" default tablespace data quota 5m on data';
    dbms_output.put_line('Usuario AGUA_SECRETOS creado');
  else
    dbms_output.put_line('AGUA_SECRETOS ya existia: no se cambia nada');
  end if;
  execute immediate 'grant create session, create table, create procedure to agua_secretos';
  execute immediate 'grant execute on sys.dbms_crypto to agua_secretos';
  dbms_output.put_line('Permisos otorgados');
end;
/

undefine clave

prompt === Verificacion ===
select username, account_status from dba_users where username = 'AGUA_SECRETOS';
select privilege from dba_sys_privs where grantee = 'AGUA_SECRETOS' order by 1;
select table_name, privilege from dba_tab_privs where grantee = 'AGUA_SECRETOS';
