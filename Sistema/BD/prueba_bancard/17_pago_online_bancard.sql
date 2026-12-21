-- =====================================================================
-- AGUATERA_PRUEBA - Paso 17: pago en linea (simulador y Bancard vPOS) y proceso diario
-- Ejecutar como AGUATERA_PRUEBA. Va despues del 16.
-- Consolida los pasos posteriores al 17A; no incluye pruebas (ver despues_de_instalar/, archivos P14* y P17*).
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on
-- ---- PKG_PAGO_ONLINE (reemplaza al del script 09; paso 26D_1) ----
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
-- ---- PKG_VPOS_TOKEN (paso 24B) ----
create or replace package pkg_vpos_token as
  -- 10330 -> '10330.00'
  function monto_texto(p_monto in number) return varchar2;
  function single_buy(p_clave_privada in varchar2, p_shop_process_id in number, p_monto in number,
                      p_moneda in varchar2 default 'PYG') return varchar2;
  function confirmacion(p_clave_privada in varchar2, p_shop_process_id in number, p_monto_texto in varchar2,
                        p_moneda in varchar2 default 'PYG') return varchar2;
  function get_confirmation(p_clave_privada in varchar2, p_shop_process_id in number) return varchar2;
  function rollback_pedido(p_clave_privada in varchar2, p_shop_process_id in number) return varchar2;
  -- 'S' si el token recibido de Bancard coincide con el calculado; el monto se usa tal como llego (texto)
  function token_confirmacion_valido(p_clave_privada in varchar2, p_shop_process_id in number,
                                     p_monto_texto in varchar2, p_moneda in varchar2,
                                     p_token_recibido in varchar2) return varchar2;
end pkg_vpos_token;
/

create or replace package body pkg_vpos_token as

  function md5_hex(p_texto in varchar2) return varchar2 is
    v_hash varchar2(64);
  begin
    -- STANDARD_HASH es una funcion de SQL: no se puede llamar directo desde PL/SQL
    select lower(rawtohex(standard_hash(p_texto, 'MD5'))) into v_hash from dual;
    return v_hash;
  end;

  procedure validar(p_clave in varchar2, p_shop in number) is
  begin
    if trim(p_clave) is null then
      raise_application_error(-20140, 'La clave privada del comercio esta vacia');
    end if;
    if p_shop is null or p_shop <= 0 or p_shop <> trunc(p_shop) or length(to_char(p_shop, 'TM')) > 15 then
      raise_application_error(-20141, 'shop_process_id debe ser un entero positivo de hasta 15 digitos');
    end if;
  end;

  function monto_texto(p_monto in number) return varchar2 is
  begin
    if p_monto is null or p_monto < 0 then
      raise_application_error(-20141, 'El monto debe ser un numero mayor o igual que cero');
    end if;
    return to_char(p_monto, 'FM999999999999990.00', 'NLS_NUMERIC_CHARACTERS=''.,''');
  end;

  function single_buy(p_clave_privada in varchar2, p_shop_process_id in number, p_monto in number,
                      p_moneda in varchar2 default 'PYG') return varchar2 is
  begin
    validar(p_clave_privada, p_shop_process_id);
    return md5_hex(p_clave_privada || to_char(p_shop_process_id, 'TM') || monto_texto(p_monto) || p_moneda);
  end;

  function confirmacion(p_clave_privada in varchar2, p_shop_process_id in number, p_monto_texto in varchar2,
                        p_moneda in varchar2 default 'PYG') return varchar2 is
  begin
    validar(p_clave_privada, p_shop_process_id);
    return md5_hex(p_clave_privada || to_char(p_shop_process_id, 'TM') || 'confirm' || p_monto_texto || p_moneda);
  end;

  function get_confirmation(p_clave_privada in varchar2, p_shop_process_id in number) return varchar2 is
  begin
    validar(p_clave_privada, p_shop_process_id);
    return md5_hex(p_clave_privada || to_char(p_shop_process_id, 'TM') || 'get_confirmation');
  end;

  function rollback_pedido(p_clave_privada in varchar2, p_shop_process_id in number) return varchar2 is
  begin
    validar(p_clave_privada, p_shop_process_id);
    return md5_hex(p_clave_privada || to_char(p_shop_process_id, 'TM') || 'rollback' || '0.00');
  end;

  function token_confirmacion_valido(p_clave_privada in varchar2, p_shop_process_id in number,
                                     p_monto_texto in varchar2, p_moneda in varchar2,
                                     p_token_recibido in varchar2) return varchar2 is
  begin
    if trim(p_token_recibido) is null or p_monto_texto is null or p_moneda is null then
      return 'N';
    end if;
    return case when lower(trim(p_token_recibido)) =
                     confirmacion(p_clave_privada, p_shop_process_id, p_monto_texto, p_moneda)
                then 'S' else 'N' end;
  exception
    when others then
      return 'N';
  end;
