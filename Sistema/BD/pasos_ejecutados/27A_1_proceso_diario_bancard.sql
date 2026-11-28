-- 27A_1: PKG_PROCESO_DIARIO con el paso 2 ampliado: primero se resuelven los pedidos de Bancard vencidos
-- (pkg_vpos_adaptador.resolver_pendientes: get_confirmation, rollback de seguridad y recien entonces expirar) y despues se
-- vencen los del simulador y los pedidos sin enviar (pkg_pago_online.expirar_pedidos). Cada parte corre aislada.
-- El resto del proceso es identico al 13I_1. Ejecutar como AGUATERA.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

-- 13I-1: PKG_PROCESO_DIARIO. Une los procesos de negocio en una sola corrida diaria por prestadora.
-- ejecutar_empresa no confirma la transaccion (lo hace el llamador); ejecutar_todas confirma por prestadora.
-- Error propio: ORA-20140 (la corrida termino con pasos fallidos; el mensaje los lista).
--
-- Orden de los pasos (cada uno corre aislado: si uno falla se deshace solo ese paso y siguen los demas):
--    1 emision        emite el periodo anterior (repetible: omite lo ya emitido; toma las conexiones nuevas)
--    2 pedidos        resuelve los pedidos de Bancard vencidos (consulta antes de cerrar) y vence los del simulador
--    3 planes         planes vigentes con una cuota vencida -> INCUMPLIDO; entregas sin pagar -> ANULADO
--    4 mora           comprobantes vencidos -> VENCIDO, evento MORA y conexion EN_MORA
--    5 avisos         aviso previo de corte (DIAS_MORA_CORTE dias de mora)
--    6 regularizacion conexiones sin deuda vuelven a ACTIVO y cierran su intimacion
--    7 cortes         programa los cortes con intimacion notificada y plazo vencido
--    8 reactivaciones programa la reactivacion de las conexiones cortadas que ya no deben
--    9 eventos        cierra los eventos cuya orden confirmo el nodo
--   10 ordenes        vence las ordenes que el nodo no confirmo a tiempo
--   11 notificaciones arma las notificaciones de lo ocurrido en los ultimos DIAS_NOTIFICACION dias
--   12 reintentos     vuelve a encolar los envios fallidos (hasta INTENTOS_ENVIO)
-- La intimacion previa al corte NO se emite sola: la firma y la envia el administrador (telegrama colacionado).

create or replace package pkg_proceso_diario as
  DIAS_NOTIFICACION  constant number := 3;
  INTENTOS_ENVIO     constant number := 3;

  procedure ejecutar_empresa(
    p_id_empresa in  number,
    p_resumen    out varchar2,
    p_errores    out varchar2);

  -- Para el job: recorre las prestadoras activas (menos la del sistema) y confirma cada una
  procedure ejecutar_todas;
end pkg_proceso_diario;
/

