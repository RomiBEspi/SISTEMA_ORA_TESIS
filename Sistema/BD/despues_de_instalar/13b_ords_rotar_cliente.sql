-- =====================================================================
-- AGUATERA - 13b_ords_rotar_cliente.sql
-- Genera un secreto NUEVO para el cliente de la pasarela local de Pytyvora:
-- borra el cliente y lo vuelve a crear con el mismo nombre. El secreto
-- anterior deja de servir de inmediato; hay que cargar el nuevo en la
-- pasarela. Usar cuando el secreto se expuso o cuando se cambia la pasarela.
-- Ejecutar como AGUATERA despues de 13_ords_seguridad.sql.
-- =====================================================================

set define off
set serveroutput on

declare
  v_id_empresa number;
  v_cliente    varchar2(100);
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  v_cliente := 'pasarela_empresa_' || v_id_empresa;

  begin oauth.delete_client(p_name => v_cliente); exception when others then null; end;

  oauth.create_client(
    p_name            => v_cliente,
    p_grant_type      => 'client_credentials',
    p_owner           => 'Proyecto Aqua',
    p_description     => 'Pasarela local (Raspberry Pi 5) de la prestadora Pytyvora',
    p_support_email   => 'sin-correo@aguatera.invalid',
    p_privilege_names => 'priv_lecturas');
  oauth.grant_client_role(p_client_name => v_cliente, p_role_name => 'rol_pasarela_local');

  commit;
  dbms_output.put_line('Cliente ' || v_cliente || ' recreado con secreto nuevo. El anterior ya no sirve.');
end;
/

prompt Para ver el secreto nuevo, SOLO en tu terminal (no en un chat):
prompt   select client_id, client_secret from user_ords_clients where name like 'pasarela_empresa_%';
