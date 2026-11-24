-- =====================================================================
-- AGUATERA - Paso 14F: servicio TEMPORAL de diagnostico de identidad
-- Ejecutar como AGUATERA. Sirve solo para averiguar que identidad ve un
-- servicio REST cuando lo llama un cliente OAuth (client_credentials).
-- No devuelve ningun valor sensible: solo dice de que tipo es el dato.
-- Se borra al terminar el paso (ver el final del chat / script 14G).
--
--   GET /ords/aguatera/v1/diagnostico/identidad
-- =====================================================================

set define off

begin
  begin ords.delete_module(p_module_name => 'diagnostico'); exception when others then null; end;

  ords.define_module(
    p_module_name    => 'diagnostico',
    p_base_path      => '/v1/diagnostico/',
    p_items_per_page => 0,
    p_status         => 'PUBLISHED',
    p_comments       => 'TEMPORAL: diagnostico de identidad del cliente');

  ords.define_template(p_module_name => 'diagnostico', p_pattern => 'identidad');

  ords.define_handler(
    p_module_name => 'diagnostico',
    p_pattern     => 'identidad',
    p_method      => 'GET',
    p_source_type => ords.source_type_plsql,
    p_source      => q'~
declare
  v_usuario        varchar2(4000) := :current_user;
  v_remoto         varchar2(4000) := owa_util.get_cgi_env('REMOTE_USER');
  v_es_nombre      number;
  v_es_client_id   number;
begin
  select count(*) into v_es_nombre    from user_ords_clients where name = v_usuario;
  select count(*) into v_es_client_id from user_ords_clients where client_id = v_usuario;

  owa_util.mime_header('application/json', false);
  owa_util.http_header_close;
  htp.p(json_object(
          'current_user_nulo'          value case when v_usuario is null then 'SI' else 'NO' end,
          'current_user_largo'         value length(v_usuario),
          'current_user_es_nombre'     value case when v_es_nombre    > 0 then 'SI' else 'NO' end,
          'current_user_es_client_id'  value case when v_es_client_id > 0 then 'SI' else 'NO' end,
          'remote_user_nulo'           value case when v_remoto is null then 'SI' else 'NO' end,
          'remote_user_igual_current'  value case when v_remoto = v_usuario then 'SI' else 'NO' end
          absent on null));
end;
~');

  begin ords.delete_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/diagnostico/*'); exception when others then null; end;
  ords.create_privilege_mapping(p_privilege_name => 'priv_lecturas', p_pattern => '/v1/diagnostico/*');
  commit;
end;
/

prompt Servicio temporal creado: GET /v1/diagnostico/identidad
