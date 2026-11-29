-- Pruebas del paso 27B (extraidas de 27B_1_pkg_vpos_adaptador_v3.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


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


-- ---------------------------------------------------------------------
-- Pruebas nuevas (parte 2): rollback_pedido y resolver_pendientes con Bancard simulado. Todo se deshace.
-- ---------------------------------------------------------------------
declare
  c_clave constant varchar2(40) := 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789T1ab';
  v_id_empresa number;
  v_id_usuario number;
  v_id_prov    number;
  v_cfg        number;
  v_c1 number; v_c2 number; v_c3 number; v_c4 number; v_c5 number;
  v_b1 number; v_b2 number; v_b3 number;
  v_s1 number; v_s2 number; v_s3 number; v_s4 number; v_s5 number;
  v_res varchar2(30); v_msg varchar2(500); v_pid varchar2(100);
  v_ap number; v_ce number; v_co number; v_pe number;
  v_n number;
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

  function conf(p_id number, p_response varchar2, p_codigo varchar2, p_monto varchar2, p_desc varchar2) return clob is
  begin
    return '{"status":"success","confirmation":{"token":"abc","shop_process_id":' || p_id
        || ',"response":"' || p_response || '","response_details":"Procesado","amount":"' || p_monto
        || '","currency":"PYG","authorization_number":"123456","ticket_number":"123456789012345","response_code":"'
        || p_codigo || '","response_description":"' || p_desc
        || '","extended_response_description":null,"security_information":{"customer_ip":"10.0.0.1","card_source":"L","card_country":"PARAGUAY","version":"0.3","risk_index":0}}}';
  end;

  function err(p_clave varchar2) return clob is
  begin
    return '{"status":"error","messages":[{"level":"error","key":"' || p_clave || '","dsc":"mensaje de Bancard"}]}';
  end;

  -- Pedido iniciado y aprobado (dos respuestas simuladas)
  function aprobado(p_conexion number, p_monto number, p_process varchar2) return number is
    v_id number; v_p varchar2(100); v_r varchar2(30); v_m varchar2(500);
  begin
    pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"' || p_process || '"}');
    pkg_vpos_adaptador.iniciar_pago(p_conexion, p_monto, 'Prueba', v_cfg, v_id, v_p, v_r, v_m);
    pkg_vpos_http.simular_respuesta(200, conf(v_id, 'S', '00', to_char(p_monto) || '.00', 'Transaccion aprobada'));
    pkg_vpos_adaptador.consultar_confirmacion(v_id, v_r, v_m);
    return v_id;
  end;

  -- Pedido EN_PROCESO ya vencido
  function vencido(p_conexion number, p_monto number, p_process varchar2) return number is
    v_id number; v_p varchar2(100); v_r varchar2(30); v_m varchar2(500);
  begin
    pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"' || p_process || '"}');
    pkg_vpos_adaptador.iniciar_pago(p_conexion, p_monto, 'Prueba', v_cfg, v_id, v_p, v_r, v_m);
    update pedido_pago set fecha_limite = systimestamp - interval '1' hour where id_pedido = v_id;
    return v_id;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_prov from proveedor_pago where codigo = 'BANCARD_VPOS';
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;
  select count(*) into v_pagos_antes from pago where id_empresa = v_id_empresa;

  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada, url_base,
                                   url_retorno, url_cancelacion, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, 'PRUEBA', 'BANCARD-PUB-PRUEBA', agua_secretos.pkg_secreto.cifrar(c_clave), 'https://bancard.invalid',
            'https://app.invalid/retorno', 'https://app.invalid/cancelado', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_cfg;
  select id_conexion into v_c1 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select id_conexion into v_c2 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-001';
  select id_conexion into v_c3 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-002';
  select id_conexion into v_c4 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-003';
  select id_conexion into v_c5 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-004';

  pkg_vpos_http.apagar_simulacion;

  -- B1: rollback del mismo dia
  v_b1 := aprobado(v_c1, 5000, 'PROC-B1');
  pkg_vpos_http.simular_respuesta(200, '{"status":"success"}');
  pkg_vpos_adaptador.rollback_pedido(v_b1, 'Pago duplicado', v_res, v_msg);
  select count(*) into v_n from pedido_pago pe join pago pg on pg.referencia_externa = 'PROC-B1' and pg.id_empresa = pe.id_empresa
   where pe.id_pedido = v_b1 and pe.estado = 'REVERTIDO' and pe.tipo_reversa = 'ROLLBACK' and pg.estado <> 'CONFIRMADO';
  verificar('B1 rollback del mismo dia: pedido REVERTIDO (ROLLBACK) y pago anulado', v_res = 'REVERTIDO' and v_n = 1, v_res || '/' || v_n);
  verificar('B1 llama a /single_buy/rollback sin la clave privada',
            pkg_vpos_http.ultima_url = 'https://bancard.invalid/vpos/api/0.3/single_buy/rollback'
            and instr(pkg_vpos_http.ultimo_cuerpo, c_clave) = 0 and instr(pkg_vpos_http.ultimo_cuerpo, '"shop_process_id":"' || v_b1 || '"') > 0,
            pkg_vpos_http.ultima_url);

  -- B2: pago de un dia anterior: manual, sin llamar a Bancard
  v_b2 := aprobado(v_c2, 6000, 'PROC-B2');
  update pedido_pago set fecha_respuesta = fecha_respuesta - interval '2' day where id_pedido = v_b2;
  pkg_vpos_adaptador.rollback_pedido(v_b2, 'Error de cobro', v_res, v_msg);
  verificar('B2 pago de un dia anterior: MANUAL, sin llamar a Bancard y sin cambios',
            v_res = 'MANUAL' and estado_de(v_b2) = 'APROBADO' and v_msg like '%cac@bancard.com.py%', v_res);

  -- B3..B6 sobre un mismo pedido aprobado hoy
  v_b3 := aprobado(v_c3, 7000, 'PROC-B3');
  pkg_vpos_http.simular_respuesta(200, err('PaymentNotFoundError'));
  pkg_vpos_adaptador.rollback_pedido(v_b3, 'Prueba', v_res, v_msg);
  verificar('B3 Bancard no encuentra el pago: ERROR y el pedido sigue APROBADO', v_res = 'ERROR' and estado_de(v_b3) = 'APROBADO', v_res);
  pkg_vpos_http.simular_respuesta(200, err('TransactionAlreadyConfirmed'));
  pkg_vpos_adaptador.rollback_pedido(v_b3, 'Prueba', v_res, v_msg);
  verificar('B4 Bancard ya confirmo el pago en el lote: MANUAL y el pedido sigue APROBADO', v_res = 'MANUAL' and estado_de(v_b3) = 'APROBADO', v_res);
  pkg_vpos_http.simular_error('timeout');
  pkg_vpos_adaptador.rollback_pedido(v_b3, 'Prueba', v_res, v_msg);
  verificar('B5 error de transporte: ERROR y el pedido sigue APROBADO', v_res = 'ERROR' and estado_de(v_b3) = 'APROBADO', v_res);
  pkg_vpos_http.simular_respuesta(200, err('AlreadyRollbackedError'));
  pkg_vpos_adaptador.rollback_pedido(v_b3, 'Prueba', v_res, v_msg);
  verificar('B6 Bancard ya lo habia revertido: REVERTIDO tambien aqui', v_res = 'REVERTIDO' and estado_de(v_b3) = 'REVERTIDO', v_res);

  -- B7: un pedido que no esta aprobado
  v_s1 := vencido(v_c4, 3000, 'PROC-B7');
  pkg_vpos_adaptador.rollback_pedido(v_s1, 'Prueba', v_res, v_msg);
  verificar('B7 un pedido EN_PROCESO no se revierte (ERROR, sin llamar a Bancard)', v_res = 'ERROR' and estado_de(v_s1) = 'EN_PROCESO', v_res);

  -- Resolver pendientes: S1 (c4, vencido, paga), S2, S3, S4, S5 (no vencido)
  v_s2 := vencido(v_c5, 2000, 'PROC-S2');
  -- c1, c2, c3 quedaron libres (pedidos revertidos o aprobados): c1, c2 y c3 tienen su ultimo pedido cerrado
  v_s3 := vencido(v_c1, 2500, 'PROC-S3');
  v_s4 := vencido(v_c2, 2600, 'PROC-S4');
  pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"PROC-S5"}');
  pkg_vpos_adaptador.iniciar_pago(v_c3, 2700, 'No vencido', v_cfg, v_s5, v_pid, v_res, v_msg);

  -- Orden por id_pedido: v_s1 (B7), v_s2, v_s3, v_s4, v_s5
  pkg_vpos_http.simular_respuesta(200, conf(v_s1, 'S', '00', '3000.00', 'Transaccion aprobada'));        -- paga
  pkg_vpos_http.simular_respuesta(200, err('PaymentNotFoundError'));                                      -- s2: no pagado
  pkg_vpos_http.simular_respuesta(200, err('PaymentNotFoundError'));                                      --     rollback sin cobro
  pkg_vpos_http.simular_respuesta(200, err('PaymentNotFoundError'));                                      -- s3: no pagado
  pkg_vpos_http.simular_respuesta(200, err('TransactionAlreadyConfirmed'));                               --     pero cobrado
  pkg_vpos_http.simular_error('sin red');                                                                 -- s4: no se pudo consultar
  pkg_vpos_adaptador.resolver_pendientes(v_id_empresa, v_ap, v_ce, v_co, v_pe);
  verificar('S1 un pedido vencido con pago se aprueba', estado_de(v_s1) = 'APROBADO', estado_de(v_s1));
  verificar('S2 sin pago y con rollback sin cobro: EXPIRADO', estado_de(v_s2) = 'EXPIRADO', estado_de(v_s2));
  select count(*) into v_n from pago_conciliacion where id_empresa = v_id_empresa and referencia_externa = 'PROC-S3';
  verificar('S3 cobro que Bancard no entrega: EXPIRADO y en conciliacion', estado_de(v_s3) = 'EXPIRADO' and v_n = 1, estado_de(v_s3) || '/' || v_n);
  verificar('S4 sin poder consultar: sigue EN_PROCESO para la proxima vez', estado_de(v_s4) = 'EN_PROCESO', estado_de(v_s4));
  verificar('S5 un pedido no vencido no se toca', estado_de(v_s5) = 'EN_PROCESO', estado_de(v_s5));
  verificar('S6 contadores: 1 aprobado, 2 cerrados, 1 a conciliacion, 1 pendiente',
            v_ap = 1 and v_ce = 2 and v_co = 1 and v_pe = 1, v_ap || '/' || v_ce || '/' || v_co || '/' || v_pe);

  -- S7: la proxima corrida resuelve el que quedo pendiente
  pkg_vpos_http.simular_respuesta(200, conf(v_s4, 'S', '00', '2600.00', 'Transaccion aprobada'));
  pkg_vpos_adaptador.resolver_pendientes(v_id_empresa, v_ap, v_ce, v_co, v_pe);
  verificar('S7 la siguiente corrida aprueba el pedido pendiente y no repite los demas',
            estado_de(v_s4) = 'APROBADO' and v_ap = 1 and v_ce = 0 and v_pe = 0, v_ap || '/' || v_ce || '/' || v_co || '/' || v_pe);

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  pkg_vpos_http.apagar_simulacion;
  rollback;

  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
  select count(*) into v_n from pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pagos = ' || v_pagos_antes, v_n = v_pagos_antes, to_char(v_n));
  select count(*) into v_n from pago_conciliacion where referencia_externa like 'PROC-%';
  verificar('Pruebas deshechas: sin casos de conciliacion de prueba', v_n = 0, to_char(v_n));
  select count(*) into v_n from config_pago_empresa where clave_publica like 'BANCARD-PUB-%';
  verificar('Pruebas deshechas: sin configuraciones de prueba', v_n = 0, to_char(v_n));
