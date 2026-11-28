-- 25A_1: PKG_VPOS_MENSAJES. Arma los mensajes JSON que se envian a Bancard y lee las respuestas (guia 1.25.1).
-- Es codigo puro: no llama a Bancard, no lee ni cambia tablas y recibe las claves como parametros.
--   Salida:   single_buy, get_confirmation, rollback, respuesta a la confirmacion ({"status":"success"}).
--   Entrada:  respuesta de single_buy, confirmacion (la que envia Bancard y la de la consulta), respuesta de rollback.
-- Los tokens salen de PKG_VPOS_TOKEN. Los ejemplos de las pruebas son los de la guia de Bancard.
-- Ejecutar como AGUATERA.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_vpos_mensajes as
  type t_simple is record (
    status     varchar2(20),    -- success, error o JSON_INVALIDO
    process_id varchar2(100),
    clave      varchar2(60),    -- key del primer mensaje (por ejemplo InvalidTokenError)
    mensaje    varchar2(500));

  type t_confirmacion is record (
    valido          varchar2(1),    -- S si el JSON se pudo leer
    shop_process_id number,
    token           varchar2(64),
    response        varchar2(1),
    codigo          varchar2(10),
    monto_texto     varchar2(30),   -- tal como llego, necesario para verificar el token
    monto           number,
    moneda          varchar2(3),
    autorizacion    varchar2(30),
    ticket          varchar2(30),
    descripcion     varchar2(200),
    extendida       varchar2(300),
    origen          varchar2(1),
    riesgo          number,
    tipo_medio      varchar2(20));

  function single_buy_json(p_clave_publica in varchar2, p_clave_privada in varchar2, p_shop_process_id in number,
                           p_monto in number, p_descripcion in varchar2, p_url_retorno in varchar2,
                           p_url_cancelacion in varchar2 default null) return clob;
  function get_confirmation_json(p_clave_publica in varchar2, p_clave_privada in varchar2,
                                 p_shop_process_id in number) return clob;
  function rollback_json(p_clave_publica in varchar2, p_clave_privada in varchar2,
                         p_shop_process_id in number) return clob;
  function respuesta_confirmacion_ok return varchar2;

  function leer_single_buy(p_json in clob) return t_simple;
  -- Respuesta con estado y mensajes (rollback y get_confirmation con error)
  function leer_mensajes(p_json in clob) return t_simple;
  -- Confirmacion que envia Bancard (raiz operation) o respuesta de get_confirmation (raiz confirmation)
  function leer_confirmacion(p_json in clob) return t_confirmacion;
  -- OK, NO_PAGADO, YA_REVERTIDO, CUPONADA o ERROR
  function clasificar_rollback(p_respuesta in t_simple) return varchar2;
end pkg_vpos_mensajes;
/

