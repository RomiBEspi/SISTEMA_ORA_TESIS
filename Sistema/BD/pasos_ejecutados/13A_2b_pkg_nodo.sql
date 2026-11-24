create or replace package pkg_nodo as
  c_aceptada    constant varchar2(30) := 'ACEPTADA';
  c_repetida_ok constant varchar2(30) := 'REPETIDA_IDEMPOTENTE';
  c_descartada  constant varchar2(30) := 'DESCARTADA';

  -- Recibe una lectura de un nodo. No confirma la transaccion: lo hace quien la llama.
  procedure recibir_lectura(
    p_id_empresa        in  number,
    p_codigo_nodo       in  varchar2,
    p_contador          in  number,
    p_litros_acumulados in  number,
    p_fecha_medicion    in  timestamp,
    p_estado_valvula    in  varchar2 default 'DESCONOCIDA',
    p_rssi_dbm          in  number   default null,
    p_snr_db            in  number   default null,
    p_bateria_mv        in  number   default null,
    p_version_firmware  in  varchar2 default null,
    p_resultado         out varchar2,
    p_motivo            out varchar2,
    p_id_lectura        out number);

  -- Registra un paquete descartado (y la alerta si el nodo existe y el paquete es invalido)
  procedure descartar_paquete(
    p_id_empresa  in number,
    p_codigo_nodo in varchar2,
    p_motivo      in varchar2,
    p_detalle     in varchar2 default null);
end pkg_nodo;
/

