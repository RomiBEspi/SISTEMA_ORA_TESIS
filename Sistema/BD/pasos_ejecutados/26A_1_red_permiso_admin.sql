-- 26A_1 (corregido): permiso de red para que AGUATERA pueda llamar por HTTPS al servidor vPOS de Bancard.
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
                        principal_name => 'AGUATERA',
                        principal_type => xs_acl.ptype_db));
  dbms_output.put_line('Permiso de red creado para AGUATERA -> vpos.infonet.com.py');
end;
/

prompt === Verificacion: deben aparecer http, connect y resolve ===
select host, principal, privilege
  from dba_host_aces
 where principal = 'AGUATERA' and host = 'vpos.infonet.com.py'
 order by privilege;

declare
  v_n number;
begin
  select count(*) into v_n from dba_host_aces
   where principal = 'AGUATERA' and host = 'vpos.infonet.com.py';
  dbms_output.put_line(case when v_n >= 1 then 'OK     el permiso de red quedo registrado (' || v_n || ' filas)' else 'FALLO  no se ve el permiso' end);
end;
/
