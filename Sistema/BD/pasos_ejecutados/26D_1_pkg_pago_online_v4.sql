-- 26D_1: PKG_PAGO_ONLINE v4: lo que necesita el adaptador para cerrar pedidos con Bancard (parte 2 del adaptador).
-- Cambios sobre la v3 (25B_1):
--   - expirar_pedido(id, motivo): pasa un pedido EN_PROCESO a EXPIRADO, de cualquier proveedor. El adaptador lo usa solo despues
--     de preguntarle a Bancard (get_confirmation y rollback) y comprobar que no hay cobro.
--   - conciliar_pago_externo(id, detalle): deja en pago_conciliacion un cobro de Bancard que no se pudo asociar a un pago.
--   - revertir_pedido(id, motivo, tipo_reversa): ahora guarda como se revirtio (ROLLBACK, ANULACION o CONTRACARGO).
-- Incluye las pruebas de la v2 y v3 (17 de 17 y 12 de 12) y las nuevas (R1 a R4). Todo se deshace con rollback.
-- Errores propios: ORA-20130 .. ORA-20135. Ejecutar como AGUATERA.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_pago_online as
  function crear_pedido(
    p_id_conexion  in number,
    p_monto_gs     in number,
    p_descripcion  in varchar2 default null,
    p_id_config    in number   default null) return number;

  -- Confirmacion del proveedor (single_buy_confirm de Bancard). p_shop_process_id es el id_pedido.
  -- p_token_valido lo calcula quien recibe la peticion (servicio REST). Resultados: APROBADO, RECHAZADO, EN_PROCESO,
  -- YA_PROCESADO, CONCILIAR, IGNORADO
  procedure recibir_confirmacion(
    p_id_config             in  number,
    p_shop_process_id       in  number,
    p_response              in  varchar2,
    p_codigo_respuesta      in  varchar2,
    p_monto_gs              in  number,
    p_moneda                in  varchar2 default 'PYG',
    p_codigo_autorizacion   in  varchar2 default null,
    p_numero_ticket         in  varchar2 default null,
    p_descripcion_respuesta in  varchar2 default null,
    p_tipo_medio            in  varchar2 default null,
    p_origen_tarjeta        in  varchar2 default null,
    p_indice_riesgo         in  number   default null,
    p_token_valido          in  varchar2 default 'S',
    p_cuerpo                in  clob     default null,
    p_resultado             out varchar2);

  -- Solo simulador: genera la confirmacion que enviaria el proveedor. Resultados: APROBADO,
  -- FONDOS_INSUFICIENTES, TARJETA_INHABILITADA
  procedure simular_respuesta(
    p_id_pedido             in  number,
    p_resultado_simulado    in  varchar2,
    p_resultado_confirmacion out varchar2);

  -- Traza de lo enviado y recibido (tabla evento_pago, que no se modifica)
  procedure registrar_traza(
    p_id_empresa   number,
    p_id_pedido    number,
    p_id_config    number,
    p_direccion    varchar2,
    p_operacion    varchar2,
    p_token_valido varchar2,
    p_cuerpo       clob,
    p_resultado    varchar2,
    p_detalle      varchar2);

  -- Para el adaptador: un pedido CREADO pasa a EN_PROCESO con el identificador del proceso (process_id) del proveedor
  procedure marcar_en_proceso(p_id_pedido in number, p_id_externo in varchar2);
  -- Para el adaptador: un pedido CREADO que no pudo enviarse al proveedor pasa a FALLIDO
  procedure marcar_fallido(p_id_pedido in number, p_motivo in varchar2);

  procedure expirar_pedidos(p_id_empresa in number, p_expirados out number);
  procedure cancelar_pedido(p_id_pedido in number, p_motivo in varchar2);
  -- Un pedido APROBADO pasa a REVERTIDO y anula su pago. p_tipo_reversa: ROLLBACK, ANULACION, CONTRACARGO o nulo
  procedure revertir_pedido(p_id_pedido in number, p_motivo in varchar2, p_tipo_reversa in varchar2 default null);

  -- Un pedido EN_PROCESO pasa a EXPIRADO (cualquier proveedor). Antes hay que haber consultado al proveedor
  procedure expirar_pedido(p_id_pedido in number, p_motivo in varchar2);

  -- Cobro del proveedor sin pago asociado: queda en pago_conciliacion para el administrador (sin duplicar)
  procedure conciliar_pago_externo(p_id_pedido in number, p_detalle in varchar2);
end pkg_pago_online;
/