end pkg_vpos_token;
/

show errors
-- ---- PKG_VPOS_MENSAJES (paso 25A) ----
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
-- ---- PKG_VPOS_HTTP (paso 26B) ----
create or replace package pkg_vpos_http as
  procedure enviar(
    p_metodo      in  varchar2,
    p_url         in  varchar2,
    p_cuerpo      in  clob,
    p_http_status out number,
    p_respuesta   out clob);

  procedure simular_respuesta(p_http_status in number, p_cuerpo in clob);
  procedure simular_error(p_mensaje in varchar2);
  procedure apagar_simulacion;
  function  simulacion_activa return varchar2;
  function  ultimo_metodo return varchar2;
  function  ultima_url return varchar2;
  function  ultimo_cuerpo return clob;
end pkg_vpos_http;
/
show errors

create or replace package body pkg_vpos_http as
  c_timeout_seg constant number := 25;
  c_trozo       constant pls_integer := 2000;   -- caracteres por trozo (hasta 8000 bytes en UTF-8)

  type t_item is record (es_error boolean, http_status number, cuerpo clob, mensaje varchar2(500));
  type t_cola is table of t_item index by pls_integer;
  g_cola     t_cola;
  g_primero  pls_integer := 1;
  g_ultimo   pls_integer := 0;
  g_simulado boolean := false;

  g_metodo varchar2(10);
  g_url    varchar2(2000);
  g_cuerpo clob;

  procedure simular_respuesta(p_http_status in number, p_cuerpo in clob) is
    v_item t_item;
  begin
    v_item.es_error    := false;
    v_item.http_status := p_http_status;
    v_item.cuerpo      := p_cuerpo;
    g_ultimo := g_ultimo + 1;
    g_cola(g_ultimo) := v_item;
    g_simulado := true;
  end simular_respuesta;

  procedure simular_error(p_mensaje in varchar2) is
    v_item t_item;
  begin
    v_item.es_error := true;
    v_item.mensaje  := substr(p_mensaje, 1, 500);
    g_ultimo := g_ultimo + 1;
    g_cola(g_ultimo) := v_item;
    g_simulado := true;
  end simular_error;

  procedure apagar_simulacion is
  begin
    g_cola.delete;
    g_primero  := 1;
    g_ultimo   := 0;
    g_simulado := false;
    g_metodo := null; g_url := null; g_cuerpo := null;
  end apagar_simulacion;

  function simulacion_activa return varchar2 is
  begin
    return case when g_simulado then 'S' else 'N' end;
  end simulacion_activa;

  function ultimo_metodo return varchar2 is begin return g_metodo; end ultimo_metodo;
  function ultima_url    return varchar2 is begin return g_url;    end ultima_url;
  function ultimo_cuerpo return clob     is begin return g_cuerpo; end ultimo_cuerpo;

  procedure enviar(
    p_metodo      in  varchar2,
    p_url         in  varchar2,
    p_cuerpo      in  clob,
    p_http_status out number,
    p_respuesta   out clob)
  is
    v_metodo varchar2(10) := upper(trim(p_metodo));
    v_req    utl_http.req;
    v_resp   utl_http.resp;
    v_abierta boolean := false;
    v_bytes  number := 0;
    v_largo  number := 0;
    v_pos    number;
    v_trozo  varchar2(8000);
    v_buf    varchar2(4000);
    v_item   t_item;
  begin
    if v_metodo is null or v_metodo not in ('GET', 'POST') then
      raise_application_error(-20143, 'Metodo HTTP no permitido (solo GET o POST)');
    end if;
    if p_url is null or lower(substr(p_url, 1, 8)) <> 'https://' then
      raise_application_error(-20143, 'Solo se permiten direcciones https://');
    end if;

    g_metodo := v_metodo;
    g_url    := substr(p_url, 1, 2000);
    g_cuerpo := p_cuerpo;
    p_http_status := null;
    p_respuesta   := null;

    -- Modo simulado: toma la proxima respuesta encolada
    if g_simulado then
      if g_primero > g_ultimo then
        raise_application_error(-20143, 'Simulacion activa sin respuestas en cola');
      end if;
      v_item := g_cola(g_primero);
      g_cola.delete(g_primero);
      g_primero := g_primero + 1;
      if v_item.es_error then
        raise_application_error(-20142, 'Fallo de transporte HTTP: ' || v_item.mensaje);
      end if;
      p_http_status := v_item.http_status;
      p_respuesta   := v_item.cuerpo;
      return;
    end if;

    -- Modo real
    begin
      utl_http.set_transfer_timeout(c_timeout_seg);
      utl_http.set_response_error_check(false);   -- 4xx/5xx no son excepcion: el cuerpo explica el error
      utl_http.set_body_charset('UTF-8');
      v_req := utl_http.begin_request(p_url, v_metodo, 'HTTP/1.1');
      v_abierta := true;
      utl_http.set_header(v_req, 'Accept', 'application/json');
      utl_http.set_header(v_req, 'User-Agent', 'Aguatera/1.0');

      if v_metodo = 'POST' then
        v_largo := nvl(dbms_lob.getlength(p_cuerpo), 0);
        v_pos := 1;
        while v_pos <= v_largo loop
          v_trozo := dbms_lob.substr(p_cuerpo, c_trozo, v_pos);
          v_bytes := v_bytes + lengthb(v_trozo);
          v_pos   := v_pos + c_trozo;
        end loop;
        utl_http.set_header(v_req, 'Content-Type', 'application/json; charset=UTF-8');
        utl_http.set_header(v_req, 'Content-Length', to_char(v_bytes));
        v_pos := 1;
        while v_pos <= v_largo loop
          v_trozo := dbms_lob.substr(p_cuerpo, c_trozo, v_pos);
          utl_http.write_raw(v_req, utl_raw.cast_to_raw(v_trozo));
          v_pos := v_pos + c_trozo;
        end loop;
      end if;

      v_resp := utl_http.get_response(v_req);
      p_http_status := v_resp.status_code;
      dbms_lob.createtemporary(p_respuesta, true);
      begin
        loop
          utl_http.read_text(v_resp, v_buf, 4000);
          dbms_lob.writeappend(p_respuesta, length(v_buf), v_buf);
        end loop;
      exception
        when utl_http.end_of_body then
          null;
      end;
      utl_http.end_response(v_resp);
    exception
      when others then
        declare
          v_msg varchar2(400) := substr(sqlerrm, 1, 300);
        begin
          if v_abierta then
            begin utl_http.end_request(v_req); exception when others then null; end;
          end if;
          raise_application_error(-20142, 'Fallo de transporte HTTP: ' || v_msg);
        end;
    end;
  end enviar;
