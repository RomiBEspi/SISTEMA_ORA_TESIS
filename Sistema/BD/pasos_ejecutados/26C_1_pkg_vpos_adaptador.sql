-- 26C_1: PKG_VPOS_ADAPTADOR (parte 1): inicia el pago en Bancard y consulta su estado. Une PKG_PAGO_ONLINE (reglas y
-- estados), PKG_VPOS_MENSAJES (JSON), PKG_VPOS_TOKEN (firmas), PKG_SECRETO (clave privada) y PKG_VPOS_HTTP (transporte).
--   iniciar_pago:           valida la configuracion, crea el pedido (CREADO), envia single_buy y lo deja EN_PROCESO con el
--                           process_id que usa el iframe de Bancard; si Bancard no responde o rechaza, queda FALLIDO.
--   consultar_confirmacion: get_confirmation de un pedido EN_PROCESO y lo procesa igual que una confirmacion recibida.
-- La clave privada se descifra solo dentro del paquete, nunca se guarda en evento_pago ni sale en un mensaje de error.
-- No hace commit: el llamador confirma la transaccion. Pendiente (parte 2): rollback, resolver pendientes, expiracion.
-- Errores propios: ORA-20144 configuracion invalida, ORA-20145 pedido o conexion inexistente.
-- Ejecutar como AGUATERA.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_vpos_adaptador as
  -- p_resultado: OK o FALLIDO. p_process_id es el que recibe el iframe (checkout) de Bancard.
  procedure iniciar_pago(
    p_id_conexion in  number,
    p_monto_gs    in  number,
    p_descripcion in  varchar2 default null,
    p_id_config   in  number   default null,
    p_id_pedido   out number,
    p_process_id  out varchar2,
    p_resultado   out varchar2,
    p_mensaje     out varchar2);

  -- p_resultado: APROBADO, RECHAZADO, EN_PROCESO, YA_PROCESADO, CONCILIAR, IGNORADO (los de recibir_confirmacion),
  -- NO_PAGADO (Bancard no tiene un pago para ese pedido) o ERROR (no se pudo consultar; el pedido no cambia).
  procedure consultar_confirmacion(
    p_id_pedido in  number,
    p_resultado out varchar2,
    p_mensaje   out varchar2);
end pkg_vpos_adaptador;
/
show errors

