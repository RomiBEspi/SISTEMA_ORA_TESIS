-- =====================================================================
-- AGUATERA - 13_ords_seguridad.sql
-- Seguridad OAuth2 de los servicios REST. Ejecutar como AGUATERA despues
-- de 12_ords_servicios.sql.
--
--   Rol        rol_pasarela_local
--   Privilegio priv_lecturas -> protege /v1/lecturas y /v1/ordenes/*
--   Cliente    pasarela_empresa_<id_empresa> (client_credentials), uno por
--              pasarela fisica. El servicio exige que el nombre del cliente
--              coincida con la prestadora del mensaje (si no, responde 403).
--
-- Se puede repetir sin consecuencias: si el cliente ya existe NO se toca,
-- por lo que su secreto no cambia. Para generar un secreto nuevo (por
-- ejemplo si se expuso), usar 13b_ords_rotar_cliente.sql.
-- Si existe el cliente anterior pasarela_local_pytyvora (version previa de
-- este script) se borra y se crea el nuevo, con secreto nuevo (una sola vez).
-- El secreto nunca va en archivos ni en un chat: se consulta en la terminal
-- (select client_id, client_secret from user_ords_clients ...) y se guarda
-- solo en la pasarela.
-- Para otra prestadora: repetir la seccion del cliente con su id_empresa.
-- =====================================================================

set define off
set serveroutput on

declare
  v_id_empresa number;
  v_cliente    varchar2(100);
  v_existe     number;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  v_cliente := 'pasarela_empresa_' || v_id_empresa;

  select count(*) into v_existe from user_ords_clients where name = v_cliente;

  if v_existe = 0 then
    -- Primera vez (o migracion): se recrea todo, empezando por el cliente anterior
    begin oauth.delete_client(p_name => 'pasarela_local_pytyvora'); exception when others then null; end;
    begin ords.delete_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/lecturas');  exception when others then null; end;
    begin ords.delete_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/ordenes/*'); exception when others then null; end;
    begin ords.delete_privilege(p_name => 'priv_lecturas');      exception when others then null; end;
    begin ords.delete_role(p_role_name => 'rol_pasarela_local'); exception when others then null; end;

    ords.create_role(p_role_name => 'rol_pasarela_local');
    ords.create_privilege(
      p_name        => 'priv_lecturas',
      p_role_name   => 'rol_pasarela_local',
      p_label       => 'Servicios de la pasarela local',
      p_description => 'Permite a una pasarela local enviar lecturas y tomar ordenes');
    ords.create_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/lecturas');
    ords.create_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/ordenes/*');

    oauth.create_client(
      p_name            => v_cliente,
      p_grant_type      => 'client_credentials',
      p_owner           => 'Proyecto Aqua',
      p_description     => 'Pasarela local (Raspberry Pi 5) de la prestadora Pytyvora',
      p_support_email   => 'sin-correo@aguatera.invalid',
      p_privilege_names => 'priv_lecturas');
    oauth.grant_client_role(p_client_name => v_cliente, p_role_name => 'rol_pasarela_local');

    dbms_output.put_line('Cliente ' || v_cliente || ' CREADO (secreto nuevo).');
  else
    -- El cliente ya existe: solo se aseguran las rutas, sin tocar su secreto
    begin ords.delete_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/lecturas');  exception when others then null; end;
    begin ords.delete_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/ordenes/*'); exception when others then null; end;
    ords.create_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/lecturas');
    ords.create_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/ordenes/*');
    dbms_output.put_line('Cliente ' || v_cliente || ' ya existia: no se toco (el secreto no cambia).');
  end if;

  commit;
end;
/

prompt
prompt === Seguridad de los servicios REST ===
column name format a28
select name from user_ords_clients;

column pattern format a20
select name, pattern from user_ords_privilege_mappings where name = 'priv_lecturas';

column client_name format a28
column role_name format a22
select client_name, role_name from user_ords_client_roles;

prompt
prompt 13_ords_seguridad.sql terminado
