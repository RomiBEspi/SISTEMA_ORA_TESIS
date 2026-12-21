-- =====================================================================
-- AGUATERA_PRUEBA - Paso 15: esquema AGUA_SECRETOS_PRUEBA y permiso de red hacia Bancard
-- Ejecutar como ADMIN. Pide sin mostrar la clave de AGUA_SECRETOS_PRUEBA: NO la pegues en ningun chat ni archivo.
-- =====================================================================

-- ---- Esquema AGUA_SECRETOS_PRUEBA (paso 24C_1) ----
-- 24C_1: crea el esquema AGUA_SECRETOS_PRUEBA, que guardara la llave maestra con la que se cifran las claves privadas
-- de Bancard. Va aparte de AGUATERA_PRUEBA para que la llave no viaje con los datos (exportaciones, copias, consultas).
-- Ejecutar como ADMIN (connect admin@oracloudatp_tp). Pide la clave nueva sin mostrarla: NO la pegues en el chat.
-- Reglas de la clave: 12 a 30 caracteres, con mayuscula, minuscula y numero, sin comillas ni la palabra admin.
-- Es repetible: si el usuario ya existe, no cambia su clave.
set serveroutput on
set verify off
set define on

accept clave char prompt 'Clave nueva para AGUA_SECRETOS_PRUEBA: ' hide

declare
  v_existe number;
begin
  select count(*) into v_existe from dba_users where username = 'AGUA_SECRETOS_PRUEBA';
  if v_existe = 0 then
    execute immediate 'create user agua_secretos_prueba identified by "&clave" default tablespace data quota 5m on data';
    dbms_output.put_line('Usuario AGUA_SECRETOS_PRUEBA creado');
  else
    dbms_output.put_line('AGUA_SECRETOS_PRUEBA ya existia: no se cambia nada');
  end if;
  execute immediate 'grant create session, create table, create procedure to agua_secretos_prueba';
  execute immediate 'grant execute on sys.dbms_crypto to agua_secretos_prueba';
  dbms_output.put_line('Permisos otorgados');
end;
/

undefine clave

prompt === Verificacion ===
select username, account_status from dba_users where username = 'AGUA_SECRETOS_PRUEBA';
select privilege from dba_sys_privs where grantee = 'AGUA_SECRETOS_PRUEBA' order by 1;
select table_name, privilege from dba_tab_privs where grantee = 'AGUA_SECRETOS_PRUEBA';


-- ---- Permiso de red (paso 26A_1) ----
-- 26A_1 (corregido): permiso de red para que AGUATERA_PRUEBA pueda llamar por HTTPS al servidor vPOS de Bancard.
-- Autonomous Database no acepta rangos de puerto en la ACL: se autoriza el host con el privilegio http (sale por 443).
-- Solo se abre un host: el de produccion de Bancard.
-- Ejecutar como ADMIN:  connect admin@oracloudatp_tp
set serveroutput on size unlimited
set verify off
set define off

begin
  dbms_network_acl_admin.append_host_ace(
    host => 'vpos.infonet.com.py',
    ace  => xs$ace_type(privilege_list => xs$name_list('http', 'connect', 'resolve'),
                        principal_name => 'AGUATERA_PRUEBA',
                        principal_type => xs_acl.ptype_db));
  dbms_output.put_line('Permiso de red creado para AGUATERA_PRUEBA -> vpos.infonet.com.py');
end;
/

prompt === Verificacion: deben aparecer http, connect y resolve ===
select host, principal, privilege
  from dba_host_aces
 where principal = 'AGUATERA_PRUEBA' and host = 'vpos.infonet.com.py'
 order by privilege;

declare
  v_n number;
begin
  select count(*) into v_n from dba_host_aces
   where principal = 'AGUATERA_PRUEBA' and host = 'vpos.infonet.com.py';
  dbms_output.put_line(case when v_n >= 1 then 'OK     el permiso de red quedo registrado (' || v_n || ' filas)' else 'FALLO  no se ve el permiso' end);
end;
/

