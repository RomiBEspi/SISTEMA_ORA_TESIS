-- =====================================================================
-- AGUATERA - Paso 14C: seguridad OAuth2 del servicio de lecturas
-- Ejecutar conectado como AGUATERA. Se puede repetir: recrea el cliente
-- (y por lo tanto genera un secreto nuevo; el anterior deja de servir).
--
--   Rol        rol_pasarela_local
--   Privilegio priv_lecturas  -> protege /v1/lecturas
--   Cliente    pasarela_local_pytyvora (client_credentials)
--
-- El secreto del cliente NO va en este archivo ni se pega en ningun chat.
-- Se consulta en la terminal (ver el final) y se guarda solo en la pasarela.
-- =====================================================================

set define off
set serveroutput on

begin
  -- Limpieza para poder repetir el script
  begin oauth.delete_client(p_name => 'pasarela_local_pytyvora');              exception when others then null; end;
  begin ords.delete_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/lecturas'); exception when others then null; end;
  begin ords.delete_privilege(p_name => 'priv_lecturas');                       exception when others then null; end;
  begin ords.delete_role(p_role_name => 'rol_pasarela_local');                  exception when others then null; end;

  ords.create_role(p_role_name => 'rol_pasarela_local');

  ords.create_privilege(
    p_name        => 'priv_lecturas',
    p_role_name   => 'rol_pasarela_local',
    p_label       => 'Enviar lecturas de nodos',
    p_description => 'Permite a una pasarela local enviar lecturas de consumo');

  ords.create_privilege_mapping(
    p_privilege_name => 'priv_lecturas',
    p_pattern        => '/v1/lecturas');

  oauth.create_client(
    p_name            => 'pasarela_local_pytyvora',
    p_grant_type      => 'client_credentials',
    p_owner           => 'Proyecto Aqua',
    p_description     => 'Pasarela local (Raspberry Pi 5) de la prestadora Pytyvora',
    p_support_email   => 'sin-correo@aguatera.invalid',
    p_privilege_names => 'priv_lecturas');

  oauth.grant_client_role(
    p_client_name => 'pasarela_local_pytyvora',
    p_role_name   => 'rol_pasarela_local');

  commit;
end;
/

prompt
prompt === Cliente, privilegio y rol creados ===
column name format a28
select name from user_ords_clients;

select * from user_ords_privilege_mappings;

column role_name format a22
select client_name, role_name from user_ords_client_roles;

prompt
prompt Para ver el client_id y el secreto, SOLO en tu terminal (no en el chat):
prompt   select client_id, client_secret from user_ords_clients where name = 'pasarela_local_pytyvora';