create or replace package body pkg_pago_online as

  c_max_rechazos_dia constant number := 3;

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
    p_referencia   varchar2,
    p_monto_gs     number,
    p_detalle      varchar2)
  is
    v_existentes number;
    v_monto      number := greatest(nvl(round(p_monto_gs), 1), 1);
  begin
    select count(*) into v_existentes from pago_conciliacion
     where id_empresa = p_id_empresa and referencia_externa = p_referencia;
    if v_existentes = 0 then
      insert into pago_conciliacion (id_empresa, referencia_externa, monto_gs, motivo, detalle)
      values (p_id_empresa, p_referencia, v_monto, 'PAGO_NO_INICIADO', substr(p_detalle, 1, 1000));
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
    v_cantidad        number;
  begin
    -- Se bloquea la conexion para que dos pedidos simultaneos no pasen el control de pedido abierto
    begin
      select id_empresa into v_id_empresa from conexion where id_conexion = p_id_conexion for update;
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
    -- Un solo pedido abierto por conexion: evita el doble cobro por doble clic o dos pestanas
    select count(*) into v_cantidad from pedido_pago
     where id_conexion = p_id_conexion and estado in ('CREADO', 'EN_PROCESO');
    if v_cantidad > 0 then
      raise_application_error(-20134, 'La conexion ya tiene un pedido de pago en curso: espere su resultado o cancelelo');
    end if;

    -- Limite de rechazos en 24 horas: Bancard bloquea 30 dias la tarjeta con 7 rechazos en un dia
    select count(*) into v_cantidad from pedido_pago
     where id_conexion = p_id_conexion and estado = 'RECHAZADO'
       and fecha_respuesta > cast(systimestamp as timestamp) - numtodsinterval(1, 'DAY');
    if v_cantidad >= c_max_rechazos_dia then
      raise_application_error(-20135, 'La conexion tiene ' || v_cantidad || ' pagos rechazados en las ultimas 24 horas: intente mas tarde o pague en la oficina');
    end if;

    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);
    insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, descripcion)
    values (v_id_empresa, p_id_conexion, v_id_config, v_id_usuario, p_monto_gs, substr(p_descripcion, 1, 100))
    returning id_pedido into v_id_pedido;

    if v_codigo_proveedor = 'SIMULADOR' then
      -- El simulador "acepta" el pedido de inmediato y devuelve su identificador
      update pedido_pago set estado = 'EN_PROCESO', id_externo = 'SIM-' || v_id_pedido where id_pedido = v_id_pedido;
      registrar_traza(v_id_empresa, v_id_pedido, v_id_config, 'SALIENTE', 'single_buy', null, null, 'OK',
                      'Pedido enviado al simulador con id externo SIM-' || v_id_pedido);
    end if;
    -- Con otro proveedor el pedido queda CREADO: lo envia el adaptador del proveedor
    return v_id_pedido;
  end crear_pedido;

  procedure recibir_confirmacion(
    p_id_config             in  number,
    p_shop_process_id       in  number,
    p_response              in  varchar2,
    p_codigo_respuesta      in  varchar2,
    p_monto_gs              in  number,
    p_moneda                in  varchar2 default 'PYG',
    p_codigo_autorizacion   in  varchar2 default null,
    p_numero_ticket         in  varchar2 default null,
    p_descripcion_respuesta in  varchar2 default null,
    p_tipo_medio            in  varchar2 default null,
    p_origen_tarjeta        in  varchar2 default null,
    p_indice_riesgo         in  number   default null,
    p_token_valido          in  varchar2 default 'S',
    p_cuerpo                in  clob     default null,
    p_resultado             out varchar2)
  is
    v_id_empresa    number;
    v_id_pedido     number;
    v_id_conexion   number;
    v_monto_pedido  number;
    v_estado_pedido pedido_pago.estado%type;
    v_id_externo    pedido_pago.id_externo%type;
    v_id_pago       number;
    v_aplicado_gs   number;
    v_saldo_a_favor_gs number;
    v_resp          varchar2(1)  := upper(nvl(trim(p_response), 'N'));
    v_codigo        varchar2(10) := case when trim(p_codigo_respuesta) = '0' then '00' else upper(trim(p_codigo_respuesta)) end;
    v_pagado        boolean      := (v_resp = 'S' and v_codigo = '00');
    v_referencia    varchar2(100) := 'SHOP-' || p_shop_process_id;
    v_descripcion   varchar2(200);
  begin
    begin
      select id_empresa into v_id_empresa from config_pago_empresa where id_config = p_id_config;
    exception
      when no_data_found then
        raise_application_error(-20130, 'La configuracion de pago no existe');
    end;

    if nvl(p_token_valido, 'N') <> 'S' then
      registrar_traza(v_id_empresa, null, p_id_config, 'ENTRANTE', 'confirmacion', 'N', p_cuerpo, 'IGNORADO',
                      'Token invalido: no se cambia nada (shop_process_id ' || p_shop_process_id || ')');
      p_resultado := 'IGNORADO';
      return;
    end if;

    -- El pago solo existe si response = S y codigo = 00. Cualquier mezcla rara no cambia nada
    if (v_resp = 'S' and v_codigo <> '00') or (v_resp <> 'S' and v_codigo = '00') then
      registrar_traza(v_id_empresa, null, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'ERROR',
                      'Confirmacion incoherente (response=' || v_resp || ', codigo=' || v_codigo || '): no se cambia nada (pedido ' || p_shop_process_id || ')');
      p_resultado := 'IGNORADO';
      return;
    end if;

    begin
      select id_pedido, id_conexion, monto_gs, estado, id_externo
        into v_id_pedido, v_id_conexion, v_monto_pedido, v_estado_pedido, v_id_externo
        from pedido_pago
       where id_config = p_id_config and id_pedido = p_shop_process_id
         for update;
    exception
      when no_data_found then
        if v_pagado then
          enviar_a_conciliacion(v_id_empresa, v_referencia, p_monto_gs, 'Pago aprobado de un pedido que no existe en el sistema (shop_process_id ' || p_shop_process_id || ')');
          registrar_traza(v_id_empresa, null, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'ERROR',
                          'Pedido desconocido con pago aprobado: enviado a conciliacion (' || v_referencia || ')');
          p_resultado := 'CONCILIAR';
        else
          registrar_traza(v_id_empresa, null, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'IGNORADO',
                          'Pedido desconocido sin pago aprobado (' || v_referencia || ')');
          p_resultado := 'IGNORADO';
        end if;
        return;
    end;

    v_referencia := nvl(v_id_externo, v_referencia);

    -- Repetida: un pedido ya aprobado o revertido, o ya rechazado y que vuelve a llegar rechazado.
    -- Un pago aprobado sobre un pedido ya rechazado NO es repeticion: es un cobro real y se concilia mas abajo.
    if v_estado_pedido in ('APROBADO', 'REVERTIDO') or (v_estado_pedido = 'RECHAZADO' and not v_pagado) then
      registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'IGNORADO',
                      'Confirmacion repetida: el pedido ya esta ' || v_estado_pedido);
      p_resultado := 'YA_PROCESADO';
      return;
    end if;

    -- Monto o moneda distintos a los del pedido: si hubo pago, hay un cobro real que no coincide y se concilia
    if nvl(p_monto_gs, -1) <> v_monto_pedido or upper(nvl(p_moneda, 'PYG')) <> 'PYG' then
      if v_pagado then
        enviar_a_conciliacion(v_id_empresa, v_referencia, p_monto_gs,
                              'Pago aprobado por ' || p_monto_gs || ' ' || p_moneda || ' y el pedido ' || v_id_pedido || ' es de ' || v_monto_pedido || ' PYG');
        registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'ERROR',
                        'Monto o moneda distintos (' || p_monto_gs || ' ' || p_moneda || ' contra ' || v_monto_pedido || ' PYG): enviado a conciliacion');
        p_resultado := 'CONCILIAR';
      else
        registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'ERROR',
                        'Monto o moneda distintos en una confirmacion sin pago: no se cambia nada');
        p_resultado := 'IGNORADO';
      end if;
      return;
    end if;

    if v_estado_pedido <> 'EN_PROCESO' then
      -- Cerrado antes de que llegara la respuesta (expirado, cancelado, fallido)
      if v_pagado then
        enviar_a_conciliacion(v_id_empresa, v_referencia, p_monto_gs,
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

    if v_pagado then
      v_id_pago := pkg_pagos.registrar_pago(v_id_conexion, v_monto_pedido, 'PASARELA', v_referencia,
                                            'Pago online - pedido ' || v_id_pedido);
      pkg_pagos.confirmar_pago(v_id_pago);
      pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);
      update pedido_pago
         set estado = 'APROBADO', id_pago = v_id_pago, fecha_respuesta = systimestamp,
             codigo_respuesta = v_codigo, codigo_autorizacion = substr(p_codigo_autorizacion, 1, 30),
             numero_ticket = substr(p_numero_ticket, 1, 30),
             descripcion_respuesta = substr(nvl(p_descripcion_respuesta, 'Transaccion aprobada'), 1, 200),
             tipo_medio = substr(p_tipo_medio, 1, 20),
             origen_tarjeta = case when upper(p_origen_tarjeta) in ('L', 'I') then upper(p_origen_tarjeta) end,
             indice_riesgo = case when p_indice_riesgo between 0 and 9 then p_indice_riesgo end
       where id_pedido = v_id_pedido;
      registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'OK',
                      'Pedido aprobado: pago ' || v_id_pago || ', aplicado ' || v_aplicado_gs || ' y saldo a favor ' || v_saldo_a_favor_gs);
      p_resultado := 'APROBADO';
    elsif v_codigo = '09' then
      -- Solicitud en proceso: todavia no hay resultado. Se espera otra confirmacion o la consulta
      registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'OK',
                      'Solicitud en proceso (codigo 09): el pedido sigue EN_PROCESO');
      p_resultado := 'EN_PROCESO';
    else
      v_descripcion := substr(nvl(p_descripcion_respuesta,
                                  case v_codigo
                                    when '05' then 'Tarjeta inhabilitada'
                                    when '12' then 'Transaccion invalida'
                                    when '15' then 'Tarjeta invalida'
                                    when '51' then 'Fondos insuficientes'
                                    else 'Transaccion rechazada' end), 1, 200);
      update pedido_pago
         set estado = 'RECHAZADO', fecha_respuesta = systimestamp, codigo_respuesta = v_codigo,
             descripcion_respuesta = v_descripcion,
             tipo_medio = substr(p_tipo_medio, 1, 20),
             origen_tarjeta = case when upper(p_origen_tarjeta) in ('L', 'I') then upper(p_origen_tarjeta) end,
             indice_riesgo = case when p_indice_riesgo between 0 and 9 then p_indice_riesgo end
       where id_pedido = v_id_pedido;
      registrar_traza(v_id_empresa, v_id_pedido, p_id_config, 'ENTRANTE', 'confirmacion', 'S', p_cuerpo, 'OK',
                      'Pedido rechazado con codigo ' || v_codigo);
      p_resultado := 'RECHAZADO';
    end if;
  end recibir_confirmacion;

  procedure simular_respuesta(
    p_id_pedido              in  number,
    p_resultado_simulado     in  varchar2,
    p_resultado_confirmacion out varchar2)
  is
    v_id_config       number;
    v_monto_gs        number;
    v_codigo_proveedor proveedor_pago.codigo%type;
    v_codigo_respuesta varchar2(2);
  begin
    begin
      select pe.id_config, pe.monto_gs, pr.codigo
        into v_id_config, v_monto_gs, v_codigo_proveedor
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

    recibir_confirmacion(
      p_id_config             => v_id_config,
      p_shop_process_id       => p_id_pedido,
      p_response              => case when v_codigo_respuesta = '00' then 'S' else 'N' end,
      p_codigo_respuesta      => v_codigo_respuesta,
      p_monto_gs              => v_monto_gs,
      p_moneda                => 'PYG',
      p_codigo_autorizacion   => case when v_codigo_respuesta = '00' then 'AUT' || p_id_pedido end,
      p_numero_ticket         => case when v_codigo_respuesta = '00' then 'TK' || p_id_pedido end,
      p_descripcion_respuesta => case v_codigo_respuesta
                                   when '00' then 'Transaccion aprobada.'
                                   when '51' then 'NO APROBADA-INSUF.DE FONDOS'
                                   else 'NO APROBADO' end,
      p_resultado             => p_resultado_confirmacion);
  end simular_respuesta;

  procedure marcar_en_proceso(p_id_pedido in number, p_id_externo in varchar2) is
    v_estado pedido_pago.estado%type;
  begin
    if trim(p_id_externo) is null then
      raise_application_error(-20132, 'Falta el identificador del proceso del proveedor');
    end if;
    begin
      select estado into v_estado from pedido_pago where id_pedido = p_id_pedido for update;
    exception
      when no_data_found then
        raise_application_error(-20132, 'El pedido no existe');
    end;
    if v_estado <> 'CREADO' then
      raise_application_error(-20132, 'Solo un pedido CREADO pasa a EN_PROCESO (estado actual: ' || v_estado || ')');
    end if;
    update pedido_pago set estado = 'EN_PROCESO', id_externo = substr(p_id_externo, 1, 100) where id_pedido = p_id_pedido;
  end marcar_en_proceso;

  procedure marcar_fallido(p_id_pedido in number, p_motivo in varchar2) is
    v_id_empresa number;
    v_id_config  number;
    v_estado     pedido_pago.estado%type;
  begin
    if trim(p_motivo) is null then
      raise_application_error(-20132, 'Marcar un pedido como fallido requiere un motivo');
    end if;
    begin
      select id_empresa, id_config, estado into v_id_empresa, v_id_config, v_estado
        from pedido_pago where id_pedido = p_id_pedido for update;
    exception
      when no_data_found then
        raise_application_error(-20132, 'El pedido no existe');
    end;
    if v_estado <> 'CREADO' then
      raise_application_error(-20132, 'Solo un pedido CREADO pasa a FALLIDO (estado actual: ' || v_estado || ')');
    end if;
    update pedido_pago set estado = 'FALLIDO', fecha_respuesta = systimestamp, motivo_cierre = substr(p_motivo, 1, 250)
     where id_pedido = p_id_pedido;
    registrar_traza(v_id_empresa, p_id_pedido, v_id_config, 'SALIENTE', 'single_buy', null, null, 'ERROR', p_motivo);
  end marcar_fallido;

  procedure expirar_pedidos(p_id_empresa in number, p_expirados out number) is
  begin
    p_expirados := 0;
    -- Simulador: sin respuesta a tiempo se expira. Un pedido de Bancard EN_PROCESO no se toca aqui
    for r_pedido in (
      select pe.id_pedido, pe.id_config from pedido_pago pe
        join config_pago_empresa c on c.id_config = pe.id_config
        join proveedor_pago pr on pr.id_proveedor = c.id_proveedor
       where pe.id_empresa = p_id_empresa and pe.estado = 'EN_PROCESO' and pr.codigo = 'SIMULADOR'
         and pe.fecha_limite < cast(systimestamp as timestamp))
    loop
      update pedido_pago
         set estado = 'EXPIRADO', fecha_respuesta = systimestamp,
             motivo_cierre = 'Sin respuesta del proveedor dentro del plazo'
       where id_pedido = r_pedido.id_pedido;
      registrar_traza(p_id_empresa, r_pedido.id_pedido, r_pedido.id_config, 'SALIENTE', 'expirar', null, null, 'OK',
                      'Pedido expirado por falta de respuesta');
      p_expirados := p_expirados + 1;
    end loop;
    -- Cualquier proveedor: un pedido que nunca llego a salir (CREADO) no tiene cobro posible
    for r_pedido in (
      select id_pedido, id_config from pedido_pago
       where id_empresa = p_id_empresa and estado = 'CREADO'
         and fecha_limite < cast(systimestamp as timestamp))
    loop
      update pedido_pago
         set estado = 'FALLIDO', fecha_respuesta = systimestamp,
             motivo_cierre = 'El pedido no llego a enviarse al proveedor dentro del plazo'
       where id_pedido = r_pedido.id_pedido;
      registrar_traza(p_id_empresa, r_pedido.id_pedido, r_pedido.id_config, 'SALIENTE', 'expirar', null, null, 'OK',
                      'Pedido sin enviar cerrado como fallido');
      p_expirados := p_expirados + 1;
    end loop;
  end expirar_pedidos;

  procedure expirar_pedido(p_id_pedido in number, p_motivo in varchar2) is
    v_id_empresa number;
    v_id_config  number;
    v_estado     pedido_pago.estado%type;
  begin
    if trim(p_motivo) is null then
      raise_application_error(-20132, 'Expirar un pedido requiere un motivo');
    end if;
    begin
      select id_empresa, id_config, estado into v_id_empresa, v_id_config, v_estado
        from pedido_pago where id_pedido = p_id_pedido for update;
    exception
      when no_data_found then
        raise_application_error(-20132, 'El pedido no existe');
    end;
    if v_estado <> 'EN_PROCESO' then
      raise_application_error(-20132, 'Solo un pedido EN_PROCESO se expira (estado actual: ' || v_estado || ')');
    end if;
    update pedido_pago set estado = 'EXPIRADO', fecha_respuesta = systimestamp, motivo_cierre = substr(p_motivo, 1, 250)
     where id_pedido = p_id_pedido;
    registrar_traza(v_id_empresa, p_id_pedido, v_id_config, 'SALIENTE', 'expirar', null, null, 'OK', p_motivo);
  end expirar_pedido;

  procedure conciliar_pago_externo(p_id_pedido in number, p_detalle in varchar2) is
    v_id_empresa number;
    v_id_config  number;
    v_referencia varchar2(100);
    v_monto      number;
  begin
    begin
      select id_empresa, id_config, nvl(id_externo, 'SHOP-' || id_pedido), monto_gs
        into v_id_empresa, v_id_config, v_referencia, v_monto
        from pedido_pago where id_pedido = p_id_pedido for update;
    exception
      when no_data_found then
        raise_application_error(-20132, 'El pedido no existe');
    end;
    enviar_a_conciliacion(v_id_empresa, v_referencia, v_monto, p_detalle);
    registrar_traza(v_id_empresa, p_id_pedido, v_id_config, 'SALIENTE', 'conciliacion', null, null, 'OK', p_detalle);
  end conciliar_pago_externo;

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

  procedure revertir_pedido(p_id_pedido in number, p_motivo in varchar2, p_tipo_reversa in varchar2 default null) is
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
    if p_tipo_reversa is not null and p_tipo_reversa not in ('ROLLBACK', 'ANULACION', 'CONTRACARGO') then
      raise_application_error(-20132, 'Tipo de reversa invalido (ROLLBACK, ANULACION o CONTRACARGO)');
    end if;
    pkg_pagos.anular_pago(v_id_pago, p_motivo);
    update pedido_pago set estado = 'REVERTIDO', motivo_cierre = p_motivo, tipo_reversa = p_tipo_reversa
     where id_pedido = p_id_pedido;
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

