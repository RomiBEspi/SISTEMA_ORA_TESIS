-- Paso 19: servicio REST publico de confirmacion de Bancard (paso 28A_1). Ejecutar como AGUATERA, despues del 17.
-- 28A_1: servicio REST PUBLICO que recibe la confirmacion de pago de Bancard (single_buy_confirm).
--   POST /ords/aguatera/vpos/confirmar/:id_config      (:id_config = id de la configuracion de Bancard de la prestadora)
-- Bancard lo llama sin credenciales OAuth: el modulo NO tiene privilegio. La proteccion es el token md5 (que solo se puede
-- verificar con la clave privada, dentro de PKG_VPOS_ADAPTADOR) y las reglas de PKG_PAGO_ONLINE (idempotencia, monto, moneda).
-- Respuestas: 200 {"status":"success"} | 401 token invalido | 400 mensaje invalido o incoherente | 404 configuracion
--             inexistente o no es de Bancard | 500 fallo interno (Bancard puede reintentar). Siempre JSON, sin detalles internos.
-- Esta URL es la que se informa a Bancard como "url de confirmacion"; ver README_BANCARD en la hoja de ruta.
-- Repetible: borra y recrea el modulo. Ejecutar como AGUATERA.
set define off
set serveroutput on

begin
  begin
    ords.delete_module(p_module_name => 'vpos');
  exception when others then
    null;   -- no existia todavia
  end;

  ords.define_module(
    p_module_name    => 'vpos',
    p_base_path      => '/vpos/',
    p_items_per_page => 0,
    p_status         => 'PUBLISHED',
    p_comments       => 'Confirmacion de pagos de Bancard vPOS (publico, protegido por el token de Bancard)');

  ords.define_template(
    p_module_name => 'vpos',
    p_pattern     => 'confirmar/:id_config');

  ords.define_handler(
    p_module_name   => 'vpos',
    p_pattern       => 'confirmar/:id_config',
    p_method        => 'POST',
    p_source_type   => ords.source_type_plsql,
    p_source        => q'~
declare
  v_id_config number;
  v_status    number;
  v_respuesta varchar2(200);
begin
  begin
    v_id_config := to_number(:id_config);
  exception when others then
    v_id_config := -1;
  end;

  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_id_config, :body_text, v_status, v_respuesta);
  commit;   -- tambien se confirma la traza de lo rechazado (token invalido, mensaje incoherente)

  :status_code := v_status;
  owa_util.mime_header('application/json', false);
  owa_util.http_header_close;
  htp.p(v_respuesta);
exception
  when others then
    rollback;
    :status_code := 500;
    owa_util.mime_header('application/json', false);
    owa_util.http_header_close;
    htp.p('{"status":"error"}');
end;
~');
  commit;
end;
/

prompt === Verificacion: el modulo existe y esta publicado ===
select name, uri_prefix, status from user_ords_modules where name = 'vpos';
select t.uri_template, h.method, h.source_type from user_ords_handlers h
  join user_ords_templates t on t.id = h.template_id
  join user_ords_modules m on m.id = t.module_id
 where m.name = 'vpos';

prompt === Debe salir 0 filas: el modulo no tiene privilegio (es publico a proposito) ===
select count(*) as con_privilegio
  from user_ords_privilege_modules pm join user_ords_modules m on m.id = pm.module_id
 where m.name = 'vpos';

