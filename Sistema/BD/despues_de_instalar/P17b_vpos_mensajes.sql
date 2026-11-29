-- Pruebas del paso 25A (extraidas de 25A_1_pkg_vpos_mensajes.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


declare
  c_pub   constant varchar2(32) := 'kR6oAQoIYCqUZLAivLQgac3lO7mv5bXZ';
  c_clave constant varchar2(40) := 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789T1ab';
  v_total number := 0;
  v_bien  number := 0;
  v_json  clob;
  v_s     pkg_vpos_mensajes.t_simple;
  v_c     pkg_vpos_mensajes.t_confirmacion;
  v_token varchar2(32);
  v_valor varchar2(4000);

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_bien := v_bien + 1;
      dbms_output.put_line('OK     ' || rpad(p_nombre, 68) || nvl2(p_detalle, ' [' || substr(p_detalle, 1, 80) || ']', ''));
    else
      dbms_output.put_line('FALLO  ' || rpad(p_nombre, 68) || nvl2(p_detalle, ' [' || substr(p_detalle, 1, 200) || ']', ''));
    end if;
  end;

  function jv(p_json clob, p_ruta varchar2) return varchar2 is
    v varchar2(4000);
  begin
    execute immediate 'select json_value(:j, ''' || p_ruta || ''' returning varchar2(4000)) from dual' into v using p_json;
    return v;
  exception when others then return null;
  end;
begin
  -- M1: single_buy
  v_json := pkg_vpos_mensajes.single_buy_json(c_pub, c_clave, 54322, 10330, 'Pago de agua - conexion PYT-034 de noviembre',
                                              'https://aguatera.example/retorno');
  verificar('M1 el JSON de single_buy es valido', v_json is json, substr(v_json, 1, 80));
  verificar('M1 token, monto con dos decimales y moneda',
            jv(v_json, '$.operation.token') = 'bb068a41351e36cc99146612f6a86fd6'
            and jv(v_json, '$.operation.amount') = '10330.00' and jv(v_json, '$.operation.currency') = 'PYG'
            and jv(v_json, '$.public_key') = c_pub, jv(v_json, '$.operation.token'));
  verificar('M1 shop_process_id es numero y la descripcion se corta a 20',
            jv(v_json, '$.operation.shop_process_id') = '54322'
            and length(jv(v_json, '$.operation.description')) = 20, jv(v_json, '$.operation.description'));
  verificar('M1 sin cancel_url no se envia el campo', jv(v_json, '$.operation.cancel_url') is null
            and instr(v_json, 'cancel_url') = 0);
  v_json := pkg_vpos_mensajes.single_buy_json(c_pub, c_clave, 54322, 10330, null, 'https://a.example/r', 'https://a.example/c');
  verificar('M1 con cancel_url se envia y la descripcion vacia usa un texto por defecto',
            jv(v_json, '$.operation.cancel_url') = 'https://a.example/c' and jv(v_json, '$.operation.description') = 'Pago de agua');

  -- M2: respuestas de single_buy
  v_s := pkg_vpos_mensajes.leer_single_buy('{"status":"success","process_id":"i5fn*lx6niQel0QzWK1g"}');
  verificar('M2 single_buy exitoso devuelve el process_id', v_s.status = 'success' and v_s.process_id = 'i5fn*lx6niQel0QzWK1g', v_s.process_id);
  v_s := pkg_vpos_mensajes.leer_single_buy('{"status":"error","messages":[{"key":"InvalidTokenError","level":"error","dsc":"Invalid token"}]}');
  verificar('M3 single_buy con error devuelve la clave del mensaje', v_s.status = 'error' and v_s.clave = 'InvalidTokenError', v_s.clave);
  v_s := pkg_vpos_mensajes.leer_single_buy('esto no es json');
  verificar('M3 un texto que no es JSON se detecta', v_s.status = 'JSON_INVALIDO', v_s.status);

  -- M4: confirmacion que envia Bancard (raiz operation), con su token verificado
  v_token := pkg_vpos_token.confirmacion(c_clave, 54322, '10330.00', 'PYG');
  v_json := '{"operation":{"token":"' || v_token || '","shop_process_id":"54322","response":"S","response_details":"respuesta S",'
         || '"extended_response_description":"respuesta extendida","currency":"PYG","amount":"10330.00",'
         || '"authorization_number":"123456","ticket_number":"123456789123456","iva_amount":"1100.0",'
         || '"response_code":"00","response_description":"Transaccion aprobada.",'
         || '"security_information":{"customer_ip":"123.123.123.123","card_source":"I","card_country":"Croacia","version":"0.3","risk_index":"0"}}}';
  v_c := pkg_vpos_mensajes.leer_confirmacion(v_json);
  verificar('M4 la confirmacion se lee completa',
            v_c.valido = 'S' and v_c.shop_process_id = 54322 and v_c.response = 'S' and v_c.codigo = '00'
            and v_c.monto = 10330 and v_c.moneda = 'PYG' and v_c.autorizacion = '123456'
            and v_c.ticket = '123456789123456' and v_c.origen = 'I' and v_c.riesgo = 0
            and v_c.descripcion = 'Transaccion aprobada.', v_c.codigo || '/' || v_c.monto || '/' || v_c.origen);
  verificar('M4 su token se verifica con el monto tal como llego',
            pkg_vpos_token.token_confirmacion_valido(c_clave, v_c.shop_process_id, v_c.monto_texto, v_c.moneda, v_c.token) = 'S');
  verificar('M4 si el monto cambia en el camino, el token ya no vale',
            pkg_vpos_token.token_confirmacion_valido(c_clave, v_c.shop_process_id, '99999.00', v_c.moneda, v_c.token) = 'N');

  -- M5: respuesta de get_confirmation (raiz confirmation) con datos extra
  v_json := '{"status":"success","confirmation":{"token":"x","shop_process_id":"12313","response":"N","response_details":"respuesta N",'
         || '"currency":"PYG","amount":"10100.00","response_code":"51","response_description":"NO APROBADA-INSUF.DE FONDOS",'
         || '"security_information":{"card_source":"L","risk_index":"3"},'
         || '"extra_attributes":{"payment_card_type":"credit","payment_card_brand":"VS","payment_origin":"VPOS-FORM"}}}';
  v_c := pkg_vpos_mensajes.leer_confirmacion(v_json);
  verificar('M5 la consulta de confirmacion se lee (rechazo con datos extra)',
            v_c.valido = 'S' and v_c.shop_process_id = 12313 and v_c.response = 'N' and v_c.codigo = '51'
            and v_c.origen = 'L' and v_c.riesgo = 3 and v_c.tipo_medio = 'credit' and v_c.monto = 10100, v_c.codigo || '/' || v_c.tipo_medio);
  v_c := pkg_vpos_mensajes.leer_confirmacion('{}');
  verificar('M5 un JSON sin datos de confirmacion no es valido', v_c.valido = 'N', v_c.valido);
  v_c := pkg_vpos_mensajes.leer_confirmacion('{"operation":{"shop_process_id":"7","response":"S","response_code":"00","amount":10100,"currency":"PYG"}}');
  verificar('M5 el monto numerico (sin decimales) tambien se lee', v_c.monto = 10100, to_char(v_c.monto));

  -- M6/M7: get_confirmation y rollback
  v_json := pkg_vpos_mensajes.get_confirmation_json(c_pub, c_clave, 54322);
  verificar('M6 get_confirmation: token correcto y shop_process_id como texto',
            jv(v_json, '$.operation.token') = '03e2460d6ed54d49dcef459e2d560231' and jv(v_json, '$.operation.shop_process_id') = '54322'
            and instr(v_json, '"shop_process_id":"54322"') > 0, jv(v_json, '$.operation.token'));
  v_json := pkg_vpos_mensajes.rollback_json(c_pub, c_clave, 54322);
  verificar('M7 rollback: token correcto (monto fijo 0.00)',
            jv(v_json, '$.operation.token') = '772daec4e279350fbfee7c2628a49a13' and jv(v_json, '$.public_key') = c_pub,
            jv(v_json, '$.operation.token'));

  -- M8: respuestas de rollback
  v_s := pkg_vpos_mensajes.leer_mensajes('{"status":"success","messages":[{"key":"RollbackSuccessful","level":"info","dsc":"Rollback correcto."}]}');
  verificar('M8 rollback exitoso -> OK', pkg_vpos_mensajes.clasificar_rollback(v_s) = 'OK', pkg_vpos_mensajes.clasificar_rollback(v_s));
  v_s := pkg_vpos_mensajes.leer_mensajes('{"status":"error","messages":[{"key":"PaymentNotFoundError","level":"error","dsc":"x"}]}');
  verificar('M8 PaymentNotFoundError -> NO_PAGADO', pkg_vpos_mensajes.clasificar_rollback(v_s) = 'NO_PAGADO');
  v_s := pkg_vpos_mensajes.leer_mensajes('{"status":"error","messages":[{"key":"AlreadyRollbackedError","level":"error","dsc":"x"}]}');
  verificar('M8 AlreadyRollbackedError -> YA_REVERTIDO', pkg_vpos_mensajes.clasificar_rollback(v_s) = 'YA_REVERTIDO');
  v_s := pkg_vpos_mensajes.leer_mensajes('{"status":"error","messages":[{"key":"TransactionAlreadyConfirmed","level":"error","dsc":"x"}]}');
  verificar('M8 TransactionAlreadyConfirmed -> CUPONADA', pkg_vpos_mensajes.clasificar_rollback(v_s) = 'CUPONADA');
  v_s := pkg_vpos_mensajes.leer_mensajes('{"status":"error","messages":[{"key":"InvalidTokenError","level":"error","dsc":"x"}]}');
  verificar('M8 cualquier otro error -> ERROR', pkg_vpos_mensajes.clasificar_rollback(v_s) = 'ERROR');
  v_s := pkg_vpos_mensajes.leer_mensajes('<html>502</html>');
  verificar('M8 una respuesta que no es JSON (por ejemplo un 502) -> ERROR', pkg_vpos_mensajes.clasificar_rollback(v_s) = 'ERROR');

  verificar('M9 la respuesta a la confirmacion es {"status":"success"}', pkg_vpos_mensajes.respuesta_confirmacion_ok = '{"status":"success"}');
  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
end;
/