end pkg_vpos_http;
/
show errors
-- ---- PKG_VPOS_ADAPTADOR (paso 27B) ----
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

  -- p_resultado: REVERTIDO (Bancard confirmo la reversa y el pago quedo anulado), MANUAL (hay que pedir la anulacion a Bancard)
  -- o ERROR (no se pudo; nada cambia).
  procedure rollback_pedido(
    p_id_pedido in  number,
    p_motivo    in  varchar2,
    p_resultado out varchar2,
    p_mensaje   out varchar2);

  -- Resuelve los pedidos de Bancard EN_PROCESO vencidos de la empresa.
  -- p_aprobados: pagos confirmados; p_cerrados: pedidos que pasaron a RECHAZADO o EXPIRADO; p_conciliar: casos enviados a
  -- conciliacion; p_pendientes: siguen abiertos (no se pudo consultar, o requieren a una persona).
  procedure resolver_pendientes(
    p_id_empresa  in  number,
    p_aprobados   out number,
    p_cerrados    out number,
    p_conciliar   out number,
    p_pendientes  out number);

  -- Para el servicio REST publico de confirmacion (ver cabecera)
  procedure recibir_confirmacion_bancard(
    p_id_config   in  number,
    p_cuerpo      in  clob,
    p_http_status out number,
    p_respuesta   out varchar2);
end pkg_vpos_adaptador;
/
show errors

