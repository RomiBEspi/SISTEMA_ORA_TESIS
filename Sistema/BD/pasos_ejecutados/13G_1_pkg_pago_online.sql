-- 13G-1: PKG_PAGO_ONLINE. Pedidos de pago por pasarela, con el SIMULADOR como unico proveedor implementado.
-- No confirma la transaccion: lo hace quien lo llama (el servicio REST de confirmacion, mas adelante).
-- Errores propios: ORA-20130 .. ORA-20133.
--
-- Flujo (el mismo que usara Bancard vPOS):
--   1) crear_pedido: nace el pedido y se "envia" al proveedor (el simulador responde de inmediato) -> EN_PROCESO.
--   2) El proveedor avisa el resultado con una confirmacion. recibir_confirmacion es la unica puerta de entrada:
--        - codigo 00 y pedido EN_PROCESO: registra el pago PASARELA, lo confirma, lo imputa y el pedido queda APROBADO.
--        - otro codigo: el pedido queda RECHAZADO.
--        - es idempotente: repetir la confirmacion no vuelve a cobrar.
--        - un token invalido, un pedido desconocido o un monto distinto no cambian nada y quedan en la traza.
--        - un pago aprobado para un pedido ya cerrado (expirado, cancelado) va a conciliacion manual.
--   3) expirar_pedidos cierra los pedidos que no recibieron respuesta a tiempo.
--   4) cancelar_pedido y revertir_pedido (anula el pago y deshace la imputacion).
-- Toda la actividad queda en evento_pago (traza que no se modifica).
-- Pendiente (guia 1.22 de Bancard): el adaptador BANCARD_VPOS (single_buy, token md5, consulta y rollback)
-- y el calculo del token en el servicio REST: aqui el token llega ya validado en p_token_valido.

create or replace package pkg_pago_online as
  function crear_pedido(
    p_id_conexion  in number,
    p_monto_gs     in number,
    p_descripcion  in varchar2 default null,
    p_id_config    in number   default null) return number;

  procedure recibir_confirmacion(
    p_id_config            in  number,
    p_id_externo           in  varchar2,
    p_codigo_respuesta     in  varchar2,
    p_monto_gs             in  number,
    p_codigo_autorizacion  in  varchar2 default null,
    p_numero_ticket        in  varchar2 default null,
    p_token_valido         in  varchar2 default 'S',
    p_cuerpo               in  clob     default null,
    p_resultado            out varchar2);

  -- Solo simulador: genera la confirmacion que enviaria el proveedor. Resultados: APROBADO,
  -- FONDOS_INSUFICIENTES, TARJETA_INHABILITADA
  procedure simular_respuesta(
    p_id_pedido             in  number,
    p_resultado_simulado    in  varchar2,
    p_resultado_confirmacion out varchar2);

  procedure expirar_pedidos(p_id_empresa in number, p_expirados out number);
  procedure cancelar_pedido(p_id_pedido in number, p_motivo in varchar2);
  procedure revertir_pedido(p_id_pedido in number, p_motivo in varchar2);
end pkg_pago_online;
/