create or replace package body pkg_proceso_diario as

  procedure ejecutar_empresa(
    p_id_empresa in  number,
    p_resumen    out varchar2,
    p_errores    out varchar2)
  is
    v_periodo_anterior     date := add_months(trunc(sysdate, 'MM'), -1);
    v_emitidos             number;
    v_omitidos             number;
    v_errores_emision      number;
    v_detalle_emision      varchar2(4000);
    v_expirados            number;
    v_bn_aprobados         number;
    v_bn_cerrados          number;
    v_bn_conciliar         number;
    v_bn_pendientes        number;
    v_incumplidos          number;
    v_anulados             number;
    v_comprobantes_vencidos number;
    v_eventos_mora         number;
    v_conexiones_en_mora   number;
    v_avisos               number;
    v_normalizadas         number;
    v_intimaciones_cerradas number;
    v_cortes               number;
    v_errores_cortes       number;
    v_reactivaciones       number;
    v_errores_reactivaciones number;
    v_completados          number;
    v_ordenes_expiradas    number;
    v_notificaciones       number;
    v_reencolados          number;
    v_texto_errores        varchar2(4000);

    procedure anotar_error(p_paso varchar2, p_mensaje varchar2) is
    begin
      v_texto_errores := substr(v_texto_errores || p_paso || ': ' || p_mensaje || chr(10), 1, 4000);
    end;
  begin
    -- 1 emision del periodo anterior
    begin
      savepoint antes_del_paso;
      pkg_facturacion.emitir_periodo(p_id_empresa, v_periodo_anterior, null,
                                     v_emitidos, v_omitidos, v_errores_emision, v_detalle_emision);
      if v_errores_emision > 0 then
        anotar_error('emision', v_errores_emision || ' conexiones con error: ' || substr(v_detalle_emision, 1, 500));
      end if;
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('emision', sqlerrm);
    end;

    -- 2a pedidos de Bancard vencidos: se consulta a Bancard antes de cerrar nada
    begin
      savepoint antes_del_paso;
      pkg_vpos_adaptador.resolver_pendientes(p_id_empresa, v_bn_aprobados, v_bn_cerrados, v_bn_conciliar, v_bn_pendientes);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('bancard', sqlerrm);
    end;

    -- 2b pedidos del simulador vencidos y pedidos que nunca se enviaron
    begin
      savepoint antes_del_paso;
      pkg_pago_online.expirar_pedidos(p_id_empresa, v_expirados);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('pedidos', sqlerrm);
    end;

    -- 3 planes de pago incumplidos o sin entrega
    begin
      savepoint antes_del_paso;
      pkg_plan_pago.verificar_incumplimientos(p_id_empresa, v_incumplidos, v_anulados);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('planes', sqlerrm);
    end;

    -- 4 mora
    begin
      savepoint antes_del_paso;
      pkg_mora.actualizar_mora(p_id_empresa, v_comprobantes_vencidos, v_eventos_mora, v_conexiones_en_mora);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('mora', sqlerrm);
    end;

    -- 5 aviso previo de corte
    begin
      savepoint antes_del_paso;
      pkg_mora.generar_avisos_corte(p_id_empresa, v_avisos);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('avisos', sqlerrm);
    end;

    -- 6 conexiones que regularizaron su deuda
    begin
      savepoint antes_del_paso;
      pkg_mora.regularizar_conexiones(p_id_empresa, v_normalizadas, v_intimaciones_cerradas);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('regularizacion', sqlerrm);
    end;

    -- 7 cortes
    begin
      savepoint antes_del_paso;
      pkg_corte.programar_cortes(p_id_empresa, v_cortes, v_errores_cortes);
      if v_errores_cortes > 0 then
        anotar_error('cortes', v_errores_cortes || ' conexiones no se pudieron programar');
      end if;
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('cortes', sqlerrm);
    end;

    -- 8 reactivaciones
    begin
      savepoint antes_del_paso;
      pkg_corte.programar_reactivaciones(p_id_empresa, v_reactivaciones, v_errores_reactivaciones);
      if v_errores_reactivaciones > 0 then
        anotar_error('reactivaciones', v_errores_reactivaciones || ' conexiones no se pudieron programar');
      end if;
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('reactivaciones', sqlerrm);
    end;

    -- 9 eventos confirmados por el nodo
    begin
      savepoint antes_del_paso;
      pkg_corte.completar_eventos(p_id_empresa, v_completados);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('eventos', sqlerrm);
    end;

    -- 10 ordenes que el nodo no confirmo
    begin
      savepoint antes_del_paso;
      pkg_corte.expirar_ordenes(p_id_empresa, v_ordenes_expiradas);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('ordenes', sqlerrm);
    end;

    -- 11 notificaciones
    begin
      savepoint antes_del_paso;
      pkg_notificacion.generar_pendientes(p_id_empresa, DIAS_NOTIFICACION, v_notificaciones);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('notificaciones', sqlerrm);
    end;

    -- 12 reintentos de envio
    begin
      savepoint antes_del_paso;
      pkg_notificacion.reintentar_fallidos(p_id_empresa, INTENTOS_ENVIO, v_reencolados);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('reintentos', sqlerrm);
    end;

    p_resumen := 'emitidos=' || nvl(v_emitidos, 0) || ', omitidos=' || nvl(v_omitidos, 0)
              || ', pedidos_expirados=' || nvl(v_expirados, 0)
              || ', bancard_aprobados=' || nvl(v_bn_aprobados, 0) || ', bancard_cerrados=' || nvl(v_bn_cerrados, 0)
              || ', bancard_conciliar=' || nvl(v_bn_conciliar, 0) || ', bancard_pendientes=' || nvl(v_bn_pendientes, 0)
              || ', planes_incumplidos=' || nvl(v_incumplidos, 0) || ', planes_anulados=' || nvl(v_anulados, 0)
              || ', eventos_mora=' || nvl(v_eventos_mora, 0) || ', avisos_corte=' || nvl(v_avisos, 0)
              || ', normalizadas=' || nvl(v_normalizadas, 0)
              || ', cortes=' || nvl(v_cortes, 0) || ', reactivaciones=' || nvl(v_reactivaciones, 0)
              || ', eventos_completados=' || nvl(v_completados, 0) || ', ordenes_expiradas=' || nvl(v_ordenes_expiradas, 0)
              || ', notificaciones=' || nvl(v_notificaciones, 0) || ', envios_reencolados=' || nvl(v_reencolados, 0);
    p_errores := v_texto_errores;
  end ejecutar_empresa;

  procedure ejecutar_todas is
    v_resumen          varchar2(2000);
    v_errores          varchar2(4000);
    v_errores_totales  varchar2(4000);
  begin
    for r_empresa in (select id_empresa, nombre from empresa where estado = 'ACTIVA' and es_sistema = 'N' order by id_empresa) loop
      ejecutar_empresa(r_empresa.id_empresa, v_resumen, v_errores);
      commit;
      dbms_output.put_line(r_empresa.nombre || ': ' || v_resumen);
      if v_errores is not null then
        v_errores_totales := substr(v_errores_totales || r_empresa.nombre || ' -> ' || v_errores, 1, 3900);
      end if;
    end loop;

    -- Lo que se pudo hacer ya esta confirmado; el error hace visible la falla en el historial del job
    if v_errores_totales is not null then
      raise_application_error(-20140, 'La corrida diaria termino con pasos fallidos: ' || v_errores_totales);
    end if;
  end ejecutar_todas;

end pkg_proceso_diario;
/

show errors package pkg_proceso_diario
show errors package body pkg_proceso_diario

begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/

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