create or replace package body pkg_vpos_adaptador as
  c_ruta_single_buy    constant varchar2(60) := '/vpos/api/0.3/single_buy';
  c_ruta_confirmacion  constant varchar2(60) := '/vpos/api/0.3/single_buy/confirmations';
  c_ruta_rollback      constant varchar2(60) := '/vpos/api/0.3/single_buy/rollback';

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
    v_cfg.clave_privada := agua_secretos_prueba.pkg_secreto.descifrar(v_cifrada);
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

  -- Pide el rollback a Bancard. Devuelve OK, NO_PAGADO, YA_REVERTIDO, CUPONADA o ERROR
  function anular_en_bancard(p_cfg in t_cfg, p_id_pedido in number) return varchar2 is
    v_json   clob;
    v_status number;
    v_resp   clob;
    v_ok     boolean;
    v_error  varchar2(400);
  begin
    v_json := pkg_vpos_mensajes.rollback_json(p_cfg.clave_publica, p_cfg.clave_privada, p_id_pedido);
    llamar(p_cfg, p_id_pedido, 'rollback', c_ruta_rollback, v_json, v_status, v_resp, v_ok, v_error);
    if not v_ok then
      return 'ERROR';
    end if;
    return pkg_vpos_mensajes.clasificar_rollback(pkg_vpos_mensajes.leer_mensajes(v_resp));
  end anular_en_bancard;

  -- El dia de Bancard es el de Paraguay (UTC-3), no el del servidor
  function es_de_hoy(p_fecha in timestamp) return boolean is
    v_n number;
  begin
    select case when trunc(cast(from_tz(p_fecha, to_char(systimestamp, 'TZH:TZM')) at time zone 'America/Asuncion' as date))
                    = trunc(cast(systimestamp at time zone 'America/Asuncion' as date)) then 1 else 0 end
      into v_n from dual;
    return v_n = 1;
  end es_de_hoy;

  procedure rollback_pedido(
    p_id_pedido in  number,
    p_motivo    in  varchar2,
    p_resultado out varchar2,
    p_mensaje   out varchar2)
  is
    v_id_config number;
    v_estado    pedido_pago.estado%type;
    v_fecha     timestamp;
    v_cfg       t_cfg;
    v_clase     varchar2(20);
  begin
    p_resultado := null;
    p_mensaje := null;
    if trim(p_motivo) is null then
      raise_application_error(-20145, 'La reversa requiere un motivo');
    end if;
    begin
      select id_config, estado, fecha_respuesta into v_id_config, v_estado, v_fecha
        from pedido_pago where id_pedido = p_id_pedido;
    exception
      when no_data_found then
        raise_application_error(-20145, 'El pedido no existe');
    end;
    if v_estado <> 'APROBADO' then
      p_resultado := 'ERROR';
      p_mensaje := 'Solo se revierte un pedido aprobado (estado actual: ' || v_estado || ')';
      return;
    end if;

    v_cfg := cargar_config(v_id_config, false);
    if not es_de_hoy(v_fecha) then
      p_resultado := 'MANUAL';
      p_mensaje := 'El pago es de un dia anterior: Bancard ya no permite el rollback. Solicite la anulacion a Bancard '
                || '(portal o cac@bancard.com.py) y luego registrela en el sistema.';
      return;
    end if;

    v_clase := anular_en_bancard(v_cfg, p_id_pedido);
    if v_clase in ('OK', 'YA_REVERTIDO') then
      pkg_pago_online.revertir_pedido(p_id_pedido, p_motivo, 'ROLLBACK');
      p_resultado := 'REVERTIDO';
    elsif v_clase = 'CUPONADA' then
      p_resultado := 'MANUAL';
      p_mensaje := 'Bancard ya confirmo el pago en el lote: el rollback no es posible. Solicite la anulacion a Bancard '
                || '(portal o cac@bancard.com.py) y luego registrela en el sistema.';
    elsif v_clase = 'NO_PAGADO' then
      p_resultado := 'ERROR';
      p_mensaje := 'Bancard no encuentra el pago de este pedido: no se revierte hasta aclararlo con Bancard';
    else
      p_resultado := 'ERROR';
      p_mensaje := 'No se pudo revertir en Bancard. Intente de nuevo.';
    end if;
  end rollback_pedido;

  procedure resolver_pendientes(
    p_id_empresa  in  number,
    p_aprobados   out number,
    p_cerrados    out number,
    p_conciliar   out number,
    p_pendientes  out number)
  is
    v_res   varchar2(30);
    v_msg   varchar2(500);
    v_clase varchar2(20);
    v_cfg   t_cfg;
    v_id_config number;
  begin
    p_aprobados := 0; p_cerrados := 0; p_conciliar := 0; p_pendientes := 0;
    for r in (select pe.id_pedido, pe.id_config
                from pedido_pago pe
                join config_pago_empresa c on c.id_config = pe.id_config
                join proveedor_pago pr on pr.id_proveedor = c.id_proveedor
               where pe.id_empresa = p_id_empresa and pe.estado = 'EN_PROCESO' and pr.codigo = 'BANCARD_VPOS'
                 and pe.fecha_limite < cast(systimestamp as timestamp)
               order by pe.id_pedido)
    loop
      savepoint sp_pendiente;
      begin
        consultar_confirmacion(r.id_pedido, v_res, v_msg);
        if v_res = 'APROBADO' then
          p_aprobados := p_aprobados + 1;
        elsif v_res = 'RECHAZADO' then
          p_cerrados := p_cerrados + 1;
        elsif v_res = 'NO_PAGADO' then
          -- Bancard no tiene el pago: rollback de seguridad y recien entonces se expira
          v_cfg := cargar_config(r.id_config, false);
          v_clase := anular_en_bancard(v_cfg, r.id_pedido);
          if v_clase in ('NO_PAGADO', 'YA_REVERTIDO', 'OK') then
            pkg_pago_online.expirar_pedido(r.id_pedido, 'Sin pago en Bancard: consulta y rollback sin cobro');
            p_cerrados := p_cerrados + 1;
          elsif v_clase = 'CUPONADA' then
            pkg_pago_online.conciliar_pago_externo(r.id_pedido,
              'Bancard informa un pago confirmado que get_confirmation no devuelve: revisar con Bancard');
            pkg_pago_online.expirar_pedido(r.id_pedido, 'Bancard informa pago confirmado: enviado a conciliacion');
            p_cerrados := p_cerrados + 1;
            p_conciliar := p_conciliar + 1;
          else
            p_pendientes := p_pendientes + 1;
          end if;
        else
          -- EN_PROCESO (codigo 09), CONCILIAR, IGNORADO, ERROR, YA_PROCESADO: no se cierra nada a ciegas
          p_pendientes := p_pendientes + 1;
        end if;
      exception
        when others then
          rollback to sp_pendiente;
          p_pendientes := p_pendientes + 1;
      end;
    end loop;
  end resolver_pendientes;

  procedure recibir_confirmacion_bancard(
    p_id_config   in  number,
    p_cuerpo      in  clob,
    p_http_status out number,
    p_respuesta   out varchar2)
  is
    c_error   constant varchar2(30) := '{"status":"error"}';
    v_cfg     t_cfg;
    v_c       pkg_vpos_mensajes.t_confirmacion;
    v_token   varchar2(1);
    v_res     varchar2(30);
  begin
    p_http_status := 500;
    p_respuesta := c_error;
    savepoint sp_confirmacion;
    begin
      v_cfg := cargar_config(p_id_config, false);
    exception
      when others then
        p_http_status := 404;
        return;
    end;

    v_c := pkg_vpos_mensajes.leer_confirmacion(p_cuerpo);
    if v_c.valido <> 'S' or v_c.shop_process_id is null then
      pkg_pago_online.registrar_traza(v_cfg.id_empresa, null, v_cfg.id_config, 'ENTRANTE', 'confirmacion', null,
                                      p_cuerpo, 'IGNORADO', 'El mensaje recibido no es una confirmacion valida');
      p_http_status := 400;
      return;
    end if;

    v_token := pkg_vpos_token.token_confirmacion_valido(v_cfg.clave_privada, v_c.shop_process_id, v_c.monto_texto,
                                                        nvl(v_c.moneda, 'PYG'), v_c.token);
    pkg_pago_online.recibir_confirmacion(
      p_id_config => v_cfg.id_config, p_shop_process_id => v_c.shop_process_id, p_response => v_c.response,
      p_codigo_respuesta => v_c.codigo, p_monto_gs => v_c.monto, p_moneda => nvl(v_c.moneda, 'PYG'),
      p_codigo_autorizacion => v_c.autorizacion, p_numero_ticket => v_c.ticket,
      p_descripcion_respuesta => v_c.descripcion, p_tipo_medio => v_c.tipo_medio, p_origen_tarjeta => v_c.origen,
      p_indice_riesgo => v_c.riesgo, p_token_valido => v_token, p_cuerpo => p_cuerpo, p_resultado => v_res);

    if v_token <> 'S' then
      p_http_status := 401;
    elsif v_res = 'IGNORADO' then
      p_http_status := 400;
    else
      p_http_status := 200;
      p_respuesta := pkg_vpos_mensajes.respuesta_confirmacion_ok;
    end if;
  exception
    when others then
      rollback to sp_confirmacion;
      p_http_status := 500;
      p_respuesta := c_error;
  end recibir_confirmacion_bancard;
end pkg_vpos_adaptador;
/
show errors
-- ---- PKG_PROCESO_DIARIO (reemplaza al del script 09; paso 27A) ----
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
-- ---- Verificacion final: no debe quedar ningun objeto invalido ----
begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
select object_type, object_name, status from user_objects where status <> 'VALID';