create or replace package body pkg_pago_online as

  procedure registrar_traza(
    p_id_empresa   number,
    p_id_pedido    number,
    p_id_config    number,
    p_direccion    varchar2,
    p_operacion    varchar2,
    p_token_valido varchar2,
    p_cuerpo       clob,
    p_resultado    varchar2,
    p_detalle      varchar2)
  is
  begin
    insert into evento_pago (id_empresa, id_pedido, id_config, direccion, operacion, token_valido,
                             cuerpo, resultado, detalle)
    values (p_id_empresa, p_id_pedido, p_id_config, p_direccion, p_operacion, p_token_valido,
            p_cuerpo, p_resultado, substr(p_detalle, 1, 500));
  end;

  -- Pago aprobado que no se puede asociar a un pedido abierto: queda para que lo resuelva el administrador
  procedure enviar_a_conciliacion(
    p_id_empresa   number,
    p_id_externo   varchar2,
    p_monto_gs     number,
    p_detalle      varchar2)
  is
    v_existentes number;
  begin
    select count(*) into v_existentes from pago_conciliacion
     where id_empresa = p_id_empresa and referencia_externa = p_id_externo;
    if v_existentes = 0 then
      insert into pago_conciliacion (id_empresa, referencia_externa, monto_gs, motivo, detalle)
      values (p_id_empresa, p_id_externo, p_monto_gs, 'PAGO_NO_INICIADO', substr(p_detalle, 1, 1000));
    end if;
  end;

  function crear_pedido(
    p_id_conexion  in number,
    p_monto_gs     in number,
    p_descripcion  in varchar2 default null,
    p_id_config    in number   default null) return number
  is
    v_id_empresa      number;
    v_id_config       number := p_id_config;
    v_codigo_proveedor proveedor_pago.codigo%type;
    v_id_usuario      number;
    v_id_pedido       number;
  begin
    begin
      select id_empresa into v_id_empresa from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20133, 'La conexion no existe');
    end;
    if p_monto_gs is null or p_monto_gs <= 0 or p_monto_gs <> trunc(p_monto_gs) then
      raise_application_error(-20133, 'El monto del pedido debe ser un entero mayor que cero (guaranies)');
    end if;

    -- Sin configuracion indicada: la principal activa de la prestadora
    if v_id_config is null then
      begin
        select id_config into v_id_config
          from config_pago_empresa
         where id_empresa = v_id_empresa and estado = 'ACTIVA' and es_principal = 'S';
      exception
        when no_data_found then
          raise_application_error(-20130, 'La prestadora no tiene una configuracion de pago principal activa');
      end;
    end if;

    begin
      select p.codigo into v_codigo_proveedor
        from config_pago_empresa c join proveedor_pago p on p.id_proveedor = c.id_proveedor
       where c.id_config = v_id_config and c.id_empresa = v_id_empresa;
    exception
      when no_data_found then
        raise_application_error(-20130, 'La configuracion de pago no existe en esa prestadora');
    end;
    if v_codigo_proveedor <> 'SIMULADOR' then
      raise_application_error(-20131, 'El adaptador del proveedor ' || v_codigo_proveedor || ' todavia no esta implementado');
    end if;

    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);
    insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, descripcion)
    values (v_id_empresa, p_id_conexion, v_id_config, v_id_usuario, p_monto_gs, substr(p_descripcion, 1, 100))
    returning id_pedido into v_id_pedido;

    -- El simulador "acepta" el pedido de inmediato y devuelve su identificador
    update pedido_pago set estado = 'EN_PROCESO', id_externo = 'SIM-' || v_id_pedido where id_pedido = v_id_pedido;
    registrar_traza(v_id_empresa, v_id_pedido, v_id_config, 'SALIENTE', 'single_buy', null, null, 'OK',
                    'Pedido enviado al simulador con id externo SIM-' || v_id_pedido);
    return v_id_pedido;
  end crear_pedido;

  procedure recibir_confirmacion(
    p_id_config            in  number,
    p_id_externo           in  varchar2,
    p_codigo_respuesta     in  varchar2,
    p_monto_gs             in  number,
    p_codigo_autorizacion  in  varchar2 default null,
    p_numero_ticket        in  varchar2 default null,
    p_token_valido         in  varchar2 default 'S',
    p_cuerpo               in  clob     default null,
    p_resultado            out varchar2)
  is
    v_id_empresa    number;
    v_id_pedido     number;
    v_id_conexion   number;
    v_monto_pedido  number;
    v_estado_pedido pedido_pago.estado%type;
    v_id_pago       number;
    v_aplicado_gs   number;
    v_saldo_a_favor_gs number;
  begin
    begin
      select id_empresa into v_id_empresa from config_pago_empresa where id_config = p_id_config;
    exception
      when no_data_found then
        raise_application_error(-20130, 'La configuracion de pago no existe');
    end;

    if nvl(p_token_valido, 'N') <> 'S' then
      registrar_traza(v_id_empresa, null, p_id_config, 'ENTRANTE', 'confirmacion', 'N', p_cuerpo, 'IGNORADO',
                      'Token invalido: no se cambia nada (id externo ' || p_id_externo || ')');
      p_resultado := 'IGNORADO';
      return;
    end if;

    begin
      select id_pedido, id_conexion, monto_gs, estado
        into v_id_pedido, v_id_conexion, v_monto_pedido, v_estado_pedido
        from pedido_pago
       where id_config = p_id_config and id_externo = p_id_externo
         for update;
    exception
      when no_data_found then
        if p_codigo_respuesta = '00' then
          enviar_a_conciliacion(v_id_empresa, p_id_externo, p_monto_gs, 'Pago aprobado de un pedido que no existe en el sistema');
          registrar_traza(v_id_empresa, null, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'ERROR',
                          'Pedido desconocido con pago aprobado: enviado a conciliacion (' || p_id_externo || ')');
          p_resultado := 'CONCILIAR';
        else
          registrar_traza(v_id_empresa, null, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'IGNORADO',
                          'Pedido desconocido sin pago aprobado (' || p_id_externo || ')');
          p_resultado := 'IGNORADO';
        end if;
        return;
    end;

    if v_monto_pedido <> p_monto_gs then
      registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'ERROR',
                      'El monto confirmado (' || p_monto_gs || ') no coincide con el del pedido (' || v_monto_pedido || ')');
      p_resultado := 'IGNORADO';
      return;
    end if;

    if v_estado_pedido in ('APROBADO', 'RECHAZADO', 'REVERTIDO') then
      registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'IGNORADO',
                      'Confirmacion repetida: el pedido ya esta ' || v_estado_pedido);
      p_resultado := 'YA_PROCESADO';
      return;
    end if;

    if v_estado_pedido <> 'EN_PROCESO' then
      -- Cerrado antes de que llegara la respuesta (expirado, cancelado, fallido)
      if p_codigo_respuesta = '00' then
        enviar_a_conciliacion(v_id_empresa, p_id_externo, p_monto_gs,
                              'Pago aprobado de un pedido ya cerrado (' || v_estado_pedido || '): requiere devolucion o conciliacion');
        registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'ERROR',
                        'Pago aprobado de un pedido ' || v_estado_pedido || ': enviado a conciliacion');
        p_resultado := 'CONCILIAR';
      else
        registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'IGNORADO',
                        'Rechazo de un pedido ya cerrado (' || v_estado_pedido || ')');
        p_resultado := 'IGNORADO';
      end if;
      return;
    end if;

    if p_codigo_respuesta = '00' then
      v_id_pago := pkg_pagos.registrar_pago(v_id_conexion, v_monto_pedido, 'PASARELA', p_id_externo,
                                            'Pago online - pedido ' || v_id_pedido);
      pkg_pagos.confirmar_pago(v_id_pago);
      pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);
      update pedido_pago
         set estado = 'APROBADO', id_pago = v_id_pago, fecha_respuesta = systimestamp,
             codigo_respuesta = p_codigo_respuesta, codigo_autorizacion = p_codigo_autorizacion,
             numero_ticket = p_numero_ticket, descripcion_respuesta = 'Transaccion aprobada'
       where id_pedido = v_id_pedido;
      registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'OK',
                      'Pedido aprobado: pago ' || v_id_pago || ', aplicado ' || v_aplicado_gs || ' y saldo a favor ' || v_saldo_a_favor_gs);
      p_resultado := 'APROBADO';
    else
      update pedido_pago
         set estado = 'RECHAZADO', fecha_respuesta = systimestamp, codigo_respuesta = p_codigo_respuesta,
             descripcion_respuesta = case p_codigo_respuesta
                                       when '05' then 'Tarjeta inhabilitada'
                                       when '12' then 'Transaccion invalida'
                                       when '15' then 'Tarjeta invalida'
                                       when '51' then 'Fondos insuficientes'
                                       else 'Transaccion rechazada' end
       where id_pedido = v_id_pedido;
      registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'OK',
                      'Pedido rechazado con codigo ' || p_codigo_respuesta);
      p_resultado := 'RECHAZADO';
    end if;
  end recibir_confirmacion;

  procedure simular_respuesta(
    p_id_pedido              in  number,
    p_resultado_simulado     in  varchar2,
    p_resultado_confirmacion out varchar2)
  is
    v_id_config       number;
    v_id_externo      pedido_pago.id_externo%type;
    v_monto_gs        number;
    v_codigo_proveedor proveedor_pago.codigo%type;
    v_codigo_respuesta varchar2(2);
  begin
    begin
      select pe.id_config, pe.id_externo, pe.monto_gs, pr.codigo
        into v_id_config, v_id_externo, v_monto_gs, v_codigo_proveedor
        from pedido_pago pe
        join config_pago_empresa c on c.id_config = pe.id_config
        join proveedor_pago pr on pr.id_proveedor = c.id_proveedor
       where pe.id_pedido = p_id_pedido;
    exception
      when no_data_found then
        raise_application_error(-20132, 'El pedido no existe');
    end;
    if v_codigo_proveedor <> 'SIMULADOR' then
      raise_application_error(-20131, 'Solo se simula la respuesta de pedidos del simulador');
    end if;

    v_codigo_respuesta := case p_resultado_simulado
                            when 'APROBADO'              then '00'
                            when 'FONDOS_INSUFICIENTES'  then '51'
                            when 'TARJETA_INHABILITADA'  then '05'
                            else null end;
    if v_codigo_respuesta is null then
      raise_application_error(-20133, 'Resultado simulado invalido: use APROBADO, FONDOS_INSUFICIENTES o TARJETA_INHABILITADA');
    end if;

    recibir_confirmacion(v_id_config, v_id_externo, v_codigo_respuesta, v_monto_gs,
                         case when v_codigo_respuesta = '00' then 'AUT' || p_id_pedido end,
                         case when v_codigo_respuesta = '00' then 'TK' || p_id_pedido end,
                         'S', null, p_resultado_confirmacion);
  end simular_respuesta;

  procedure expirar_pedidos(p_id_empresa in number, p_expirados out number) is
  begin
    p_expirados := 0;
    for r_pedido in (
      select id_pedido, id_config from pedido_pago
       where id_empresa = p_id_empresa and estado = 'EN_PROCESO'
         and fecha_limite < cast(systimestamp as timestamp))
    loop
      update pedido_pago
         set estado = 'EXPIRADO', fecha_respuesta = systimestamp,
             motivo_cierre = 'Sin respuesta del proveedor dentro del plazo'
       where id_pedido = r_pedido.id_pedido;
      registrar_traza(p_id_empresa, r_pedido.id_pedido, r_pedido.id_config, 'SALIENTE', 'expirar', null, null, 'OK',
                      'Pedido expirado por falta de respuesta');
      p_expirados := p_expirados + 1;
    end loop;
  end expirar_pedidos;

  procedure cancelar_pedido(p_id_pedido in number, p_motivo in varchar2) is
    v_id_empresa  number;
    v_id_config   number;
    v_estado      pedido_pago.estado%type;
  begin
    if trim(p_motivo) is null then
      raise_application_error(-20132, 'Cancelar un pedido requiere un motivo');
    end if;
    begin
      select id_empresa, id_config, estado into v_id_empresa, v_id_config, v_estado
        from pedido_pago where id_pedido = p_id_pedido for update;
    exception
      when no_data_found then
        raise_application_error(-20132, 'El pedido no existe');
    end;
    if v_estado not in ('CREADO', 'EN_PROCESO') then
      raise_application_error(-20132, 'Solo se cancela un pedido abierto (estado actual: ' || v_estado || ')');
    end if;
    update pedido_pago set estado = 'CANCELADO', fecha_respuesta = systimestamp, motivo_cierre = p_motivo
     where id_pedido = p_id_pedido;
    registrar_traza(v_id_empresa, p_id_pedido, v_id_config, 'SALIENTE', 'cancelar', null, null, 'OK', p_motivo);
  end cancelar_pedido;

  procedure revertir_pedido(p_id_pedido in number, p_motivo in varchar2) is
    v_id_empresa  number;
    v_id_config   number;
    v_estado      pedido_pago.estado%type;
    v_id_pago     number;
  begin
    if trim(p_motivo) is null then
      raise_application_error(-20132, 'Revertir un pedido requiere un motivo');
    end if;
    begin
      select id_empresa, id_config, estado, id_pago into v_id_empresa, v_id_config, v_estado, v_id_pago
        from pedido_pago where id_pedido = p_id_pedido for update;
    exception
      when no_data_found then
        raise_application_error(-20132, 'El pedido no existe');
    end;
    if v_estado <> 'APROBADO' then
      raise_application_error(-20132, 'Solo se revierte un pedido aprobado (estado actual: ' || v_estado || ')');
    end if;
    pkg_pagos.anular_pago(v_id_pago, p_motivo);
    update pedido_pago set estado = 'REVERTIDO', motivo_cierre = p_motivo where id_pedido = p_id_pedido;
    registrar_traza(v_id_empresa, p_id_pedido, v_id_config, 'SALIENTE', 'rollback', null, null, 'OK', p_motivo);
  end revertir_pedido;

end pkg_pago_online;
/

show errors package pkg_pago_online
show errors package body pkg_pago_online

begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