end;
/


-- ---------------------------------------------------------------------
-- Pruebas nuevas (parte 3): confirmacion enviada por Bancard con el token calculado de verdad. Todo se deshace.
-- ---------------------------------------------------------------------
declare
  c_clave constant varchar2(40) := 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789T1ab';
  v_id_empresa number;
  v_id_usuario number;
  v_id_prov    number;
  v_cfg        number;
  v_c1 number; v_c2 number; v_c3 number;
  v_a number; v_b number; v_d number;
  v_pid varchar2(100); v_res varchar2(30); v_msg varchar2(500);
  v_st number; v_rp varchar2(100);
  v_n number;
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

  -- Confirmacion tal como la envia Bancard (raiz "operation"). p_token nulo = el valido para ese monto
  function envio(p_id number, p_response varchar2, p_codigo varchar2, p_monto varchar2, p_token varchar2 default null) return clob is
  begin
    return '{"operation":{"token":"' || nvl(p_token, pkg_vpos_token.confirmacion(c_clave, p_id, p_monto, 'PYG'))
        || '","shop_process_id":' || p_id || ',"response":"' || p_response || '","response_details":"Procesado",'
        || '"amount":"' || p_monto || '","currency":"PYG","authorization_number":"123456","ticket_number":"123456789012345",'
        || '"response_code":"' || p_codigo || '","response_description":"Respuesta de prueba","extended_response_description":null,'
        || '"security_information":{"customer_ip":"10.0.0.1","card_source":"L","card_country":"PARAGUAY","version":"0.3","risk_index":0}}}';
  end;

  function abierto(p_conexion number, p_monto number, p_process varchar2) return number is
    v_id number; v_p varchar2(100); v_r varchar2(30); v_m varchar2(500);
  begin
    pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"' || p_process || '"}');
    pkg_vpos_adaptador.iniciar_pago(p_conexion, p_monto, 'Prueba', v_cfg, v_id, v_p, v_r, v_m);
    return v_id;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_prov from proveedor_pago where codigo = 'BANCARD_VPOS';
  select id_conexion into v_c1 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select id_conexion into v_c2 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-001';
  select id_conexion into v_c3 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-002';
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;
  select count(*) into v_pagos_antes from pago where id_empresa = v_id_empresa;

  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada, url_base,
                                   url_retorno, url_cancelacion, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, 'PRUEBA', 'BANCARD-PUB-PRUEBA', agua_secretos.pkg_secreto.cifrar(c_clave), 'https://bancard.invalid',
            'https://app.invalid/retorno', 'https://app.invalid/cancelado', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_cfg;
  pkg_vpos_http.apagar_simulacion;

  -- Y1, Y2: confirmacion aprobada, y repetida
  v_a := abierto(v_c1, 5000, 'PROC-Y1');
  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_cfg, envio(v_a, 'S', '00', '5000.00'), v_st, v_rp);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'PROC-Y1' and estado = 'CONFIRMADO';
  verificar('Y1 confirmacion aprobada con token valido: 200 {"status":"success"} y pago registrado',
            v_st = 200 and v_rp = '{"status":"success"}' and estado_de(v_a) = 'APROBADO' and v_n = 1, v_st || ' ' || v_rp || ' ' || v_n);
  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_cfg, envio(v_a, 'S', '00', '5000.00'), v_st, v_rp);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'PROC-Y1';
  verificar('Y2 la misma confirmacion repetida responde 200 y no cobra de nuevo', v_st = 200 and v_n = 1, v_st || ' ' || v_n);

  -- Y3: token invalido
  v_b := abierto(v_c2, 6000, 'PROC-Y3');
  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_cfg, envio(v_b, 'S', '00', '6000.00', 'abcdef0123456789abcdef0123456789'), v_st, v_rp);
  select count(*) into v_n from evento_pago where id_config = v_cfg and id_pedido is null and operacion = 'confirmacion' and token_valido = 'N' and resultado = 'IGNORADO';
  verificar('Y3 token invalido: 401, el pedido no cambia y la traza queda sin asociarse al pedido', v_st = 401 and estado_de(v_b) = 'EN_PROCESO' and v_n = 1, v_st || ' ' || v_n);
  verificar('Y3 la respuesta de error no revela nada', v_rp = '{"status":"error"}', v_rp);

  -- Y4: el monto no coincide (token valido para el monto enviado)
  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_cfg, envio(v_b, 'S', '00', '9999.00'), v_st, v_rp);
  verificar('Y4 aprobada con otro monto: 200 (se recibio) pero va a conciliacion y el pedido sigue abierto',
            v_st = 200 and estado_de(v_b) = 'EN_PROCESO', v_st || ' ' || estado_de(v_b));
  select count(*) into v_n from pago_conciliacion where id_empresa = v_id_empresa and referencia_externa = 'PROC-Y3';
  verificar('Y4 queda en conciliacion', v_n = 1, to_char(v_n));

  -- Y5, Y6: mensajes que no corresponden
  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_cfg, 'hola', v_st, v_rp);
  verificar('Y5 un cuerpo que no es una confirmacion: 400', v_st = 400, to_char(v_st));
  pkg_vpos_adaptador.recibir_confirmacion_bancard(-1, envio(v_b, 'S', '00', '6000.00'), v_st, v_rp);
  verificar('Y6 una configuracion inexistente en la URL: 404', v_st = 404, to_char(v_st));

  -- Y7: pedido desconocido con token valido
  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_cfg, envio(99999999, 'S', '00', '1000.00'), v_st, v_rp);
  select count(*) into v_n from pago_conciliacion where id_empresa = v_id_empresa and referencia_externa like '%99999999%';
  verificar('Y7 cobro de un pedido que no existe: 200 y a conciliacion', v_st = 200 and v_n = 1, v_st || ' ' || v_n);

  -- Y8, Y9: rechazo y mensaje incoherente
  v_d := abierto(v_c3, 4000, 'PROC-Y8');
  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_cfg, envio(v_d, 'S', '51', '4000.00'), v_st, v_rp);
  verificar('Y8 response S con codigo de rechazo (incoherente): 400 y el pedido no cambia', v_st = 400 and estado_de(v_d) = 'EN_PROCESO', v_st || ' ' || estado_de(v_d));
  pkg_vpos_adaptador.recibir_confirmacion_bancard(v_cfg, envio(v_d, 'N', '51', '4000.00'), v_st, v_rp);
  verificar('Y9 rechazo de la tarjeta: 200 y el pedido queda RECHAZADO', v_st = 200 and estado_de(v_d) = 'RECHAZADO', v_st || ' ' || estado_de(v_d));

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  pkg_vpos_http.apagar_simulacion;
  rollback;

  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
  select count(*) into v_n from pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pagos = ' || v_pagos_antes, v_n = v_pagos_antes, to_char(v_n));
  select count(*) into v_n from pago_conciliacion where referencia_externa like 'PROC-Y%' or referencia_externa like '%99999999%';
  verificar('Pruebas deshechas: sin casos de conciliacion de prueba', v_n = 0, to_char(v_n));
  select count(*) into v_n from config_pago_empresa where clave_publica like 'BANCARD-PUB-%';
  verificar('Pruebas deshechas: sin configuraciones de prueba', v_n = 0, to_char(v_n));
end;
/

prompt === Morosos: debe seguir en 65 / 19780000 / 989 ===
select count(*) morosos, sum(deuda_gs) deuda_gs, sum(meses_adeudados) meses
  from v_app_moroso where id_empresa = 1;