create or replace package body pkg_vpos_adaptador as
  c_ruta_single_buy    constant varchar2(60) := '/vpos/api/0.3/single_buy';
  c_ruta_confirmacion  constant varchar2(60) := '/vpos/api/0.3/single_buy/confirmations';

  type t_cfg is record (
    id_empresa      number,
    id_config       number,
    url_base        varchar2(300),
    clave_publica   varchar2(100),
    clave_privada   varchar2(100),
    url_retorno     varchar2(255),
    url_cancelacion varchar2(255));

  -- Lee y valida la configuracion de Bancard; descifra la clave privada
  function cargar_config(p_id_config in number, p_exige_retorno in boolean) return t_cfg is
    v_cfg      t_cfg;
    v_codigo   proveedor_pago.codigo%type;
    v_estado   config_pago_empresa.estado%type;
    v_cifrada  raw(512);
  begin
    begin
      select c.id_empresa, c.id_config, rtrim(c.url_base, '/'), c.clave_publica, c.clave_privada_cifrada,
             c.url_retorno, c.url_cancelacion, p.codigo, c.estado
        into v_cfg.id_empresa, v_cfg.id_config, v_cfg.url_base, v_cfg.clave_publica, v_cifrada,
             v_cfg.url_retorno, v_cfg.url_cancelacion, v_codigo, v_estado
        from config_pago_empresa c join proveedor_pago p on p.id_proveedor = c.id_proveedor
       where c.id_config = p_id_config;
    exception
      when no_data_found then
        raise_application_error(-20144, 'La configuracion de pago no existe');
    end;
    if v_codigo <> 'BANCARD_VPOS' then
      raise_application_error(-20144, 'La configuracion de pago no es de Bancard vPOS');
    end if;
    if v_estado <> 'ACTIVA' then
      raise_application_error(-20144, 'La configuracion de pago de Bancard esta inactiva');
    end if;
    if trim(v_cfg.clave_publica) is null or v_cifrada is null then
      raise_application_error(-20144, 'Faltan las claves de Bancard en la configuracion de pago');
    end if;
    if p_exige_retorno and trim(v_cfg.url_retorno) is null then
      raise_application_error(-20144, 'Falta la URL de retorno en la configuracion de pago');
    end if;
    v_cfg.clave_privada := agua_secretos.pkg_secreto.descifrar(v_cifrada);
    return v_cfg;
  end cargar_config;

  -- Llama a Bancard y deja la traza (solo la respuesta; nunca el mensaje enviado, que lleva el token)
  procedure llamar(
    p_cfg       in  t_cfg,
    p_id_pedido in  number,
    p_operacion in  varchar2,
    p_ruta      in  varchar2,
    p_json      in  clob,
    p_status    out number,
    p_respuesta out clob,
    p_ok        out boolean,
    p_error     out varchar2)
  is
  begin
    p_ok := true;
    p_error := null;
    begin
      pkg_vpos_http.enviar('POST', p_cfg.url_base || p_ruta, p_json, p_status, p_respuesta);
    exception
      when others then
        p_ok := false;
        p_error := substr(sqlerrm, 1, 400);
    end;
    pkg_pago_online.registrar_traza(p_cfg.id_empresa, p_id_pedido, p_cfg.id_config, 'SALIENTE', p_operacion, null,
                                    case when p_ok then p_respuesta end,
                                    case when p_ok then 'OK' else 'ERROR' end,
                                    case when p_ok then 'HTTP ' || p_status else p_error end);
  end llamar;

  procedure iniciar_pago(
    p_id_conexion in  number,
    p_monto_gs    in  number,
    p_descripcion in  varchar2 default null,
    p_id_config   in  number   default null,
    p_id_pedido   out number,
    p_process_id  out varchar2,
    p_resultado   out varchar2,
    p_mensaje     out varchar2)
  is
    v_id_empresa number;
    v_id_config  number := p_id_config;
    v_cfg        t_cfg;
    v_json       clob;
    v_status     number;
    v_resp       clob;
    v_ok         boolean;
    v_error      varchar2(400);
    v_s          pkg_vpos_mensajes.t_simple;
  begin
    p_id_pedido := null;
    p_process_id := null;
    p_resultado := null;
    p_mensaje := null;

    begin
      select id_empresa into v_id_empresa from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20145, 'La conexion no existe');
    end;
    if v_id_config is null then
      select max(id_config) into v_id_config from config_pago_empresa
       where id_empresa = v_id_empresa and es_principal = 'S' and estado = 'ACTIVA';
    end if;
    if v_id_config is null then
      raise_application_error(-20144, 'La empresa no tiene una configuracion de pago activa');
    end if;

    -- Se valida todo antes de crear el pedido: una configuracion mala no deja pedidos huerfanos
    v_cfg := cargar_config(v_id_config, true);
    if v_cfg.id_empresa <> v_id_empresa then
      raise_application_error(-20144, 'La configuracion de pago no pertenece a la empresa de la conexion');
    end if;

    p_id_pedido := pkg_pago_online.crear_pedido(p_id_conexion, p_monto_gs, p_descripcion, v_id_config);

    v_json := pkg_vpos_mensajes.single_buy_json(v_cfg.clave_publica, v_cfg.clave_privada, p_id_pedido, p_monto_gs,
                                                nvl(trim(p_descripcion), 'Pago de agua'), v_cfg.url_retorno,
                                                v_cfg.url_cancelacion);
    llamar(v_cfg, p_id_pedido, 'single_buy', c_ruta_single_buy, v_json, v_status, v_resp, v_ok, v_error);

    if not v_ok then
      pkg_pago_online.marcar_fallido(p_id_pedido, 'No se pudo contactar a Bancard');
      p_resultado := 'FALLIDO';
      p_mensaje := 'No se pudo conectar con el servicio de pagos. Intente de nuevo en unos minutos.';
      return;
    end if;

    v_s := pkg_vpos_mensajes.leer_single_buy(v_resp);
    if v_s.status = 'success' and v_s.process_id is not null and v_status between 200 and 299 then
      pkg_pago_online.marcar_en_proceso(p_id_pedido, v_s.process_id);
      p_process_id := v_s.process_id;
      p_resultado := 'OK';
    else
      pkg_pago_online.marcar_fallido(p_id_pedido,
        substr('Bancard no acepto el pedido (HTTP ' || v_status || '): ' || nvl(v_s.clave, v_s.status) || ' ' || v_s.mensaje, 1, 250));
      p_resultado := 'FALLIDO';
      p_mensaje := 'El servicio de pagos no pudo iniciar el pago. Intente de nuevo o pague en la oficina.';
    end if;
  end iniciar_pago;

  procedure consultar_confirmacion(
    p_id_pedido in  number,
    p_resultado out varchar2,
    p_mensaje   out varchar2)
  is
    v_id_config number;
    v_estado    pedido_pago.estado%type;
    v_cfg       t_cfg;
    v_json      clob;
    v_status    number;
    v_resp      clob;
    v_ok        boolean;
    v_error     varchar2(400);
    v_c         pkg_vpos_mensajes.t_confirmacion;
    v_s         pkg_vpos_mensajes.t_simple;
  begin
    p_resultado := null;
    p_mensaje := null;
    begin
      select id_config, estado into v_id_config, v_estado from pedido_pago where id_pedido = p_id_pedido;
    exception
      when no_data_found then
        raise_application_error(-20145, 'El pedido no existe');
    end;

    if v_estado in ('APROBADO', 'RECHAZADO', 'REVERTIDO') then
      p_resultado := 'YA_PROCESADO';
      return;
    elsif v_estado <> 'EN_PROCESO' then
      p_resultado := 'ERROR';
      p_mensaje := 'El pedido esta ' || v_estado || ': no hay nada que consultar a Bancard';
      return;
    end if;

    v_cfg  := cargar_config(v_id_config, false);
    v_json := pkg_vpos_mensajes.get_confirmation_json(v_cfg.clave_publica, v_cfg.clave_privada, p_id_pedido);
    llamar(v_cfg, p_id_pedido, 'get_confirmation', c_ruta_confirmacion, v_json, v_status, v_resp, v_ok, v_error);
    if not v_ok then
      p_resultado := 'ERROR';
      p_mensaje := 'No se pudo consultar a Bancard';
      return;
    end if;

    v_c := pkg_vpos_mensajes.leer_confirmacion(v_resp);
    if v_c.valido = 'S' then
      -- La respuesta debe ser de este pedido
      if v_c.shop_process_id is null or v_c.shop_process_id <> p_id_pedido then
        pkg_pago_online.registrar_traza(v_cfg.id_empresa, p_id_pedido, v_cfg.id_config, 'ENTRANTE', 'get_confirmation',
                                        null, v_resp, 'ERROR', 'La respuesta de Bancard es de otro pedido');
        p_resultado := 'ERROR';
        p_mensaje := 'La respuesta de Bancard no corresponde a este pedido';
        return;
      end if;
      -- La respuesta viene directo de Bancard por HTTPS al servidor configurado: no hay token que verificar
      pkg_pago_online.recibir_confirmacion(
        p_id_config => v_cfg.id_config, p_shop_process_id => v_c.shop_process_id, p_response => v_c.response,
        p_codigo_respuesta => v_c.codigo, p_monto_gs => v_c.monto, p_moneda => nvl(v_c.moneda, 'PYG'),
        p_codigo_autorizacion => v_c.autorizacion, p_numero_ticket => v_c.ticket,
        p_descripcion_respuesta => v_c.descripcion, p_tipo_medio => v_c.tipo_medio, p_origen_tarjeta => v_c.origen,
        p_indice_riesgo => v_c.riesgo, p_token_valido => 'S', p_cuerpo => v_resp, p_resultado => p_resultado);
      return;
    end if;

    v_s := pkg_vpos_mensajes.leer_mensajes(v_resp);
    if v_s.clave = 'PaymentNotFoundError' then
      p_resultado := 'NO_PAGADO';
      p_mensaje := 'Bancard no tiene un pago para este pedido';
    else
      p_resultado := 'ERROR';
      p_mensaje := substr('Respuesta no reconocida de Bancard (HTTP ' || v_status || '): ' || nvl(v_s.clave, v_s.status), 1, 400);
    end if;
  end consultar_confirmacion;