create or replace package body pkg_nodo as

  -- Alta o repeticion de una alerta del nodo: hay una sola abierta por tipo y nodo
  procedure alertar(
    p_id_empresa  in number,
    p_id_nodo     in number,
    p_codigo_tipo in varchar2,
    p_id_lectura  in number,
    p_detalle     in varchar2)
  is
    v_id_tipo_alerta number;
  begin
    select id_tipo_alerta into v_id_tipo_alerta from tipo_alerta where codigo = p_codigo_tipo;

    update alerta_nodo
       set ocurrencias  = ocurrencias + 1,
           fecha_ultima = systimestamp,
           detalle      = substrb(p_detalle, 1, 1000)
     where id_nodo = p_id_nodo and id_tipo_alerta = v_id_tipo_alerta and estado <> 'RESUELTA';

    if sql%rowcount = 0 then
      begin
        insert into alerta_nodo (id_empresa, id_nodo, id_tipo_alerta, id_lectura, detalle)
        values (p_id_empresa, p_id_nodo, v_id_tipo_alerta, p_id_lectura, substrb(p_detalle, 1, 1000));
      exception
        when dup_val_on_index then
          update alerta_nodo
             set ocurrencias  = ocurrencias + 1,
                 fecha_ultima = systimestamp
           where id_nodo = p_id_nodo and id_tipo_alerta = v_id_tipo_alerta and estado <> 'RESUELTA';
      end;
    end if;
  end alertar;

  procedure descartar_paquete(
    p_id_empresa  in number,
    p_codigo_nodo in varchar2,
    p_motivo      in varchar2,
    p_detalle     in varchar2 default null)
  is
    v_id_nodo number;
  begin
    pr_auditar(p_id_empresa, 'PAQUETE_NODO', substrb(nvl(p_codigo_nodo, '(sin codigo)'), 1, 58),
               'DESCARTE', p_motivo, null, p_detalle, null, null);

    if p_motivo in ('FORMATO_INVALIDO', 'FIRMA_INVALIDA') and p_codigo_nodo is not null then
      begin
        select id_nodo into v_id_nodo
          from nodo where id_empresa = p_id_empresa and codigo = p_codigo_nodo;
      exception
        when no_data_found then v_id_nodo := null;
      end;
      if v_id_nodo is not null then
        alertar(p_id_empresa, v_id_nodo, 'PAQUETE_INVALIDO', null,
                p_motivo || case when p_detalle is not null then ': ' || p_detalle end);
      end if;
    end if;
  end descartar_paquete;

  procedure recibir_lectura(
    p_id_empresa        in  number,
    p_codigo_nodo       in  varchar2,
    p_contador          in  number,
    p_litros_acumulados in  number,
    p_fecha_medicion    in  timestamp,
    p_estado_valvula    in  varchar2 default 'DESCONOCIDA',
    p_rssi_dbm          in  number   default null,
    p_snr_db            in  number   default null,
    p_bateria_mv        in  number   default null,
    p_version_firmware  in  varchar2 default null,
    p_resultado         out varchar2,
    p_motivo            out varchar2,
    p_id_lectura        out number)
  is
    v_id_nodo      nodo.id_nodo%type;
    v_estado_nodo  nodo.estado%type;
    v_id_tipo_caudalimetro    number;
    v_id_dispositivo      number;
    v_id_calibracion     number;
    v_estado_valvula      varchar2(100) := upper(nvl(p_estado_valvula, 'DESCONOCIDA'));
    v_contador_ya_registrado       boolean := false;
    v_id_lectura_existente        number;
    v_litros_existentes    number;
    v_fecha_medicion_existente     timestamp;
    v_litros_lectura_anterior  number;
    v_consumo_intervalo_l      number;
    v_hubo_reinicio_contador     varchar2(1) := 'N';
    v_id_lectura_siguiente       number;
    v_litros_lectura_siguiente   number;
    v_id_usuario      number;
  begin
    p_resultado  := c_descartada;
    p_motivo     := null;
    p_id_lectura := null;

    -- 1. El nodo existe y esta en servicio (un nodo en falla que vuelve a hablar se recupera)
    begin
      select id_nodo, estado into v_id_nodo, v_estado_nodo
        from nodo where id_empresa = p_id_empresa and codigo = p_codigo_nodo;
    exception
      when no_data_found then
        p_motivo := 'NODO_DESCONOCIDO';
        descartar_paquete(p_id_empresa, p_codigo_nodo, p_motivo, 'Contador ' || p_contador);
        return;
    end;

    if v_estado_nodo not in ('ACTIVO', 'EN_FALLA') then
      p_motivo := 'NODO_NO_ACTIVO';
      descartar_paquete(p_id_empresa, p_codigo_nodo, p_motivo, 'Estado del nodo: ' || v_estado_nodo);
      return;
    end if;

    -- 2. Formato del paquete
    if p_contador is null or p_contador < 0 or p_contador <> trunc(p_contador)
       or p_litros_acumulados is null or p_litros_acumulados < 0
       or p_fecha_medicion is null or p_fecha_medicion > cast(systimestamp as timestamp) + interval '10' minute
       or v_estado_valvula not in ('ABIERTA', 'CERRADA', 'DESCONOCIDA')
       or (p_rssi_dbm is not null and (p_rssi_dbm < -200 or p_rssi_dbm > 0))
       or (p_snr_db is not null and (p_snr_db < -50 or p_snr_db > 50))
       or (p_bateria_mv is not null and (p_bateria_mv < 0 or p_bateria_mv > 10000)) then
      p_motivo := 'FORMATO_INVALIDO';
      descartar_paquete(p_id_empresa, p_codigo_nodo, p_motivo, 'Contador ' || p_contador);
      return;
    end if;

    -- 3. Caudalimetro activo del nodo y su calibracion vigente
    select id_tipo_dispositivo into v_id_tipo_caudalimetro from tipo_dispositivo where codigo = 'CAUDALIMETRO';
    begin
      select id_dispositivo into v_id_dispositivo
        from nodo_dispositivo
       where id_nodo = v_id_nodo and id_tipo_dispositivo = v_id_tipo_caudalimetro and fecha_fin is null;
    exception
      when no_data_found then
        p_motivo := 'SIN_CAUDALIMETRO';
        descartar_paquete(p_id_empresa, p_codigo_nodo, p_motivo, 'Contador ' || p_contador);
        return;
    end;
    begin
      select id_calibracion into v_id_calibracion
        from calibracion where id_dispositivo = v_id_dispositivo and estado = 'VIGENTE';
    exception
      when no_data_found then v_id_calibracion := null;
    end;

    -- 4. Contador repetido: la retransmision identica es normal (se perdio la confirmacion);
    --    el mismo contador con otros valores es un posible ataque
    begin
      select id_lectura, litros_acumulados, fecha_medicion
        into v_id_lectura_existente, v_litros_existentes, v_fecha_medicion_existente
        from lectura where id_nodo = v_id_nodo and contador_mensaje = p_contador;
      v_contador_ya_registrado := true;
    exception
      when no_data_found then v_contador_ya_registrado := false;
    end;
    if v_contador_ya_registrado then
      if v_litros_existentes = p_litros_acumulados and v_fecha_medicion_existente = p_fecha_medicion then
        p_resultado  := c_repetida_ok;
        p_motivo     := 'Retransmision identica: la lectura ya estaba registrada';
        p_id_lectura := v_id_lectura_existente;
      else
        p_motivo := 'CONTADOR_REPETIDO_DISTINTO';
        alertar(p_id_empresa, v_id_nodo, 'REPLAY_DETECTADO', v_id_lectura_existente,
                'Contador ' || p_contador || ' repetido con otros valores');
        descartar_paquete(p_id_empresa, p_codigo_nodo, p_motivo, 'Contador ' || p_contador);
      end if;
      return;
    end if;

    -- 5. Consumo del intervalo respecto de la lectura anterior (por contador).
    --    Si el acumulado baja, el medidor se reinicio: se marca y se toma lo medido desde el reinicio.
    begin
      select litros_acumulados into v_litros_lectura_anterior
        from lectura
       where id_nodo = v_id_nodo
         and contador_mensaje = (select max(contador_mensaje) from lectura
                                  where id_nodo = v_id_nodo and contador_mensaje < p_contador);
    exception
      when no_data_found then v_litros_lectura_anterior := null;
    end;
    if v_litros_lectura_anterior is null then
      v_consumo_intervalo_l := null;
    elsif p_litros_acumulados >= v_litros_lectura_anterior then
      v_consumo_intervalo_l := p_litros_acumulados - v_litros_lectura_anterior;
    else
      v_consumo_intervalo_l  := p_litros_acumulados;
      v_hubo_reinicio_contador := 'S';
    end if;

    -- 6. Se guarda la lectura
    insert into lectura (id_empresa, id_nodo, id_dispositivo, id_calibracion, contador_mensaje,
                         litros_acumulados, consumo_intervalo_l, reinicio_contador, estado_valvula,
                         rssi_dbm, snr_db, bateria_mv, version_firmware, fecha_medicion)
    values (p_id_empresa, v_id_nodo, v_id_dispositivo, v_id_calibracion, p_contador,
            p_litros_acumulados, v_consumo_intervalo_l, v_hubo_reinicio_contador, v_estado_valvula,
            p_rssi_dbm, p_snr_db, p_bateria_mv, p_version_firmware, p_fecha_medicion)
    returning id_lectura into p_id_lectura;

    -- Si llego fuera de orden (lecturas guardadas que el nodo reenvia), se recalcula la siguiente
    begin
      select id_lectura, litros_acumulados into v_id_lectura_siguiente, v_litros_lectura_siguiente
        from lectura
       where id_nodo = v_id_nodo
         and contador_mensaje = (select min(contador_mensaje) from lectura
                                  where id_nodo = v_id_nodo and contador_mensaje > p_contador);
      update lectura
         set consumo_intervalo_l = case when v_litros_lectura_siguiente >= p_litros_acumulados
                                        then v_litros_lectura_siguiente - p_litros_acumulados else v_litros_lectura_siguiente end,
             reinicio_contador   = case when v_litros_lectura_siguiente >= p_litros_acumulados then 'N' else 'S' end
       where id_lectura = v_id_lectura_siguiente;
    exception
      when no_data_found then null;
    end;

    -- 7. El nodo volvio a comunicar: se recupera y se resuelve la alerta de falta de comunicacion
    v_id_usuario := fn_actor_auditoria(p_id_empresa, null);
    if v_estado_nodo = 'EN_FALLA' then
      update nodo set estado = 'ACTIVO', fecha_modificacion = sysdate where id_nodo = v_id_nodo;
    end if;
    update alerta_nodo
       set estado              = 'RESUELTA',
           fecha_resolucion    = systimestamp,
           id_usuario_atencion = v_id_usuario,
           observacion         = 'Resuelta automaticamente: el nodo volvio a comunicar'
     where id_nodo = v_id_nodo and estado <> 'RESUELTA'
       and id_tipo_alerta = (select id_tipo_alerta from tipo_alerta where codigo = 'SIN_COMUNICACION');

    -- 8. Una orden enviada se confirma cuando el nodo informa la valvula en el estado ordenado
    for r_orden_enviada in (select id_orden, tipo, fecha_envio from orden_nodo
               where id_nodo = v_id_nodo and estado = 'ENVIADA') loop
      if p_fecha_medicion >= r_orden_enviada.fecha_envio
         and ((r_orden_enviada.tipo = 'CERRAR' and v_estado_valvula = 'CERRADA')
              or (r_orden_enviada.tipo = 'ABRIR' and v_estado_valvula = 'ABIERTA')) then
        update orden_nodo
           set estado                    = 'CONFIRMADA',
               fecha_confirmacion        = systimestamp,
               estado_valvula_confirmado = v_estado_valvula,
               id_lectura_confirmacion   = p_id_lectura
         where id_orden = r_orden_enviada.id_orden;
      end if;
    end loop;

    p_resultado := c_aceptada;
  end recibir_lectura;

end pkg_nodo;
/

show errors package pkg_nodo
show errors package body pkg_nodo
