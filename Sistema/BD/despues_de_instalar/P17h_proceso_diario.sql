-- Pruebas del paso 27A (extraidas de 27A_1_proceso_diario_bancard.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


-- ---------------------------------------------------------------------
-- Pruebas (Bancard simulado; todo se deshace): el proceso diario resuelve los pedidos de Bancard vencidos
-- ---------------------------------------------------------------------
declare
  c_clave constant varchar2(40) := 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789T1ab';
  v_id_empresa number;
  v_id_usuario number;
  v_id_prov    number;
  v_cfg        number;
  v_c1         number;
  v_id number; v_pid varchar2(100); v_res varchar2(30); v_msg varchar2(500);
  v_resumen varchar2(2000);
  v_errores varchar2(4000);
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

  function conf(p_id number, p_monto varchar2) return clob is
  begin
    return '{"status":"success","confirmation":{"token":"abc","shop_process_id":' || p_id
        || ',"response":"S","response_details":"Procesado","amount":"' || p_monto
        || '","currency":"PYG","authorization_number":"123456","ticket_number":"123456789012345","response_code":"00","response_description":"Transaccion aprobada"'
        || ',"security_information":{"card_source":"L","risk_index":0}}}';
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_prov from proveedor_pago where codigo = 'BANCARD_VPOS';
  select id_conexion into v_c1 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;
  select count(*) into v_pagos_antes from pago where id_empresa = v_id_empresa;

  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada, url_base,
                                   url_retorno, url_cancelacion, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, 'PRUEBA', 'BANCARD-PUB-PRUEBA', agua_secretos.pkg_secreto.cifrar(c_clave), 'https://bancard.invalid',
            'https://app.invalid/retorno', 'https://app.invalid/cancelado', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_cfg;

  pkg_vpos_http.apagar_simulacion;

  -- Z1: sin pedidos de Bancard no se llama a nadie
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores);
  verificar('Z1 sin pedidos de Bancard el proceso no los toca y no informa errores de Bancard',
            v_resumen like '%bancard_aprobados=0%bancard_pendientes=0%' and nvl(v_errores, ' ') not like '%bancard%', v_resumen);

  -- Z2: pedido vencido que Bancard cobro: el proceso diario lo aprueba
  pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"PROC-Z2"}');
  pkg_vpos_adaptador.iniciar_pago(v_c1, 5000, 'Prueba diaria', v_cfg, v_id, v_pid, v_res, v_msg);
  update pedido_pago set fecha_limite = systimestamp - interval '1' hour where id_pedido = v_id;
  pkg_vpos_http.simular_respuesta(200, conf(v_id, '5000.00'));
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores);
  verificar('Z2 el proceso diario aprueba un pedido vencido que Bancard cobro',
            estado_de(v_id) = 'APROBADO' and v_resumen like '%bancard_aprobados=1%', estado_de(v_id));
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'PROC-Z2' and estado = 'CONFIRMADO';
  verificar('Z2 el pago queda registrado', v_n = 1, to_char(v_n));

  -- Z3: Bancard no responde: el pedido queda abierto y el proceso no falla
  pkg_vpos_http.simular_respuesta(200, '{"status":"success","process_id":"PROC-Z3"}');
  pkg_vpos_adaptador.iniciar_pago(v_c1, 3000, 'Sin respuesta', v_cfg, v_id, v_pid, v_res, v_msg);
  update pedido_pago set fecha_limite = systimestamp - interval '1' hour where id_pedido = v_id;
  pkg_vpos_http.simular_error('sin red');
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores);
  verificar('Z3 sin respuesta de Bancard el pedido sigue EN_PROCESO para la proxima corrida',
            estado_de(v_id) = 'EN_PROCESO' and v_resumen like '%bancard_pendientes=1%', estado_de(v_id));
  verificar('Z3 un pedido pendiente no cuenta como error del proceso', nvl(v_errores, ' ') not like '%bancard%', v_errores);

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