end pkg_vpos_adaptador;
/
show errors

-- ---------------------------------------------------------------------
-- Pruebas con Bancard simulado (PKG_VPOS_HTTP). Todo se deshace con rollback. No se llama a Bancard.
-- ---------------------------------------------------------------------
declare
  c_clave constant varchar2(40) := 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789T1ab';
  v_id_empresa number;
  v_id_usuario number;
  v_id_prov    number;
  v_cfg        number;
  v_cfg_sinclave number;
  v_cfg_sim    number;
  v_c1 number; v_c2 number; v_c3 number;
  v_id number; v_pid varchar2(100); v_res varchar2(30); v_msg varchar2(500);
  v_f number;   -- pedido fallido de la prueba A4
  v_x number;
  v_n number;
  v_n2 number;
  v_texto varchar2(400);
  v_pedidos_antes number;
  v_pagos_antes number;
  v_total number := 0;
  v_bien  number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_bien := v_bien + 1;
      dbms_output.put_line('OK     ' || rpad(p_nombre, 78) || nvl2(p_detalle, ' [' || substr(p_detalle, 1, 80) || ']', ''));
    else
      dbms_output.put_line('FALLO  ' || rpad(p_nombre, 78) || nvl2(p_detalle, ' [' || substr(p_detalle, 1, 200) || ']', ''));
    end if;
  end;

  function estado_de(p_id number) return varchar2 is
    v_e pedido_pago.estado%type;
  begin
    select estado into v_e from pedido_pago where id_pedido = p_id;
    return v_e;
  end;

  -- Confirmacion de get_confirmation tal como la devuelve Bancard
  function conf(p_id number, p_response varchar2, p_codigo varchar2, p_monto varchar2, p_desc varchar2) return clob is
  begin
    return '{"status":"success","confirmation":{"token":"abc","shop_process_id":' || p_id
        || ',"response":"' || p_response || '","response_details":"Procesado","amount":"' || p_monto
        || '","currency":"PYG","authorization_number":"123456","ticket_number":"123456789012345","response_code":"'
        || p_codigo || '","response_description":"' || p_desc
        || '","extended_response_description":null,"security_information":{"customer_ip":"10.0.0.1","card_source":"L","card_country":"PARAGUAY","version":"0.3","risk_index":0}}}';
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_prov from proveedor_pago where codigo = 'BANCARD_VPOS';
  select max(c.id_config) into v_cfg_sim from config_pago_empresa c join proveedor_pago p on p.id_proveedor = c.id_proveedor
   where c.id_empresa = v_id_empresa and p.codigo = 'SIMULADOR' and c.estado = 'ACTIVA';
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;
  select count(*) into v_pagos_antes from pago where id_empresa = v_id_empresa;

  -- Dos configuraciones de prueba de Bancard (se deshacen): una completa y otra sin clave privada
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada, url_base,
                                   url_retorno, url_cancelacion, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, 'PRUEBA', 'BANCARD-PUB-PRUEBA', agua_secretos.pkg_secreto.cifrar(c_clave), 'https://bancard.invalid/',
            'https://app.invalid/retorno', 'https://app.invalid/cancelado', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_cfg;
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, 'PRODUCCION', 'BANCARD-PUB-SINCLAVE', 'https://bancard.invalid', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_cfg_sinclave;

  select id_conexion into v_c1 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select min(id_conexion), max(id_conexion) into v_c2, v_c3 from conexion
   where id_empresa = v_id_empresa and codigo in ('PYT-001', 'PYT-002');

  pkg_vpos_http.apagar_simulacion;

  -- A1..A3: inicio exitoso
  pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"PROC-ADAPT-1"}');
  pkg_vpos_adaptador.iniciar_pago(v_c1, 5000, 'Pago de prueba', v_cfg, v_id, v_pid, v_res, v_msg);
  select count(*) into v_n from pedido_pago where id_pedido = v_id and estado = 'EN_PROCESO' and id_externo = 'PROC-ADAPT-1';
  verificar('A1 inicio correcto: pedido EN_PROCESO con el process_id de Bancard', v_res = 'OK' and v_pid = 'PROC-ADAPT-1' and v_n = 1, v_res || ' ' || v_pid);
  verificar('A2 envia un POST a single_buy sin la clave privada y con la publica',
            pkg_vpos_http.ultimo_metodo = 'POST'
            and pkg_vpos_http.ultima_url = 'https://bancard.invalid/vpos/api/0.3/single_buy'
            and instr(pkg_vpos_http.ultimo_cuerpo, '"shop_process_id":' || v_id) > 0
            and instr(pkg_vpos_http.ultimo_cuerpo, 'BANCARD-PUB-PRUEBA') > 0
            and instr(pkg_vpos_http.ultimo_cuerpo, c_clave) = 0,
            pkg_vpos_http.ultima_url);
  select count(*) into v_n from evento_pago where id_pedido = v_id and operacion = 'single_buy' and resultado = 'OK';
  verificar('A3 deja la traza del envio', v_n = 1, to_char(v_n));
  select count(*) into v_n from evento_pago where id_pedido = v_id and dbms_lob.instr(cuerpo, c_clave) > 0;
  verificar('A3 ninguna traza contiene la clave privada', v_n = 0, to_char(v_n));

  -- C1, C2: consulta con pago aprobado
  pkg_vpos_http.simular_respuesta(200, conf(v_id, 'S', '00', '5000.00', 'Transaccion aprobada'));
  pkg_vpos_adaptador.consultar_confirmacion(v_id, v_res, v_msg);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'PROC-ADAPT-1' and estado = 'CONFIRMADO';
  verificar('C1 consulta con pago aprobado: pedido APROBADO y pago registrado', v_res = 'APROBADO' and estado_de(v_id) = 'APROBADO' and v_n = 1, v_res || '/' || v_n);
  verificar('C1 la consulta va a /single_buy/confirmations y no lleva la clave privada',
            pkg_vpos_http.ultima_url = 'https://bancard.invalid/vpos/api/0.3/single_buy/confirmations'
            and instr(pkg_vpos_http.ultimo_cuerpo, c_clave) = 0,
            pkg_vpos_http.ultima_url);
  pkg_vpos_adaptador.consultar_confirmacion(v_id, v_res, v_msg);
  verificar('C2 consultar un pedido ya aprobado no llama a Bancard (YA_PROCESADO)', v_res = 'YA_PROCESADO', v_res);

  -- A4: Bancard rechaza el pedido
  pkg_vpos_http.simular_respuesta(200, '{"status":"error","messages":[{"level":"error","key":"InvalidPublicKeyError","dsc":"Clave publica invalida"}]}');
  pkg_vpos_adaptador.iniciar_pago(v_c1, 3000, null, v_cfg, v_f, v_pid, v_res, v_msg);
  select count(*) into v_n from pedido_pago where id_pedido = v_f and estado = 'FALLIDO' and motivo_cierre like '%InvalidPublicKeyError%';
  verificar('A4 si Bancard rechaza el pedido queda FALLIDO con el motivo', v_res = 'FALLIDO' and v_pid is null and v_n = 1 and v_msg is not null, v_res);

  -- A5: sin conexion con Bancard
  pkg_vpos_http.simular_error('timeout');
  pkg_vpos_adaptador.iniciar_pago(v_c1, 3000, null, v_cfg, v_x, v_pid, v_res, v_msg);
  verificar('A5 error de transporte: el pedido queda FALLIDO y el usuario recibe un aviso',
            v_res = 'FALLIDO' and estado_de(v_x) = 'FALLIDO' and v_msg is not null, v_res);

  -- A6: respuesta que no es JSON
  pkg_vpos_http.simular_respuesta(500, '<html>Error</html>');
  pkg_vpos_adaptador.iniciar_pago(v_c1, 3000, null, v_cfg, v_x, v_pid, v_res, v_msg);
  verificar('A6 respuesta 500 sin JSON: pedido FALLIDO', v_res = 'FALLIDO' and estado_de(v_x) = 'FALLIDO', v_res);

  -- A7, A8: configuraciones invalidas no dejan pedidos
  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  begin
    pkg_vpos_adaptador.iniciar_pago(v_c1, 1000, null, v_cfg_sinclave, v_x, v_pid, v_res, v_msg);
    v_texto := 'SIN ERROR';
  exception when others then v_texto := sqlerrm;
  end;
  select count(*) into v_n2 from pedido_pago where id_empresa = v_id_empresa;
  verificar('A7 configuracion sin clave privada rechazada (20144) y sin pedido nuevo',
            v_texto like '%ORA-20144%' and v_n2 = v_n, v_texto);
  begin
    pkg_vpos_adaptador.iniciar_pago(v_c1, 1000, null, v_cfg_sim, v_x, v_pid, v_res, v_msg);
    v_texto := 'SIN ERROR';
  exception when others then v_texto := sqlerrm;
  end;
  verificar('A8 configuracion del simulador rechazada (20144)', v_texto like '%ORA-20144%', v_texto);

  -- C3: pago rechazado
  pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"PROC-ADAPT-2"}');
  pkg_vpos_adaptador.iniciar_pago(v_c2, 4000, null, v_cfg, v_id, v_pid, v_res, v_msg);
  select count(*) into v_n from pago where id_empresa = v_id_empresa;
  pkg_vpos_http.simular_respuesta(200, conf(v_id, 'N', '51', '4000.00', 'Fondos insuficientes'));
  pkg_vpos_adaptador.consultar_confirmacion(v_id, v_res, v_msg);
  select count(*) into v_n2 from pago where id_empresa = v_id_empresa;
  verificar('C3 pago rechazado: pedido RECHAZADO y sin pago nuevo',
            v_res = 'RECHAZADO' and estado_de(v_id) = 'RECHAZADO' and v_n2 = v_n, v_res);

  -- C4..C8 sobre un pedido EN_PROCESO
  pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"PROC-ADAPT-3"}');
  pkg_vpos_adaptador.iniciar_pago(v_c3, 6000, null, v_cfg, v_id, v_pid, v_res, v_msg);
  pkg_vpos_http.simular_respuesta(200, '{"status":"error","messages":[{"level":"error","key":"PaymentNotFoundError","dsc":"No se encontro el pago"}]}');
  pkg_vpos_adaptador.consultar_confirmacion(v_id, v_res, v_msg);
  verificar('C4 Bancard sin pago para el pedido: NO_PAGADO y el pedido no cambia', v_res = 'NO_PAGADO' and estado_de(v_id) = 'EN_PROCESO', v_res);
  pkg_vpos_http.simular_respuesta(200, conf(v_id + 999, 'S', '00', '6000.00', 'Transaccion aprobada'));
  pkg_vpos_adaptador.consultar_confirmacion(v_id, v_res, v_msg);
  verificar('C5 respuesta de otro pedido: ERROR y no se registra nada', v_res = 'ERROR' and estado_de(v_id) = 'EN_PROCESO', v_res);
  pkg_vpos_http.simular_respuesta(200, conf(v_id, 'S', '00', '7000.00', 'Transaccion aprobada'));
  pkg_vpos_adaptador.consultar_confirmacion(v_id, v_res, v_msg);
  verificar('C6 aprobada con otro monto: va a conciliacion y el pedido sigue abierto', v_res = 'CONCILIAR' and estado_de(v_id) = 'EN_PROCESO', v_res);
  pkg_vpos_http.simular_error('sin red');
  pkg_vpos_adaptador.consultar_confirmacion(v_id, v_res, v_msg);
  verificar('C7 error de transporte al consultar: ERROR sin excepcion y el pedido no cambia', v_res = 'ERROR' and estado_de(v_id) = 'EN_PROCESO', v_res);
  pkg_vpos_http.simular_respuesta(200, 'esto no es json');
  pkg_vpos_adaptador.consultar_confirmacion(v_id, v_res, v_msg);
  verificar('C8 respuesta que no es JSON: ERROR y el pedido no cambia', v_res = 'ERROR' and estado_de(v_id) = 'EN_PROCESO', v_res);

  -- C9: pedido que no esta EN_PROCESO: no se llama a Bancard
  pkg_vpos_adaptador.consultar_confirmacion(v_f, v_res, v_msg);
  verificar('C9 pedido FALLIDO: no se consulta a Bancard (ERROR con aviso)', v_res = 'ERROR' and v_msg like '%FALLIDO%', v_res);
  begin
    pkg_vpos_adaptador.consultar_confirmacion(-1, v_res, v_msg);
    v_texto := 'SIN ERROR';
  exception when others then v_texto := sqlerrm;
  end;
  verificar('C9 pedido inexistente (20145)', v_texto like '%ORA-20145%', v_texto);

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  pkg_vpos_http.apagar_simulacion;
  rollback;

  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
  select count(*) into v_n from pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pagos = ' || v_pagos_antes, v_n = v_pagos_antes, to_char(v_n));
  select count(*) into v_n from config_pago_empresa where clave_publica like 'BANCARD-PUB-%';
  verificar('Pruebas deshechas: sin configuraciones de prueba', v_n = 0, to_char(v_n));
end;
/

prompt === Morosos: debe seguir en 65 / 19780000 / 989 ===
select count(*) morosos, sum(deuda_gs) deuda_gs, sum(meses_adeudados) meses
  from v_app_moroso where id_empresa = 1;