create or replace package body pkg_vpos_mensajes as

  function jv(p_json in clob, p_ruta in varchar2) return varchar2 is
    v_valor varchar2(4000);
  begin
    execute immediate 'select json_value(:j, ''' || p_ruta || ''' returning varchar2(4000)) from dual'
      into v_valor using p_json;
    return v_valor;
  exception
    when others then
      return null;
  end;

  function jv2(p_json in clob, p_campo in varchar2) return varchar2 is
  begin
    return coalesce(jv(p_json, '$.operation.' || p_campo), jv(p_json, '$.confirmation.' || p_campo));
  end;

  function es_json(p_json in clob) return boolean is
    v_si number;
  begin
    select case when p_json is json then 1 else 0 end into v_si from dual;
    return v_si = 1;
  end;

  function a_numero(p_texto in varchar2) return number is
  begin
    return to_number(p_texto, '999999999999999.99', 'NLS_NUMERIC_CHARACTERS=''.,''');
  exception
    when others then
      return null;
  end;

  function single_buy_json(p_clave_publica in varchar2, p_clave_privada in varchar2, p_shop_process_id in number,
                           p_monto in number, p_descripcion in varchar2, p_url_retorno in varchar2,
                           p_url_cancelacion in varchar2 default null) return clob is
    v_json   clob;
    v_token  varchar2(32) := pkg_vpos_token.single_buy(p_clave_privada, p_shop_process_id, p_monto, 'PYG');
    v_monto  varchar2(30) := pkg_vpos_token.monto_texto(p_monto);
    v_desc   varchar2(20) := substr(nvl(trim(p_descripcion), 'Pago de agua'), 1, 20);
  begin
    if trim(p_clave_publica) is null or trim(p_url_retorno) is null then
      raise_application_error(-20141, 'Faltan la clave publica o la URL de retorno');
    end if;
    select json_object(
             'public_key' value p_clave_publica,
             'operation' value json_object(
                'token' value v_token,
                'shop_process_id' value p_shop_process_id,
                'currency' value 'PYG',
                'amount' value v_monto,
                'description' value v_desc,
                'return_url' value p_url_retorno,
                'cancel_url' value p_url_cancelacion
                absent on null returning varchar2(4000)) format json
             absent on null returning clob)
      into v_json from dual;
    return v_json;
  end;

  function get_confirmation_json(p_clave_publica in varchar2, p_clave_privada in varchar2,
                                 p_shop_process_id in number) return clob is
    v_json  clob;
    v_token varchar2(32) := pkg_vpos_token.get_confirmation(p_clave_privada, p_shop_process_id);
    v_shop  varchar2(20) := to_char(p_shop_process_id, 'TM');
  begin
    select json_object(
             'public_key' value p_clave_publica,
             'operation' value json_object('token' value v_token, 'shop_process_id' value v_shop
                                           returning varchar2(4000)) format json
             returning clob)
      into v_json from dual;
    return v_json;
  end;

  function rollback_json(p_clave_publica in varchar2, p_clave_privada in varchar2,
                         p_shop_process_id in number) return clob is
    v_json  clob;
    v_token varchar2(32) := pkg_vpos_token.rollback_pedido(p_clave_privada, p_shop_process_id);
    v_shop  varchar2(20) := to_char(p_shop_process_id, 'TM');
  begin
    select json_object(
             'public_key' value p_clave_publica,
             'operation' value json_object('token' value v_token, 'shop_process_id' value v_shop
                                           returning varchar2(4000)) format json
             returning clob)
      into v_json from dual;
    return v_json;
  end;

  function respuesta_confirmacion_ok return varchar2 is
  begin
    return '{"status":"success"}';
  end;

  function leer_single_buy(p_json in clob) return t_simple is
    v t_simple;
  begin
    if not es_json(p_json) then
      v.status := 'JSON_INVALIDO';
      return v;
    end if;
    v.status     := substr(jv(p_json, '$.status'), 1, 20);
    v.process_id := substr(jv(p_json, '$.process_id'), 1, 100);
    v.clave      := substr(jv(p_json, '$.messages[0].key'), 1, 60);
    v.mensaje    := substr(jv(p_json, '$.messages[0].dsc'), 1, 500);
    return v;
  end;

  function leer_mensajes(p_json in clob) return t_simple is
  begin
    return leer_single_buy(p_json);
  end;

  function leer_confirmacion(p_json in clob) return t_confirmacion is
    v t_confirmacion;
  begin
    if not es_json(p_json) or (jv2(p_json, 'shop_process_id') is null and jv2(p_json, 'response') is null) then
      v.valido := 'N';
      return v;
    end if;
    v.valido          := 'S';
    v.shop_process_id := a_numero(jv2(p_json, 'shop_process_id'));
    v.token           := substr(jv2(p_json, 'token'), 1, 64);
    v.response        := upper(substr(jv2(p_json, 'response'), 1, 1));
    v.codigo          := upper(substr(jv2(p_json, 'response_code'), 1, 10));
    v.monto_texto     := substr(jv2(p_json, 'amount'), 1, 30);
    v.monto           := a_numero(v.monto_texto);
    v.moneda          := upper(substr(jv2(p_json, 'currency'), 1, 3));
    v.autorizacion    := substr(jv2(p_json, 'authorization_number'), 1, 30);
    v.ticket          := substr(jv2(p_json, 'ticket_number'), 1, 30);
    v.descripcion     := substr(jv2(p_json, 'response_description'), 1, 200);
    v.extendida       := substr(jv2(p_json, 'extended_response_description'), 1, 300);
    v.origen          := upper(substr(jv2(p_json, 'security_information.card_source'), 1, 1));
    v.riesgo          := a_numero(jv2(p_json, 'security_information.risk_index'));
    v.tipo_medio      := substr(jv2(p_json, 'extra_attributes.payment_card_type'), 1, 20);
    return v;
  end;

  function clasificar_rollback(p_respuesta in t_simple) return varchar2 is
  begin
    return case
             when p_respuesta.status = 'success' then 'OK'
             when p_respuesta.clave = 'RollbackSuccessful' then 'OK'
             when p_respuesta.clave = 'PaymentNotFoundError' then 'NO_PAGADO'
             when p_respuesta.clave = 'AlreadyRollbackedError' then 'YA_REVERTIDO'
             when p_respuesta.clave = 'TransactionAlreadyConfirmed' then 'CUPONADA'
             else 'ERROR' end;
  end;
end pkg_vpos_mensajes;
/

show errors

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