-- ---------------------------------------------------------------------
-- Pruebas con el simulador (conexion PYT-034). Todo se deshace al final.
-- ---------------------------------------------------------------------
declare
  v_id_empresa  number;
  v_id_config   number;
  v_id_conexion number;
  v_a number; v_b number; v_c number; v_d number;
  v_res         varchar2(30);
  v_n           number;
  v_n2          number;
  v_texto       varchar2(300);
  v_bloqueada   boolean := false;
  v_pagos_antes number;
  v_pedidos_antes number;
  v_total number := 0;
  v_bien  number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_bien := v_bien + 1;
      dbms_output.put_line('OK     ' || rpad(p_nombre, 78) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    else
      dbms_output.put_line('FALLO  ' || rpad(p_nombre, 78) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    end if;
  end;

  function estado_pedido(p_id number) return varchar2 is
    v_e pedido_pago.estado%type;
  begin
    select estado into v_e from pedido_pago where id_pedido = p_id;
    return v_e;
  end;

  function conciliaciones return number is
    v_k number;
  begin
    select count(*) into v_k from pago_conciliacion where id_empresa = v_id_empresa;
    return v_k;
  end;

  procedure confirmar(p_pedido number, p_response varchar2, p_codigo varchar2, p_monto number,
                      p_moneda varchar2 default 'PYG', p_token varchar2 default 'S',
                      p_descripcion varchar2 default null, p_config number default null,
                      p_res out varchar2) is
  begin
    pkg_pago_online.recibir_confirmacion(
      p_id_config => nvl(p_config, v_id_config), p_shop_process_id => p_pedido,
      p_response => p_response, p_codigo_respuesta => p_codigo, p_monto_gs => p_monto,
      p_moneda => p_moneda, p_codigo_autorizacion => case when p_codigo = '00' then 'AUT123' end,
      p_numero_ticket => case when p_codigo = '00' then '123456789012345' end,
      p_descripcion_respuesta => p_descripcion, p_tipo_medio => 'credit', p_origen_tarjeta => 'L',
      p_indice_riesgo => 2, p_token_valido => p_token, p_resultado => p_res);
  end;

  function error_de(p_bloque varchar2) return varchar2 is
  begin
    execute immediate p_bloque;
    return 'SIN ERROR';
  exception
    when others then
      return sqlerrm;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select max(c.id_config) into v_id_config
    from config_pago_empresa c join proveedor_pago p on p.id_proveedor = c.id_proveedor
   where c.id_empresa = v_id_empresa and p.codigo = 'SIMULADOR' and c.estado = 'ACTIVA';
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select count(*) into v_pagos_antes from pago where id_empresa = v_id_empresa;
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;
  dbms_output.put_line('Config simulador: ' || v_id_config || ', conexion PYT-034: ' || v_id_conexion);

  -- P1/P2: pedido y control de pedido abierto
  v_a := pkg_pago_online.crear_pedido(v_id_conexion, 5000, 'Prueba v2 con una descripcion larga', v_id_config);
  verificar('P1 el pedido nace EN_PROCESO', estado_pedido(v_a) = 'EN_PROCESO', estado_pedido(v_a));
  v_texto := error_de('declare v_x number; begin v_x := pkg_pago_online.crear_pedido(' || v_id_conexion || ', 3000, null, ' || v_id_config || '); end;');
  verificar('P2 segundo pedido abierto en la misma conexion rechazado (20134)', v_texto like '%ORA-20134%', v_texto);

  -- P3/P4: confirmacion por shop_process_id (= id_pedido) y repeticion
  confirmar(v_a, 'S', '00', 5000, p_descripcion => 'Transaccion aprobada.', p_res => v_res);
  verificar('P3 confirmacion por shop_process_id aprueba el pedido', v_res = 'APROBADO' and estado_pedido(v_a) = 'APROBADO', v_res);
  select count(*) into v_n from pedido_pago
   where id_pedido = v_a and tipo_medio = 'credit' and origen_tarjeta = 'L' and indice_riesgo = 2
     and codigo_autorizacion = 'AUT123' and descripcion_respuesta = 'Transaccion aprobada.' and id_pago is not null;
  verificar('P3 guarda autorizacion, medio, origen, riesgo y descripcion del proveedor', v_n = 1, to_char(v_n));
  confirmar(v_a, 'S', '00', 5000, p_res => v_res);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'SIM-' || v_a;
  verificar('P4 la confirmacion repetida no cobra de nuevo', v_res = 'YA_PROCESADO' and v_n = 1, v_res || ' / pagos=' || v_n);

  -- P5: simulador sigue funcionando
  v_b := pkg_pago_online.crear_pedido(v_id_conexion, 4000, 'Simulador', v_id_config);
  pkg_pago_online.simular_respuesta(v_b, 'APROBADO', v_res);
  verificar('P5 el simulador aprueba con la nueva firma', v_res = 'APROBADO' and estado_pedido(v_b) = 'APROBADO', v_res);

  -- P6..P10: casos que no deben cambiar el pedido ni perder un cobro
  v_c := pkg_pago_online.crear_pedido(v_id_conexion, 6000, 'Casos raros', v_id_config);
  v_n := conciliaciones;
  confirmar(v_c, 'S', '00', 5000, p_res => v_res);
  verificar('P6 pago aprobado con otro monto va a conciliacion y el pedido sigue abierto',
            v_res = 'CONCILIAR' and estado_pedido(v_c) = 'EN_PROCESO' and conciliaciones = v_n + 1, v_res);
  confirmar(v_c, 'S', '00', 6000, p_moneda => 'USD', p_res => v_res);
  verificar('P7 pago aprobado en otra moneda va a conciliacion (sin duplicar el caso)',
            v_res = 'CONCILIAR' and estado_pedido(v_c) = 'EN_PROCESO' and conciliaciones = v_n + 1, v_res);
  confirmar(v_c, 'N', '00', 6000, p_res => v_res);
  verificar('P8 response=N con codigo 00 (incoherente) no cambia nada', v_res = 'IGNORADO' and estado_pedido(v_c) = 'EN_PROCESO', v_res);
  confirmar(v_c, 'S', '51', 6000, p_res => v_res);
  verificar('P8 response=S con codigo 51 (incoherente) no cambia nada', v_res = 'IGNORADO' and estado_pedido(v_c) = 'EN_PROCESO', v_res);
  confirmar(v_c, 'S', '00', 6000, p_token => 'N', p_res => v_res);
  verificar('P9 token invalido no cambia nada', v_res = 'IGNORADO' and estado_pedido(v_c) = 'EN_PROCESO', v_res);
  confirmar(v_c, 'N', '09', 6000, p_res => v_res);
  verificar('P10 codigo 09 deja el pedido EN_PROCESO', v_res = 'EN_PROCESO' and estado_pedido(v_c) = 'EN_PROCESO', v_res);
  confirmar(999999999, 'S', '00', 7000, p_res => v_res);
  verificar('P11 pago aprobado de un pedido que no existe va a conciliacion', v_res = 'CONCILIAR' and conciliaciones = v_n + 2, v_res);
  select count(*) into v_n2 from pedido_pago where id_pedido = v_c;
  confirmar(v_c, 'N', '51', 6000, p_descripcion => 'NO APROBADA-INSUF.DE FONDOS', p_res => v_res);
  select count(*) into v_n from pedido_pago
   where id_pedido = v_c and estado = 'RECHAZADO' and descripcion_respuesta = 'NO APROBADA-INSUF.DE FONDOS' and id_pago is null;
  verificar('P12 rechazo guarda la descripcion de Bancard y no registra pago', v_res = 'RECHAZADO' and v_n = 1, v_res);
  confirmar(v_c, 'N', '51', 6000, p_res => v_res);
  verificar('P13 el mismo rechazo repetido queda como ya procesado', v_res = 'YA_PROCESADO' and estado_pedido(v_c) = 'RECHAZADO', v_res);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'SIM-' || v_c;
  confirmar(v_c, 'S', '00', 6000, p_res => v_res);
  select count(*) into v_n2 from pago where id_empresa = v_id_empresa and referencia_externa = 'SIM-' || v_c;
  verificar('P13 un pago aprobado sobre un pedido ya rechazado no se registra solo: va a conciliacion',
            v_res = 'CONCILIAR' and v_n2 = v_n and estado_pedido(v_c) = 'RECHAZADO', v_res);

  -- P14: limite de rechazos en 24 horas
  for i in 1 .. 4 loop
    begin
      v_d := pkg_pago_online.crear_pedido(v_id_conexion, 2000, 'Rechazo ' || i, v_id_config);
      pkg_pago_online.simular_respuesta(v_d, 'FONDOS_INSUFICIENTES', v_res);
    exception
      when others then
        if sqlcode = -20135 then
          v_bloqueada := true;
          v_texto := sqlerrm;
          exit;
        else
          raise;
        end if;
    end;
  end loop;
  verificar('P14 con 3 rechazos en 24 horas se bloquea un pedido nuevo (20135)', v_bloqueada, v_texto);

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');

  rollback;

  select count(*) into v_n from pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pagos = ' || v_pagos_antes, v_n = v_pagos_antes, to_char(v_n));
  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
end;
/


-- ---------------------------------------------------------------------
-- Pruebas nuevas: pedidos de un proveedor que no es el simulador (Bancard), marcadores y expiracion
-- ---------------------------------------------------------------------
declare
  v_id_empresa  number;
  v_id_usuario  number;
  v_id_prov     number;
  v_id_cfg_b    number;
  v_id_cfg_sim  number;
  v_ambiente    varchar2(10);
  v_c1 number; v_c2 number; v_c3 number;
  v_a number; v_b number; v_s number; v_x number;
  v_n number;
  v_res varchar2(30);
  v_texto varchar2(300);
  v_pedidos_antes number;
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

  function estado_pedido(p_id number) return varchar2 is
    v_e pedido_pago.estado%type;
  begin
    select estado into v_e from pedido_pago where id_pedido = p_id;
    return v_e;
  end;

  function error_de(p_bloque varchar2) return varchar2 is
  begin
    execute immediate p_bloque;
    return 'SIN ERROR';
  exception
    when others then
      return sqlerrm;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_prov from proveedor_pago where codigo = 'BANCARD_VPOS';
  select max(c.id_config) into v_id_cfg_sim
    from config_pago_empresa c join proveedor_pago p on p.id_proveedor = c.id_proveedor
   where c.id_empresa = v_id_empresa and p.codigo = 'SIMULADOR' and c.estado = 'ACTIVA';
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;

  -- Configuracion de prueba de Bancard (se deshace). Usa el ambiente que este libre
  select case when exists (select 1 from config_pago_empresa where id_empresa = v_id_empresa
                              and id_proveedor = v_id_prov and ambiente = 'PRUEBA') then 'PRODUCCION' else 'PRUEBA' end
    into v_ambiente from dual;
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, v_ambiente, 'BANCARD-PUB-PRUEBA', 'https://bancard.invalid', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_id_cfg_b;

  select id_conexion into v_c1 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select min(id_conexion), max(id_conexion) into v_c2, v_c3 from conexion
   where id_empresa = v_id_empresa and codigo in ('PYT-001', 'PYT-002');

  -- Q1..Q5: pedido de Bancard
  v_a := pkg_pago_online.crear_pedido(v_c1, 5000, 'Pedido Bancard', v_id_cfg_b);
  select count(*) into v_n from pedido_pago where id_pedido = v_a and estado = 'CREADO' and id_externo is null;
  verificar('Q1 un pedido de Bancard queda CREADO, sin identificador, esperando al adaptador', v_n = 1, estado_pedido(v_a));
  v_texto := error_de('declare v_x number; begin v_x := pkg_pago_online.crear_pedido(' || v_c1 || ', 3000, null, ' || v_id_cfg_b || '); end;');
  verificar('Q2 un pedido CREADO cuenta como abierto (20134)', v_texto like '%ORA-20134%', v_texto);
  v_texto := error_de('begin pkg_pago_online.marcar_en_proceso(' || v_a || ', null); end;');
  verificar('Q3 marcar EN_PROCESO sin process_id rechazado (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.marcar_en_proceso(v_a, 'PROC-ABC123');
  select count(*) into v_n from pedido_pago where id_pedido = v_a and estado = 'EN_PROCESO' and id_externo = 'PROC-ABC123';
  verificar('Q3 marcar EN_PROCESO guarda el process_id', v_n = 1, estado_pedido(v_a));
  v_texto := error_de('begin pkg_pago_online.marcar_en_proceso(' || v_a || ', ''OTRO''); end;');
  verificar('Q4 marcar dos veces rechazado (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.recibir_confirmacion(p_id_config => v_id_cfg_b, p_shop_process_id => v_a, p_response => 'S', p_codigo_respuesta => '00',
                                       p_monto_gs => 5000, p_codigo_autorizacion => 'AUT999', p_resultado => v_res);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'PROC-ABC123' and estado = 'CONFIRMADO';
  verificar('Q5 la confirmacion aprueba y el pago usa el process_id como referencia', v_res = 'APROBADO' and v_n = 1, v_res || '/' || v_n);

  -- Q6: fallo al enviar
  v_b := pkg_pago_online.crear_pedido(v_c1, 2000, 'Fallara', v_id_cfg_b);
  v_texto := error_de('begin pkg_pago_online.marcar_fallido(' || v_b || ', null); end;');
  verificar('Q6 marcar fallido sin motivo rechazado (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.marcar_fallido(v_b, 'Bancard no respondio');
  select count(*) into v_n from evento_pago where id_pedido = v_b and operacion = 'single_buy' and resultado = 'ERROR';
  verificar('Q6 marcar fallido cierra el pedido y deja traza', estado_pedido(v_b) = 'FALLIDO' and v_n = 1, estado_pedido(v_b));
  v_x := pkg_pago_online.crear_pedido(v_c1, 2500, 'Reintento', v_id_cfg_b);
  verificar('Q6 despues de fallar se puede crear otro pedido', estado_pedido(v_x) = 'CREADO');
  pkg_pago_online.marcar_fallido(v_x, 'Cierre de la prueba');

  -- Q7..Q9: expiracion
  v_a := pkg_pago_online.crear_pedido(v_c2, 1000, 'Bancard en proceso', v_id_cfg_b);
  pkg_pago_online.marcar_en_proceso(v_a, 'PROC-VENCIDO');
  v_b := pkg_pago_online.crear_pedido(v_c3, 1000, 'Bancard sin enviar', v_id_cfg_b);
  v_s := pkg_pago_online.crear_pedido(v_c1, 1000, 'Simulador', v_id_cfg_sim);
  update pedido_pago set fecha_limite = systimestamp - interval '1' hour where id_pedido in (v_a, v_b, v_s);
  pkg_pago_online.expirar_pedidos(v_id_empresa, v_n);
  verificar('Q7 un pedido de Bancard EN_PROCESO vencido NO se expira aqui (lo resuelve el adaptador)', estado_pedido(v_a) = 'EN_PROCESO', estado_pedido(v_a));
  verificar('Q8 un pedido de Bancard sin enviar y vencido pasa a FALLIDO', estado_pedido(v_b) = 'FALLIDO', estado_pedido(v_b));
  verificar('Q9 el simulador sigue expirando como antes', estado_pedido(v_s) = 'EXPIRADO', estado_pedido(v_s));

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  rollback;

  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
  select count(*) into v_n from config_pago_empresa where clave_publica = 'BANCARD-PUB-PRUEBA';
  verificar('Pruebas deshechas: la configuracion de prueba ya no esta', v_n = 0, to_char(v_n));
end;
/


-- ---------------------------------------------------------------------
-- Pruebas nuevas (v4): expirar_pedido, conciliar_pago_externo y tipo de reversa
-- ---------------------------------------------------------------------
declare
  v_id_empresa  number;
  v_id_usuario  number;
  v_id_prov     number;
  v_cfg         number;
  v_c1 number; v_c2 number; v_c3 number;
  v_a number; v_b number; v_d number;
  v_n number;
  v_res varchar2(30);
  v_texto varchar2(300);
  v_pedidos_antes number;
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

  function estado_pedido(p_id number) return varchar2 is
    v_e pedido_pago.estado%type;
  begin
    select estado into v_e from pedido_pago where id_pedido = p_id;
    return v_e;
  end;

  function error_de(p_bloque varchar2) return varchar2 is
  begin
    execute immediate p_bloque;
    return 'SIN ERROR';
  exception
    when others then
      return sqlerrm;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_prov from proveedor_pago where codigo = 'BANCARD_VPOS';
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;

  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, 'PRUEBA', 'BANCARD-PUB-PRUEBA', 'https://bancard.invalid', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_cfg;
  select id_conexion into v_c1 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select min(id_conexion), max(id_conexion) into v_c2, v_c3 from conexion
   where id_empresa = v_id_empresa and codigo in ('PYT-001', 'PYT-002');

  -- R1: expirar_pedido
  v_a := pkg_pago_online.crear_pedido(v_c1, 5000, 'Para expirar', v_cfg);
  v_texto := error_de('begin pkg_pago_online.expirar_pedido(' || v_a || ', ''motivo''); end;');
  verificar('R1 un pedido CREADO no se expira con expirar_pedido (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.marcar_en_proceso(v_a, 'PROC-R1');
  v_texto := error_de('begin pkg_pago_online.expirar_pedido(' || v_a || ', null); end;');
  verificar('R1 expirar sin motivo rechazado (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.expirar_pedido(v_a, 'Bancard no tiene pago para el pedido');
  select count(*) into v_n from pedido_pago where id_pedido = v_a and estado = 'EXPIRADO' and motivo_cierre like 'Bancard no tiene%' and fecha_respuesta is not null;
  verificar('R1 un pedido EN_PROCESO pasa a EXPIRADO con el motivo', v_n = 1, estado_pedido(v_a));
  v_texto := error_de('begin pkg_pago_online.expirar_pedido(' || v_a || ', ''otra vez''); end;');
  verificar('R1 expirar dos veces rechazado (20132)', v_texto like '%ORA-20132%', v_texto);

  -- R2: conciliacion sin duplicar
  v_b := pkg_pago_online.crear_pedido(v_c2, 7000, 'Cobro sin datos', v_cfg);
  pkg_pago_online.marcar_en_proceso(v_b, 'PROC-R2');
  pkg_pago_online.conciliar_pago_externo(v_b, 'Bancard informa pago confirmado');
  select count(*) into v_n from pago_conciliacion where id_empresa = v_id_empresa and referencia_externa = 'PROC-R2' and monto_gs = 7000;
  verificar('R2 queda en conciliacion con la referencia y el monto del pedido', v_n = 1, to_char(v_n));
  pkg_pago_online.conciliar_pago_externo(v_b, 'Segundo aviso');
  select count(*) into v_n from pago_conciliacion where id_empresa = v_id_empresa and referencia_externa = 'PROC-R2';
  verificar('R2 un segundo aviso no duplica el caso', v_n = 1, to_char(v_n));

  -- R3: tipo de reversa
  v_d := pkg_pago_online.crear_pedido(v_c3, 4000, 'Para revertir', v_cfg);
  pkg_pago_online.marcar_en_proceso(v_d, 'PROC-R3');
  pkg_pago_online.recibir_confirmacion(p_id_config => v_cfg, p_shop_process_id => v_d, p_response => 'S', p_codigo_respuesta => '00',
                                       p_monto_gs => 4000, p_codigo_autorizacion => 'AUT777', p_resultado => v_res);
  verificar('R3 el pedido de prueba quedo APROBADO', v_res = 'APROBADO', v_res);
  v_texto := error_de('begin pkg_pago_online.revertir_pedido(' || v_d || ', ''prueba'', ''INVENTADO''); end;');
  verificar('R3 un tipo de reversa invalido se rechaza (20132)', v_texto like '%ORA-20132%', v_texto);
  verificar('R3 el pedido sigue APROBADO tras el rechazo', estado_pedido(v_d) = 'APROBADO', estado_pedido(v_d));
  pkg_pago_online.revertir_pedido(v_d, 'Rollback del mismo dia', 'ROLLBACK');
  select count(*) into v_n from pedido_pago where id_pedido = v_d and estado = 'REVERTIDO' and tipo_reversa = 'ROLLBACK';
  verificar('R3 revertir guarda el tipo de reversa ROLLBACK', v_n = 1, estado_pedido(v_d));

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  rollback;

  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
  select count(*) into v_n from pago_conciliacion where referencia_externa like 'PROC-R%';
  verificar('Pruebas deshechas: sin casos de conciliacion de prueba', v_n = 0, to_char(v_n));
end;
/

prompt === Morosos: debe seguir en 65 / 19780000 / 989 ===
select count(*) morosos, sum(deuda_gs) deuda_gs, sum(meses_adeudados) meses
  from v_app_moroso where id_empresa = 1;
