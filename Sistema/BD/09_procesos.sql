-- =====================================================================
-- AGUATERA - Archivo 09: procesos de negocio (Paso 13)
-- Ejecutar como AGUATERA, despues del 06. No crea tablas: solo paquetes y vistas.
-- Orden por dependencias:
--   PKG_NODO, PKG_FACTURACION, PKG_PAGOS, PKG_MORA, PKG_CORTE, PKG_PLAN_PAGO,
--   PKG_NOTIFICACION, PKG_PAGO_ONLINE, vistas de reportes, PKG_PROCESO_DIARIO.
-- Es repetible (create or replace). Al final falla si algun objeto quedo invalido.
-- Codigos de error propios: ORA-20070..20074 facturacion, 20080..20083 pagos, 20090..20092 mora,
--   20100..20101 corte, 20110..20113 plan de pago, 20120..20121 notificaciones,
--   20130..20133 pago online, 20140 proceso diario.
-- =====================================================================
set define off
set serveroutput on size unlimited

prompt === PKG_NODO ===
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

prompt === PKG_FACTURACION ===
-- 13B-1: PKG_FACTURACION. Emision de comprobantes mensuales y de cargo de conexion.
-- No confirma la transaccion: lo hace quien lo llama.
-- Errores propios: ORA-20070 .. ORA-20074.

create or replace package pkg_facturacion as
  -- Consumo del periodo en m3 (suma de las lecturas del mes). Si el plan no mide o no hay
  -- lecturas con consumo en el periodo, usa el consumo presunto de la tarifa (p_presunto = 'S').
  procedure consumo_periodo(
    p_id_conexion in  number,
    p_periodo     in  date,
    p_consumo_m3  out number,
    p_presunto    out varchar2);

  -- Tarifa aprobada que rige en el periodo (null si no hay)
  function tarifa_vigente(p_id_empresa number, p_periodo date) return number;

  -- Emite el comprobante mensual de una conexion. Devuelve su id_comprobante.
  function emitir_comprobante(
    p_id_conexion   in number,
    p_periodo       in date,
    p_fecha_emision in timestamp default null) return number;

  -- Emite el comprobante del cargo de conexion (pago unico). Devuelve su id_comprobante.
  function emitir_conexion(
    p_id_conexion   in number,
    p_fecha_emision in timestamp default null) return number;

  -- Emite el periodo para todas las conexiones activas de la prestadora. Repetible: omite
  -- las que ya tienen comprobante del periodo. Una conexion con error no frena a las demas.
  procedure emitir_periodo(
    p_id_empresa    in  number,
    p_periodo       in  date,
    p_fecha_emision in  timestamp default null,
    p_emitidos      out number,
    p_omitidos      out number,
    p_errores       out number,
    p_detalle       out varchar2);
end pkg_facturacion;
/

create or replace package body pkg_facturacion as

  -- Siguiente numero correlativo de la prestadora para el prefijo y periodo (C202609-00001)
  function siguiente_numero(p_id_empresa number, p_prefijo varchar2, p_periodo date) return varchar2 is
    v_prefijo_completo  varchar2(10) := p_prefijo || to_char(p_periodo, 'YYYYMM') || '-';
    v_siguiente_correlativo   number;
    v_empresa_bloqueada number;
  begin
    -- bloquea la fila de la empresa para que dos emisiones simultaneas no repitan numero
    select id_empresa into v_empresa_bloqueada from empresa where id_empresa = p_id_empresa for update;
    select nvl(max(to_number(substr(numero, length(v_prefijo_completo) + 1))), 0) + 1
      into v_siguiente_correlativo
      from comprobante
     where id_empresa = p_id_empresa
       and numero like v_prefijo_completo || '%'
       and regexp_like(substr(numero, length(v_prefijo_completo) + 1), '^[0-9]+$');
    return v_prefijo_completo || lpad(v_siguiente_correlativo, 5, '0');
  end;

  function tarifa_vigente(p_id_empresa number, p_periodo date) return number is
    v_id_tarifa_vigente number;
    v_inicio_periodo date := trunc(p_periodo, 'MM');
    v_fin_periodo    date := add_months(trunc(p_periodo, 'MM'), 1) - 1;
  begin
    select id_tarifa into v_id_tarifa_vigente
      from tarifa
     where id_empresa = p_id_empresa
       and estado in ('VIGENTE', 'REEMPLAZADA')
       and fecha_vigencia_desde <= v_fin_periodo
       and (fecha_vigencia_hasta is null or fecha_vigencia_hasta >= v_inicio_periodo)
     order by fecha_vigencia_desde desc
     fetch first 1 row only;
    return v_id_tarifa_vigente;
  exception
    when no_data_found then return null;
  end;

  procedure consumo_periodo(
    p_id_conexion in  number,
    p_periodo     in  date,
    p_consumo_m3  out number,
    p_presunto    out varchar2)
  is
    v_periodo_inicio date := trunc(p_periodo, 'MM');
    v_id_empresa     number;
    v_cantidad_lecturas       number;
    v_litros_totales  number;
    v_id_tarifa  number;
    v_consumo_presunto_m3 number;
  begin
    select id_empresa into v_id_empresa from conexion where id_conexion = p_id_conexion;

    if fn_plan_incluye(v_id_empresa, 'MEDICION') = 'S' then
      select count(*), nvl(sum(coalesce(l.consumo_corregido_l, l.consumo_intervalo_l)), 0)
        into v_cantidad_lecturas, v_litros_totales
        from lectura l
        join nodo n on n.id_nodo = l.id_nodo
       where n.id_conexion = p_id_conexion
         and l.fecha_medicion >= v_periodo_inicio
         and l.fecha_medicion <  add_months(v_periodo_inicio, 1)
         and coalesce(l.consumo_corregido_l, l.consumo_intervalo_l) is not null;
    else
      v_cantidad_lecturas := 0;
    end if;

    if v_cantidad_lecturas > 0 then
      p_consumo_m3 := round(v_litros_totales / 1000, 3);
      p_presunto   := 'N';
    else
      v_id_tarifa := tarifa_vigente(v_id_empresa, v_periodo_inicio);
      if v_id_tarifa is null then
        p_consumo_m3 := 0;
      else
        select consumo_presunto_m3 into v_consumo_presunto_m3 from tarifa where id_tarifa = v_id_tarifa;
        p_consumo_m3 := v_consumo_presunto_m3;
      end if;
      p_presunto := 'S';
    end if;
  end;

  function emitir_comprobante(
    p_id_conexion   in number,
    p_periodo       in date,
    p_fecha_emision in timestamp default null) return number
  is
    v_periodo_inicio   date := trunc(p_periodo, 'MM');
    v_fecha_emision   timestamp := nvl(p_fecha_emision, cast(systimestamp as timestamp));
    v_id_empresa       number;
    v_id_persona   number;
    v_estado_conexion    conexion.estado%type;
    v_fecha_alta_conexion    date;
    v_comprobantes_existentes    number;
    v_id_tarifa    number;
    v_consumo_base_m3      number;
    v_consumo_m3   number;
    v_consumo_presunto  varchar2(1);
    v_cargo_fijo_gs      number;
    v_cargo_fijo_sujeto_tasa  varchar2(1);
    v_cargo_variable_gs        number;
    v_cargo_variable_sujeto_tasa    varchar2(1);
    v_exceso_m3    number;
    v_subtotal_cargo_fijo_gs  number;
    v_subtotal_variable_gs    number := 0;
    v_monto_total_gs     number;
    v_base_tasa_gs    number;
    v_tasa_porcentaje       number;
    v_tasa_monto_gs      number;
    v_dias_vencimiento      number;
    v_fecha_vencimiento      date;
    v_numero_comprobante    varchar2(30);
    v_id_usuario   number;
    v_id_comprobante        number;
  begin
    begin
      select id_empresa, id_persona, estado, fecha_creacion
        into v_id_empresa, v_id_persona, v_estado_conexion, v_fecha_alta_conexion
        from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20070, 'La conexion no existe');
    end;

    if v_estado_conexion <> 'ACTIVA' or trunc(v_fecha_alta_conexion) >= add_months(v_periodo_inicio, 1) then
      raise_application_error(-20070, 'La conexion no estaba activa en el periodo ' || to_char(v_periodo_inicio, 'YYYY-MM'));
    end if;

    if trunc(v_fecha_emision) < add_months(v_periodo_inicio, 1) then
      raise_application_error(-20071, 'El periodo ' || to_char(v_periodo_inicio, 'YYYY-MM') || ' todavia no cerro');
    end if;

    select count(*) into v_comprobantes_existentes from comprobante
     where id_conexion = p_id_conexion and tipo = 'MENSUAL'
       and periodo = v_periodo_inicio and estado <> 'ANULADO';
    if v_comprobantes_existentes > 0 then
      raise_application_error(-20073, 'La conexion ya tiene comprobante del periodo ' || to_char(v_periodo_inicio, 'YYYY-MM'));
    end if;

    v_id_tarifa := tarifa_vigente(v_id_empresa, v_periodo_inicio);
    if v_id_tarifa is null then
      raise_application_error(-20072, 'No hay tarifa aprobada para el periodo ' || to_char(v_periodo_inicio, 'YYYY-MM'));
    end if;
    select consumo_base_m3 into v_consumo_base_m3 from tarifa where id_tarifa = v_id_tarifa;

    begin
      select tc.valor_gs, t.sujeto_tasa into v_cargo_fijo_gs, v_cargo_fijo_sujeto_tasa
        from tarifa_cargo tc join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
       where tc.id_tarifa = v_id_tarifa and t.codigo = 'CARGO_FIJO';
    exception
      when no_data_found then
        raise_application_error(-20074, 'La tarifa no tiene CARGO_FIJO');
    end;
    begin
      select tc.valor_gs, t.sujeto_tasa into v_cargo_variable_gs, v_cargo_variable_sujeto_tasa
        from tarifa_cargo tc join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
       where tc.id_tarifa = v_id_tarifa and t.codigo = 'CV_AGUA_POTABLE';
    exception
      when no_data_found then v_cargo_variable_gs := null;
    end;

    consumo_periodo(p_id_conexion, v_periodo_inicio, v_consumo_m3, v_consumo_presunto);

    -- El cargo fijo cubre el consumo base; el variable se cobra solo sobre el excedente
    v_exceso_m3   := greatest(v_consumo_m3 - v_consumo_base_m3, 0);
    v_subtotal_cargo_fijo_gs := round(1 * v_cargo_fijo_gs, 0);
    if v_cargo_variable_gs is not null and v_exceso_m3 > 0 then
      v_subtotal_variable_gs := round(v_exceso_m3 * v_cargo_variable_gs, 0);
    end if;
    v_monto_total_gs  := v_subtotal_cargo_fijo_gs + v_subtotal_variable_gs;
    v_base_tasa_gs := (case when v_cargo_fijo_sujeto_tasa = 'S' then v_subtotal_cargo_fijo_gs else 0 end)
              + (case when v_cargo_variable_sujeto_tasa = 'S' then v_subtotal_variable_gs else 0 end);

    -- La tasa retributiva forma parte del total cobrado (no se suma): se registra su parte
    v_tasa_porcentaje  := fn_tasa_retributiva(v_id_empresa, trunc(v_fecha_emision));
    v_tasa_monto_gs := round(v_base_tasa_gs * v_tasa_porcentaje / 100, 0);

    -- Vence DIAS_VENCIMIENTO dias despues del cierre del periodo, y nunca con menos
    -- de ese plazo desde la emision (la factura debe recibirse con 10 dias de anticipacion)
    v_dias_vencimiento := fn_parametro(v_id_empresa, 'DIAS_VENCIMIENTO');
    v_fecha_vencimiento := greatest(trunc(v_fecha_emision), add_months(v_periodo_inicio, 1) - 1) + v_dias_vencimiento;

    v_numero_comprobante  := siguiente_numero(v_id_empresa, 'C', v_periodo_inicio);
    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);

    insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo,
                             periodo, consumo_m3, consumo_presunto, monto_total_gs,
                             tasa_retributiva_pct, tasa_retributiva_gs, fecha_emision, fecha_vencimiento)
    values (v_id_empresa, p_id_conexion, v_id_persona, v_id_tarifa, v_id_usuario, v_numero_comprobante, 'MENSUAL',
            v_periodo_inicio, v_consumo_m3, v_consumo_presunto, v_monto_total_gs, v_tasa_porcentaje, v_tasa_monto_gs, v_fecha_emision, v_fecha_vencimiento)
    returning id_comprobante into v_id_comprobante;

    insert into detalle_comprobante (id_empresa, id_comprobante, concepto, descripcion, cantidad,
                                     precio_unitario_gs, subtotal_gs)
    values (v_id_empresa, v_id_comprobante, 'CARGO_FIJO',
            'Cargo fijo mensual (incluye ' || to_char(v_consumo_base_m3) || ' m3)', 1, v_cargo_fijo_gs, v_subtotal_cargo_fijo_gs);

    if v_subtotal_variable_gs > 0 then
      insert into detalle_comprobante (id_empresa, id_comprobante, concepto, descripcion, cantidad,
                                       precio_unitario_gs, subtotal_gs)
      values (v_id_empresa, v_id_comprobante, 'CV_AGUA_POTABLE',
              'Consumo excedente sobre ' || to_char(v_consumo_base_m3) || ' m3', v_exceso_m3, v_cargo_variable_gs, v_subtotal_variable_gs);
    end if;

    return v_id_comprobante;
  end emitir_comprobante;

  function emitir_conexion(
    p_id_conexion   in number,
    p_fecha_emision in timestamp default null) return number
  is
    v_fecha_emision  timestamp := nvl(p_fecha_emision, cast(systimestamp as timestamp));
    v_periodo_inicio  date := trunc(cast(v_fecha_emision as date), 'MM');
    v_id_empresa      number;
    v_id_persona  number;
    v_estado_conexion   conexion.estado%type;
    v_comprobantes_existentes   number;
    v_id_tarifa   number;
    v_cargo_conexion_gs    number;
    v_dias_vencimiento     number;
    v_numero_comprobante   varchar2(30);
    v_id_usuario  number;
    v_id_comprobante       number;
  begin
    begin
      select id_empresa, id_persona, estado into v_id_empresa, v_id_persona, v_estado_conexion
        from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20070, 'La conexion no existe');
    end;
    if v_estado_conexion = 'INACTIVA' then
      raise_application_error(-20070, 'La conexion esta inactiva');
    end if;

    select count(*) into v_comprobantes_existentes from comprobante
     where id_conexion = p_id_conexion and tipo = 'CONEXION' and estado <> 'ANULADO';
    if v_comprobantes_existentes > 0 then
      raise_application_error(-20073, 'La conexion ya tiene su comprobante de cargo de conexion');
    end if;

    v_id_tarifa := tarifa_vigente(v_id_empresa, trunc(cast(v_fecha_emision as date)));
    if v_id_tarifa is null then
      raise_application_error(-20072, 'No hay tarifa aprobada a la fecha de emision');
    end if;
    begin
      select tc.valor_gs into v_cargo_conexion_gs
        from tarifa_cargo tc join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
       where tc.id_tarifa = v_id_tarifa and t.codigo = 'CARGO_CONEXION';
    exception
      when no_data_found then
        raise_application_error(-20074, 'La tarifa no tiene CARGO_CONEXION');
    end;

    v_dias_vencimiento    := fn_parametro(v_id_empresa, 'DIAS_VENCIMIENTO');
    v_numero_comprobante  := siguiente_numero(v_id_empresa, 'X', v_periodo_inicio);
    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);

    insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo,
                             periodo, consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
    values (v_id_empresa, p_id_conexion, v_id_persona, v_id_tarifa, v_id_usuario, v_numero_comprobante, 'CONEXION',
            v_periodo_inicio, 0, round(v_cargo_conexion_gs, 0), v_fecha_emision, trunc(cast(v_fecha_emision as date)) + v_dias_vencimiento)
    returning id_comprobante into v_id_comprobante;

    insert into detalle_comprobante (id_empresa, id_comprobante, concepto, descripcion, cantidad,
                                     precio_unitario_gs, subtotal_gs)
    values (v_id_empresa, v_id_comprobante, 'CARGO_CONEXION', 'Cargo por conexion domiciliaria (pago unico)', 1, v_cargo_conexion_gs, round(v_cargo_conexion_gs, 0));

    return v_id_comprobante;
  end emitir_conexion;

  procedure emitir_periodo(
    p_id_empresa    in  number,
    p_periodo       in  date,
    p_fecha_emision in  timestamp default null,
    p_emitidos      out number,
    p_omitidos      out number,
    p_errores       out number,
    p_detalle       out varchar2)
  is
    v_id_comprobante number;
  begin
    p_emitidos := 0;
    p_omitidos := 0;
    p_errores  := 0;
    p_detalle  := null;

    for r_conexion in (select id_conexion, codigo from conexion
               where id_empresa = p_id_empresa and estado = 'ACTIVA'
               order by id_conexion) loop
      savepoint sp_conexion;
      begin
        v_id_comprobante := emitir_comprobante(r_conexion.id_conexion, p_periodo, p_fecha_emision);
        p_emitidos := p_emitidos + 1;
      exception
        when others then
          rollback to sp_conexion;
          if sqlcode = -20073 then
            p_omitidos := p_omitidos + 1;
          else
            p_errores := p_errores + 1;
            if length(nvl(p_detalle, '')) < 3500 then
              p_detalle := p_detalle || r_conexion.codigo || ': ' || substr(sqlerrm, 1, 150) || chr(10);
            end if;
          end if;
      end;
    end loop;
  end emitir_periodo;

end pkg_facturacion;
/

show errors package pkg_facturacion
show errors package body pkg_facturacion

prompt === PKG_PAGOS ===
-- 13C-1: PKG_PAGOS. Registro de pagos, imputacion con el orden legal, saldo a favor y anulacion.
-- No confirma la transaccion: lo hace quien lo llama.
-- Errores propios: ORA-20080 .. ORA-20084.
--
-- Orden de imputacion (Reglamento de Calidad, art. 78 inc. 5):
--   1) entre comprobantes: primero el mas antiguo (la deuda en mora se cancela antes que la factura nueva);
--   2) dentro de un comprobante: primero la tasa retributiva ("impuestos y tasas"), luego los demas conceptos;
--   3) lo que sobra queda como saldo a favor y se aplica al siguiente comprobante que se emita.

create or replace package pkg_pagos as
  -- Registra un pago de una conexion. EFECTIVO nace confirmado y recibe un numero de recibo si no
  -- se informa referencia. PASARELA nace pendiente y exige referencia externa. No lo aplica.
  function registrar_pago(
    p_id_conexion        in number,
    p_monto_gs           in number,
    p_medio_pago         in varchar2 default 'EFECTIVO',
    p_referencia_externa in varchar2 default null,
    p_observacion        in varchar2 default null) return number;

  -- Confirma un pago pendiente (por ejemplo, la confirmacion de la pasarela)
  procedure confirmar_pago(p_id_pago in number);

  -- Aplica el pago confirmado a los comprobantes con saldo, del mas antiguo al mas nuevo.
  procedure imputar_pago(
    p_id_pago          in  number,
    p_aplicado_gs      out number,
    p_saldo_a_favor_gs out number);

  -- Aplica el saldo a favor de la conexion a los comprobantes con saldo (origen SALDO_FAVOR)
  procedure aplicar_saldo_a_favor(
    p_id_conexion in  number,
    p_aplicado_gs out number);

  -- Anula un pago: revierte sus aplicaciones y reabre los comprobantes que dejan de estar pagados
  procedure anular_pago(p_id_pago in number, p_motivo in varchar2);

  -- Deuda total de la conexion (suma de los saldos de sus comprobantes no anulados)
  function deuda_conexion(p_id_conexion in number) return number;
end pkg_pagos;
/

create or replace package body pkg_pagos as

  -- Numero de recibo correlativo por prestadora y mes: REC202611-00001
  function siguiente_recibo(p_id_empresa number) return varchar2 is
    v_prefijo_recibo          varchar2(20) := 'REC' || to_char(sysdate, 'YYYYMM') || '-';
    v_siguiente_correlativo   number;
    v_empresa_bloqueada       number;
  begin
    select id_empresa into v_empresa_bloqueada from empresa where id_empresa = p_id_empresa for update;
    select nvl(max(to_number(substr(referencia_externa, length(v_prefijo_recibo) + 1))), 0) + 1
      into v_siguiente_correlativo
      from pago
     where id_empresa = p_id_empresa
       and referencia_externa like v_prefijo_recibo || '%'
       and regexp_like(substr(referencia_externa, length(v_prefijo_recibo) + 1), '^[0-9]+$');
    return v_prefijo_recibo || lpad(v_siguiente_correlativo, 5, '0');
  end;

  -- Aplica lo que le queda al pago a los comprobantes con saldo (privado)
  procedure aplicar_disponible(
    p_id_pago     in  number,
    p_origen      in  varchar2,
    p_aplicado_gs out number)
  is
    v_id_empresa              number;
    v_id_conexion             number;
    v_estado_pago             pago.estado%type;
    v_monto_pago_gs           number;
    v_aplicado_previo_gs      number;
    v_disponible_gs           number;
    v_id_usuario              number;
    v_saldo_comprobante_gs    number;
    v_monto_a_aplicar_gs      number;
    v_tasa_ya_aplicada_gs     number;
    v_tasa_pendiente_gs       number;
    v_tasa_a_aplicar_gs       number;
  begin
    p_aplicado_gs := 0;

    select id_empresa, id_conexion, estado, monto_gs
      into v_id_empresa, v_id_conexion, v_estado_pago, v_monto_pago_gs
      from pago where id_pago = p_id_pago for update;

    if v_estado_pago <> 'CONFIRMADO' then
      raise_application_error(-20081, 'Solo se aplican pagos confirmados (estado actual: ' || v_estado_pago || ')');
    end if;

    select nvl(sum(monto_aplicado_gs), 0) into v_aplicado_previo_gs
      from pago_aplicacion where id_pago = p_id_pago and estado = 'VIGENTE';
    v_disponible_gs := v_monto_pago_gs - v_aplicado_previo_gs;
    v_id_usuario    := fn_actor_auditoria(v_id_empresa, null);

    for r_comprobante in (
      select c.id_comprobante, c.tasa_retributiva_gs
        from comprobante c
       where c.id_conexion = v_id_conexion
         and c.estado <> 'ANULADO'
         and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
         and not exists (select 1 from pago_aplicacion a
                          where a.id_pago = p_id_pago and a.id_comprobante = c.id_comprobante)
       order by c.fecha_vencimiento, c.id_comprobante)
    loop
      exit when v_disponible_gs <= 0;

      v_saldo_comprobante_gs := fn_saldo_comprobante(r_comprobante.id_comprobante);
      v_monto_a_aplicar_gs   := least(v_disponible_gs, v_saldo_comprobante_gs);

      -- La tasa retributiva se cobra primero ("impuestos y tasas")
      select nvl(sum(monto_tasa_gs), 0) into v_tasa_ya_aplicada_gs
        from pago_aplicacion
       where id_comprobante = r_comprobante.id_comprobante and estado = 'VIGENTE';
      v_tasa_pendiente_gs := greatest(r_comprobante.tasa_retributiva_gs - v_tasa_ya_aplicada_gs, 0);
      v_tasa_a_aplicar_gs := least(v_monto_a_aplicar_gs, v_tasa_pendiente_gs);

      insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante,
                                   monto_aplicado_gs, monto_tasa_gs, origen, id_usuario)
      values (v_id_empresa, v_id_conexion, p_id_pago, r_comprobante.id_comprobante,
              v_monto_a_aplicar_gs, v_tasa_a_aplicar_gs, p_origen, v_id_usuario);

      if v_monto_a_aplicar_gs >= v_saldo_comprobante_gs then
        update comprobante set estado = 'PAGADO' where id_comprobante = r_comprobante.id_comprobante;
      end if;

      v_disponible_gs := v_disponible_gs - v_monto_a_aplicar_gs;
      p_aplicado_gs   := p_aplicado_gs + v_monto_a_aplicar_gs;
    end loop;
  end aplicar_disponible;

  function registrar_pago(
    p_id_conexion        in number,
    p_monto_gs           in number,
    p_medio_pago         in varchar2 default 'EFECTIVO',
    p_referencia_externa in varchar2 default null,
    p_observacion        in varchar2 default null) return number
  is
    v_id_empresa   number;
    v_referencia   pago.referencia_externa%type := p_referencia_externa;
    v_id_usuario   number;
    v_id_pago      number;
  begin
    begin
      select id_empresa into v_id_empresa from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20080, 'La conexion no existe');
    end;

    if p_monto_gs is null or p_monto_gs <= 0 or p_monto_gs <> trunc(p_monto_gs) then
      raise_application_error(-20080, 'El monto debe ser un entero de guaranies mayor que cero');
    end if;
    if p_medio_pago is null or p_medio_pago not in ('EFECTIVO', 'PASARELA') then
      raise_application_error(-20080, 'Medio de pago invalido: ' || p_medio_pago);
    end if;
    if p_medio_pago = 'PASARELA' and v_referencia is null then
      raise_application_error(-20083, 'Un pago por pasarela requiere la referencia externa');
    end if;
    if p_medio_pago = 'EFECTIVO' and v_referencia is null then
      v_referencia := siguiente_recibo(v_id_empresa);
    end if;

    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);

    begin
      insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa,
                        estado, fecha_confirmacion, observacion)
      values (v_id_empresa, p_id_conexion, v_id_usuario, p_monto_gs, p_medio_pago, v_referencia,
              case p_medio_pago when 'EFECTIVO' then 'CONFIRMADO' else 'PENDIENTE' end,
              case p_medio_pago when 'EFECTIVO' then cast(systimestamp as timestamp) end,
              p_observacion)
      returning id_pago into v_id_pago;
    exception
      when dup_val_on_index then
        raise_application_error(-20082, 'Ya existe un pago con la referencia ' || v_referencia);
    end;

    return v_id_pago;
  end registrar_pago;

  procedure confirmar_pago(p_id_pago in number) is
    v_estado_pago pago.estado%type;
  begin
    begin
      select estado into v_estado_pago from pago where id_pago = p_id_pago for update;
    exception
      when no_data_found then
        raise_application_error(-20080, 'El pago no existe');
    end;
    if v_estado_pago <> 'PENDIENTE' then
      raise_application_error(-20081, 'Solo se confirma un pago pendiente (estado actual: ' || v_estado_pago || ')');
    end if;
    update pago set estado = 'CONFIRMADO', fecha_confirmacion = systimestamp where id_pago = p_id_pago;
  end confirmar_pago;

  procedure imputar_pago(
    p_id_pago          in  number,
    p_aplicado_gs      out number,
    p_saldo_a_favor_gs out number)
  is
    v_monto_pago_gs      number;
    v_total_aplicado_gs  number;
  begin
    aplicar_disponible(p_id_pago, 'DIRECTA', p_aplicado_gs);
    select monto_gs into v_monto_pago_gs from pago where id_pago = p_id_pago;
    select nvl(sum(monto_aplicado_gs), 0) into v_total_aplicado_gs
      from pago_aplicacion where id_pago = p_id_pago and estado = 'VIGENTE';
    p_saldo_a_favor_gs := v_monto_pago_gs - v_total_aplicado_gs;
  exception
    when no_data_found then
      raise_application_error(-20080, 'El pago no existe');
  end imputar_pago;

  procedure aplicar_saldo_a_favor(
    p_id_conexion in  number,
    p_aplicado_gs out number)
  is
    v_aplicado_pago_gs number;
  begin
    p_aplicado_gs := 0;
    for r_pago in (
      select p.id_pago
        from pago p
       where p.id_conexion = p_id_conexion
         and p.estado = 'CONFIRMADO'
         and p.monto_gs > nvl((select sum(a.monto_aplicado_gs) from pago_aplicacion a
                                where a.id_pago = p.id_pago and a.estado = 'VIGENTE'), 0)
       order by p.fecha_pago, p.id_pago)
    loop
      aplicar_disponible(r_pago.id_pago, 'SALDO_FAVOR', v_aplicado_pago_gs);
      p_aplicado_gs := p_aplicado_gs + v_aplicado_pago_gs;
    end loop;
  end aplicar_saldo_a_favor;

  procedure anular_pago(p_id_pago in number, p_motivo in varchar2) is
    v_id_empresa   number;
    v_id_conexion  number;
    v_estado_pago  pago.estado%type;
    v_id_usuario   number;
  begin
    if trim(p_motivo) is null then
      raise_application_error(-20080, 'La anulacion requiere un motivo');
    end if;

    begin
      select id_empresa, id_conexion, estado into v_id_empresa, v_id_conexion, v_estado_pago
        from pago where id_pago = p_id_pago for update;
    exception
      when no_data_found then
        raise_application_error(-20080, 'El pago no existe');
    end;
    if v_estado_pago not in ('PENDIENTE', 'CONFIRMADO') then
      raise_application_error(-20081, 'No se anula un pago en estado ' || v_estado_pago);
    end if;

    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);

    update pago_aplicacion
       set estado = 'REVERTIDA', fecha_reversion = systimestamp,
           motivo_reversion = p_motivo, id_usuario_reversion = v_id_usuario
     where id_pago = p_id_pago and estado = 'VIGENTE';

    -- Los comprobantes que ya no estan cubiertos vuelven a deber
    update comprobante c
       set estado = case when c.fecha_vencimiento < trunc(sysdate) then 'VENCIDO' else 'EMITIDO' end
     where c.id_conexion = v_id_conexion
       and c.estado = 'PAGADO'
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante);

    update pago
       set estado = 'ANULADO', motivo_anulacion = p_motivo,
           id_usuario_anulacion = v_id_usuario, fecha_anulacion = systimestamp
     where id_pago = p_id_pago;
  end anular_pago;

  function deuda_conexion(p_id_conexion in number) return number is
    v_deuda_gs number;
  begin
    select nvl(sum(c.monto_total_gs - fn_aplicado_comprobante(c.id_comprobante)), 0)
      into v_deuda_gs
      from comprobante c
     where c.id_conexion = p_id_conexion and c.estado <> 'ANULADO';
    return v_deuda_gs;
  end deuda_conexion;

end pkg_pagos;
/

show errors package pkg_pagos
show errors package body pkg_pagos

prompt === PKG_MORA ===
-- 13D-1: PKG_MORA. Vencimiento de comprobantes, estado de mora, aviso previo de corte e intimacion.
-- No confirma la transaccion: lo hace quien lo llama (el job diario, mas adelante).
-- Errores propios: ORA-20090 .. ORA-20092.
--
-- Flujo:
--   1) actualizar_mora: los comprobantes vencidos sin pagar pasan a VENCIDO, se registra el evento MORA
--      y la conexion pasa a EN_MORA.
--   2) generar_avisos_corte: con DIAS_MORA_CORTE dias de mora (92 por defecto) se registra el AVISO_CORTE.
--   3) emitir_intimacion / registrar_notificacion_intimacion: el administrador envia el telegrama colacionado
--      (o nota) y registra su constancia y su notificacion. El plazo corre en dias habiles.
--   4) regularizar_conexiones: si la deuda se cancela, se cierra la intimacion y la conexion vuelve a ACTIVO.

create or replace package pkg_mora as
  -- Deuda vencida y sin cubrir (ni pago ni plan de pago vigente y al dia) de una conexion
  function deuda_vencida_gs(p_id_conexion in number) return number;

  procedure actualizar_mora(
    p_id_empresa            in  number,
    p_comprobantes_vencidos out number,
    p_eventos_mora          out number,
    p_conexiones_en_mora    out number);

  procedure generar_avisos_corte(
    p_id_empresa in  number,
    p_avisos     out number);

  -- Emite la intimacion previa al corte. p_fecha_emision permite registrar una intimacion enviada antes.
  function emitir_intimacion(
    p_id_conexion       in number,
    p_medio             in varchar2,
    p_numero_constancia in varchar2,
    p_fecha_emision     in date default null) return number;

  procedure registrar_notificacion_intimacion(
    p_id_intimacion      in number,
    p_fecha_notificacion in date,
    p_fecha_recepcion    in date default null);

  -- Ultimo dia del plazo de la intimacion (dias habiles, o la prorroga si es posterior)
  function fecha_limite_intimacion(p_id_intimacion in number) return date;

  procedure regularizar_conexiones(
    p_id_empresa               in  number,
    p_conexiones_normalizadas  out number,
    p_intimaciones_cerradas    out number);
end pkg_mora;
/

create or replace package body pkg_mora as

  function deuda_vencida_gs(p_id_conexion in number) return number is
    v_deuda_gs number;
  begin
    select nvl(sum(c.monto_total_gs - fn_aplicado_comprobante(c.id_comprobante)), 0)
      into v_deuda_gs
      from comprobante c
     where c.id_conexion = p_id_conexion
       and c.estado <> 'ANULADO'
       and c.fecha_vencimiento < trunc(sysdate)
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
       and fn_plan_cubre(c.id_comprobante) = 0;
    return v_deuda_gs;
  end deuda_vencida_gs;

  procedure actualizar_mora(
    p_id_empresa            in  number,
    p_comprobantes_vencidos out number,
    p_eventos_mora          out number,
    p_conexiones_en_mora    out number)
  is
    v_id_usuario number := fn_actor_auditoria(p_id_empresa, null);
  begin
    p_comprobantes_vencidos := 0;
    p_eventos_mora          := 0;
    p_conexiones_en_mora    := 0;

    -- 1. Comprobantes emitidos cuyo vencimiento paso y siguen con saldo
    update comprobante c
       set estado = 'VENCIDO'
     where c.id_empresa = p_id_empresa
       and c.estado = 'EMITIDO'
       and c.fecha_vencimiento < trunc(sysdate)
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante);
    p_comprobantes_vencidos := sql%rowcount;

    -- 2. Un evento MORA por comprobante vencido y sin cubrir (no se repite)
    for r_comprobante in (
      select c.id_comprobante, c.id_conexion, trunc(sysdate) - c.fecha_vencimiento as dias_mora
        from comprobante c
       where c.id_empresa = p_id_empresa
         and c.estado = 'VENCIDO'
         and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
         and fn_plan_cubre(c.id_comprobante) = 0
         and not exists (select 1 from evento_servicio e
                          where e.id_comprobante = c.id_comprobante and e.tipo = 'MORA'))
    loop
      insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado,
                                   medio, dias_mora, fecha_ejecucion)
      values (p_id_empresa, r_comprobante.id_conexion, r_comprobante.id_comprobante, v_id_usuario,
              'MORA', 'EJECUTADO', 'AUTOMATICO', r_comprobante.dias_mora, systimestamp);
      p_eventos_mora := p_eventos_mora + 1;
    end loop;

    -- 3. Conexiones activas con deuda vencida sin cubrir pasan a EN_MORA
    update conexion x
       set estado_servicio = 'EN_MORA', fecha_modificacion = sysdate
     where x.id_empresa = p_id_empresa
       and x.estado = 'ACTIVA'
       and x.estado_servicio = 'ACTIVO'
       and deuda_vencida_gs(x.id_conexion) > 0;
    p_conexiones_en_mora := sql%rowcount;
  end actualizar_mora;

  procedure generar_avisos_corte(
    p_id_empresa in  number,
    p_avisos     out number)
  is
    v_id_usuario        number := fn_actor_auditoria(p_id_empresa, null);
    v_dias_mora_corte   number := fn_parametro(p_id_empresa, 'DIAS_MORA_CORTE');
  begin
    p_avisos := 0;

    -- Por conexion en mora: su comprobante sin cubrir mas antiguo, si ya supera los dias de mora del corte
    for r_aviso in (
      select c.id_conexion,
             min(c.id_comprobante) keep (dense_rank first order by c.fecha_vencimiento, c.id_comprobante) as id_comprobante,
             trunc(sysdate) - min(c.fecha_vencimiento) as dias_mora
        from comprobante c
        join conexion x on x.id_conexion = c.id_conexion
       where c.id_empresa = p_id_empresa
         and x.estado_servicio = 'EN_MORA'
         and c.estado <> 'ANULADO'
         and c.fecha_vencimiento < trunc(sysdate)
         and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
         and fn_plan_cubre(c.id_comprobante) = 0
       group by c.id_conexion
      having min(c.fecha_vencimiento) <= trunc(sysdate) - v_dias_mora_corte)
    loop
      declare
        v_avisos_previos number;
      begin
        select count(*) into v_avisos_previos
          from evento_servicio e
         where e.id_conexion = r_aviso.id_conexion
           and e.id_comprobante = r_aviso.id_comprobante
           and e.tipo = 'AVISO_CORTE';
        if v_avisos_previos = 0 then
          insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado,
                                       medio, dias_mora, fecha_ejecucion)
          values (p_id_empresa, r_aviso.id_conexion, r_aviso.id_comprobante, v_id_usuario,
                  'AVISO_CORTE', 'EJECUTADO', 'AUTOMATICO', r_aviso.dias_mora, systimestamp);
          p_avisos := p_avisos + 1;
        end if;
      end;
    end loop;
  end generar_avisos_corte;

  function emitir_intimacion(
    p_id_conexion       in number,
    p_medio             in varchar2,
    p_numero_constancia in varchar2,
    p_fecha_emision     in date default null) return number
  is
    v_id_empresa                number;
    v_id_usuario                number;
    v_intimaciones_abiertas     number;
    v_deuda_acumulada_gs        number;
    v_id_tarifa                 number;
    v_costo_desconexion_gs      number := 0;
    v_costo_reconexion_gs       number := 0;
    v_plazo_dias                number;
    v_id_intimacion             number;
  begin
    begin
      select id_empresa into v_id_empresa from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20091, 'La conexion no existe');
    end;

    select count(*) into v_intimaciones_abiertas
      from intimacion
     where id_conexion = p_id_conexion and estado in ('EMITIDA', 'NOTIFICADA');
    if v_intimaciones_abiertas > 0 then
      raise_application_error(-20090, 'La conexion ya tiene una intimacion abierta');
    end if;

    v_deuda_acumulada_gs := deuda_vencida_gs(p_id_conexion);
    if v_deuda_acumulada_gs <= 0 then
      raise_application_error(-20091, 'La conexion no tiene deuda vencida sin cubrir');
    end if;

    -- Cargos de desconexion y reconexion de la tarifa vigente (cero si la tarifa no los define)
    v_id_tarifa := pkg_facturacion.tarifa_vigente(v_id_empresa, trunc(sysdate));
    if v_id_tarifa is not null then
      select nvl(max(case when t.codigo = 'CARGO_DESCONEXION' then tc.valor_gs end), 0),
             nvl(max(case when t.codigo = 'CARGO_RECONEXION' then tc.valor_gs end), 0)
        into v_costo_desconexion_gs, v_costo_reconexion_gs
        from tarifa_cargo tc join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
       where tc.id_tarifa = v_id_tarifa;
    end if;

    v_plazo_dias := fn_parametro(v_id_empresa, 'DIAS_GRACIA_CORTE');
    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);

    insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia,
                            deuda_acumulada_gs, costo_desconexion_gs, costo_reconexion_gs,
                            plazo_dias, fecha_emision)
    values (v_id_empresa, p_id_conexion, v_id_usuario, p_medio, p_numero_constancia,
            v_deuda_acumulada_gs, round(v_costo_desconexion_gs, 0), round(v_costo_reconexion_gs, 0),
            v_plazo_dias, nvl(p_fecha_emision, trunc(sysdate)))
    returning id_intimacion into v_id_intimacion;

    return v_id_intimacion;
  end emitir_intimacion;

  procedure registrar_notificacion_intimacion(
    p_id_intimacion      in number,
    p_fecha_notificacion in date,
    p_fecha_recepcion    in date default null)
  is
  begin
    update intimacion
       set estado = 'NOTIFICADA',
           fecha_notificacion = p_fecha_notificacion,
           fecha_recepcion = p_fecha_recepcion
     where id_intimacion = p_id_intimacion and estado = 'EMITIDA';
    if sql%rowcount = 0 then
      raise_application_error(-20092, 'Solo se notifica una intimacion que esta emitida');
    end if;
  end registrar_notificacion_intimacion;

  function fecha_limite_intimacion(p_id_intimacion in number) return date is
    v_fecha_limite date;
  begin
    select greatest(fn_fecha_limite(nvl(i.fecha_recepcion, i.fecha_notificacion), i.plazo_dias, i.plazo_tipo),
                    nvl(i.fecha_prorroga, i.fecha_notificacion))
      into v_fecha_limite
      from intimacion i
     where i.id_intimacion = p_id_intimacion and i.fecha_notificacion is not null;
    return v_fecha_limite;
  exception
    when no_data_found then
      return null;
  end fecha_limite_intimacion;

  procedure regularizar_conexiones(
    p_id_empresa               in  number,
    p_conexiones_normalizadas  out number,
    p_intimaciones_cerradas    out number)
  is
  begin
    p_conexiones_normalizadas := 0;
    p_intimaciones_cerradas   := 0;

    -- Intimaciones abiertas de conexiones que ya no deben nada vencido
    for r_intimacion in (
      select i.id_intimacion, i.estado
        from intimacion i
       where i.id_empresa = p_id_empresa
         and i.estado in ('EMITIDA', 'NOTIFICADA')
         and deuda_vencida_gs(i.id_conexion) = 0)
    loop
      if r_intimacion.estado = 'NOTIFICADA' then
        update intimacion set estado = 'REGULARIZADA', motivo_cierre = 'Deuda regularizada'
         where id_intimacion = r_intimacion.id_intimacion;
      else
        update intimacion set estado = 'ANULADA', motivo_cierre = 'Deuda regularizada antes de notificar'
         where id_intimacion = r_intimacion.id_intimacion;
      end if;
      p_intimaciones_cerradas := p_intimaciones_cerradas + 1;
    end loop;

    -- Conexiones en mora que quedaron al dia
    update conexion x
       set estado_servicio = 'ACTIVO', fecha_modificacion = sysdate
     where x.id_empresa = p_id_empresa
       and x.estado_servicio = 'EN_MORA'
       and deuda_vencida_gs(x.id_conexion) = 0;
    p_conexiones_normalizadas := sql%rowcount;
  end regularizar_conexiones;

end pkg_mora;
/

show errors package pkg_mora
show errors package body pkg_mora

prompt === PKG_CORTE ===
-- 13D-3: PKG_CORTE. Corte y reactivacion del servicio, con orden al nodo (plan Estandar) o manual (plan Basico).
-- No confirma la transaccion: lo hace quien lo llama (el job diario, mas adelante).
-- Errores propios: ORA-20100 .. ORA-20101.
--
-- Flujo del corte:
--   programar_cortes  -> evento CORTE pendiente (con orden CERRAR si hay nodo activo, o manual si no)
--   marcar_orden_enviada -> la pasarela local tomo la orden
--   (el nodo confirma con una lectura de valvula CERRADA: PKG_NODO.recibir_lectura)
--   completar_eventos -> el evento queda EJECUTADO y la conexion CORTADO
--   registrar_aviso_erssan -> constancia del aviso al ERSSAN
-- Flujo de la reactivacion: igual, con orden ABRIR, cuando la conexion no debe nada.
-- Las reglas de las tablas siguen mandando: intimacion notificada y plazo vencido, plan de pago al dia, etc.

create or replace package pkg_corte as
  -- Deuda de la conexion sin cubrir (vencida o no), sin contar lo cubierto por un plan de pago al dia
  function deuda_sin_cubrir_gs(p_id_conexion in number) return number;

  procedure programar_cortes(
    p_id_empresa in  number,
    p_cortes     out number,
    p_errores    out number);

  procedure programar_reactivaciones(
    p_id_empresa     in  number,
    p_reactivaciones out number,
    p_errores        out number);

  -- La pasarela local tomo la orden para enviarla al nodo
  procedure marcar_orden_enviada(p_id_orden in number);

  -- Ejecuta un corte o reactivacion MANUAL (sin nodo)
  procedure ejecutar_manual(p_id_evento in number);

  -- Cierra los eventos cuyo nodo confirmo la orden
  procedure completar_eventos(
    p_id_empresa  in  number,
    p_completados out number);

  -- Vence las ordenes que el nodo no confirmo a tiempo (MINUTOS_CONFIRMACION_ORDEN)
  procedure expirar_ordenes(
    p_id_empresa in  number,
    p_expiradas  out number);

  -- El administrador anula un corte pendiente antes de ejecutarse
  procedure anular_corte(p_id_evento in number, p_motivo in varchar2);

  procedure registrar_aviso_erssan(
    p_id_evento          in number,
    p_fecha_notificacion in date,
    p_constancia         in varchar2);
end pkg_corte;
/

create or replace package body pkg_corte as

  function deuda_sin_cubrir_gs(p_id_conexion in number) return number is
    v_deuda_gs number;
  begin
    select nvl(sum(c.monto_total_gs - fn_aplicado_comprobante(c.id_comprobante)), 0)
      into v_deuda_gs
      from comprobante c
     where c.id_conexion = p_id_conexion
       and c.estado <> 'ANULADO'
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
       and fn_plan_cubre(c.id_comprobante) = 0;
    return v_deuda_gs;
  end deuda_sin_cubrir_gs;

  -- Nodo activo de la conexion si el plan de la prestadora mide; null si no hay
  function nodo_activo_de(p_id_empresa number, p_id_conexion number) return number is
    v_id_nodo number;
  begin
    if fn_plan_incluye(p_id_empresa, 'MEDICION') <> 'S' then
      return null;
    end if;
    select id_nodo into v_id_nodo
      from nodo
     where id_conexion = p_id_conexion and estado = 'ACTIVO'
     order by id_nodo desc
     fetch first 1 row only;
    return v_id_nodo;
  exception
    when no_data_found then return null;
  end nodo_activo_de;

  procedure programar_cortes(
    p_id_empresa in  number,
    p_cortes     out number,
    p_errores    out number)
  is
    v_id_usuario     number := fn_actor_auditoria(p_id_empresa, null);
    v_id_nodo        number;
    v_id_evento      number;
    v_dias_mora      number;
  begin
    p_cortes  := 0;
    p_errores := 0;

    for r_candidata in (
      select x.id_conexion, i.id_intimacion,
             (select min(c.id_comprobante) keep (dense_rank first order by c.fecha_vencimiento, c.id_comprobante)
                from comprobante c
               where c.id_conexion = x.id_conexion
                 and c.estado <> 'ANULADO'
                 and c.fecha_vencimiento < trunc(sysdate)
                 and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
                 and fn_plan_cubre(c.id_comprobante) = 0) as id_comprobante
        from conexion x
        join intimacion i on i.id_conexion = x.id_conexion and i.estado = 'NOTIFICADA'
       where x.id_empresa = p_id_empresa
         and x.estado = 'ACTIVA'
         and x.estado_servicio = 'EN_MORA'
         and trunc(sysdate) > pkg_mora.fecha_limite_intimacion(i.id_intimacion)
         and pkg_mora.deuda_vencida_gs(x.id_conexion) > 0
         and not exists (select 1 from evento_servicio e
                          where e.id_conexion = x.id_conexion and e.tipo = 'CORTE' and e.estado = 'PENDIENTE'))
    loop
      savepoint sp_corte;
      begin
        v_id_nodo := nodo_activo_de(p_id_empresa, r_candidata.id_conexion);
        select trunc(sysdate) - fecha_vencimiento into v_dias_mora
          from comprobante where id_comprobante = r_candidata.id_comprobante;

        insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_nodo, id_usuario, tipo,
                                     estado, medio, dias_mora, fecha_programada, detalle)
        values (p_id_empresa, r_candidata.id_conexion, r_candidata.id_comprobante, v_id_nodo, v_id_usuario,
                'CORTE', 'PENDIENTE', case when v_id_nodo is null then 'MANUAL' else 'AUTOMATICO' end,
                v_dias_mora, cast(systimestamp as timestamp), 'Intimacion ' || r_candidata.id_intimacion)
        returning id_evento into v_id_evento;

        if v_id_nodo is not null then
          insert into orden_nodo (id_empresa, id_nodo, id_evento, id_usuario, tipo, origen, contador_orden, estado)
          values (p_id_empresa, v_id_nodo, v_id_evento, v_id_usuario, 'CERRAR', 'AUTOMATICA', 0, 'PENDIENTE');
        end if;
        p_cortes := p_cortes + 1;
      exception
        when others then
          rollback to sp_corte;
          p_errores := p_errores + 1;
      end;
    end loop;
  end programar_cortes;

  procedure programar_reactivaciones(
    p_id_empresa     in  number,
    p_reactivaciones out number,
    p_errores        out number)
  is
    v_id_usuario     number := fn_actor_auditoria(p_id_empresa, null);
    v_id_nodo        number;
    v_id_evento      number;
  begin
    p_reactivaciones := 0;
    p_errores        := 0;

    for r_candidata in (
      select x.id_conexion,
             (select max(c.id_comprobante) from comprobante c
               where c.id_conexion = x.id_conexion and c.estado <> 'ANULADO') as id_comprobante
        from conexion x
       where x.id_empresa = p_id_empresa
         and x.estado = 'ACTIVA'
         and x.estado_servicio = 'CORTADO'
         and deuda_sin_cubrir_gs(x.id_conexion) = 0
         and not exists (select 1 from evento_servicio e
                          where e.id_conexion = x.id_conexion and e.tipo = 'REACTIVACION' and e.estado = 'PENDIENTE'))
    loop
      savepoint sp_reactivacion;
      begin
        v_id_nodo := nodo_activo_de(p_id_empresa, r_candidata.id_conexion);

        insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_nodo, id_usuario, tipo,
                                     estado, medio, fecha_solicitud, detalle)
        values (p_id_empresa, r_candidata.id_conexion, r_candidata.id_comprobante, v_id_nodo, v_id_usuario,
                'REACTIVACION', 'PENDIENTE', case when v_id_nodo is null then 'MANUAL' else 'AUTOMATICO' end,
                cast(systimestamp as timestamp), 'Deuda cancelada')
        returning id_evento into v_id_evento;

        if v_id_nodo is not null then
          insert into orden_nodo (id_empresa, id_nodo, id_evento, id_usuario, tipo, origen, contador_orden, estado)
          values (p_id_empresa, v_id_nodo, v_id_evento, v_id_usuario, 'ABRIR', 'AUTOMATICA', 0, 'PENDIENTE');
        end if;
        p_reactivaciones := p_reactivaciones + 1;
      exception
        when others then
          rollback to sp_reactivacion;
          p_errores := p_errores + 1;
      end;
    end loop;
  end programar_reactivaciones;

  procedure marcar_orden_enviada(p_id_orden in number) is
  begin
    update orden_nodo
       set estado = 'ENVIADA', fecha_envio = cast(systimestamp as timestamp), intentos = intentos + 1
     where id_orden = p_id_orden and estado = 'PENDIENTE';
    if sql%rowcount = 0 then
      raise_application_error(-20101, 'Solo se envia una orden pendiente');
    end if;
  end marcar_orden_enviada;

  procedure ejecutar_manual(p_id_evento in number) is
    v_id_conexion  number;
    v_tipo         evento_servicio.tipo%type;
    v_estado       evento_servicio.estado%type;
    v_medio        evento_servicio.medio%type;
  begin
    begin
      select id_conexion, tipo, estado, medio into v_id_conexion, v_tipo, v_estado, v_medio
        from evento_servicio where id_evento = p_id_evento for update;
    exception
      when no_data_found then
        raise_application_error(-20101, 'El evento no existe');
    end;
    if v_tipo not in ('CORTE', 'REACTIVACION') or v_estado <> 'PENDIENTE' or v_medio <> 'MANUAL' then
      raise_application_error(-20101, 'Solo se ejecuta a mano un corte o reactivacion MANUAL pendiente');
    end if;

    update evento_servicio
       set estado = 'EJECUTADO', fecha_ejecucion = cast(systimestamp as timestamp)
     where id_evento = p_id_evento;
    update conexion
       set estado_servicio = case v_tipo when 'CORTE' then 'CORTADO' else 'ACTIVO' end,
           fecha_modificacion = sysdate
     where id_conexion = v_id_conexion;
  end ejecutar_manual;

  procedure completar_eventos(
    p_id_empresa  in  number,
    p_completados out number)
  is
  begin
    p_completados := 0;
    for r_evento in (
      select e.id_evento, e.tipo, e.id_conexion, o.fecha_confirmacion
        from evento_servicio e
        join orden_nodo o on o.id_evento = e.id_evento and o.estado = 'CONFIRMADA'
       where e.id_empresa = p_id_empresa
         and e.estado = 'PENDIENTE'
         and e.id_nodo is not null
         and e.tipo in ('CORTE', 'REACTIVACION'))
    loop
      update evento_servicio
         set estado = 'EJECUTADO', fecha_ejecucion = r_evento.fecha_confirmacion
       where id_evento = r_evento.id_evento;
      update conexion
         set estado_servicio = case r_evento.tipo when 'CORTE' then 'CORTADO' else 'ACTIVO' end,
             fecha_modificacion = sysdate
       where id_conexion = r_evento.id_conexion;
      p_completados := p_completados + 1;
    end loop;
  end completar_eventos;

  procedure expirar_ordenes(
    p_id_empresa in  number,
    p_expiradas  out number)
  is
    v_minutos_espera  number := fn_parametro(p_id_empresa, 'MINUTOS_CONFIRMACION_ORDEN');
    v_id_tipo_alerta  number;
  begin
    p_expiradas := 0;
    select id_tipo_alerta into v_id_tipo_alerta from tipo_alerta where codigo = 'SIN_CONFIRMACION';

    for r_orden in (
      select o.id_orden, o.id_nodo, o.id_evento, o.tipo
        from orden_nodo o
       where o.id_empresa = p_id_empresa
         and o.estado in ('PENDIENTE', 'ENVIADA')
         and nvl(o.fecha_envio, o.fecha_creacion) < cast(systimestamp as timestamp) - numtodsinterval(v_minutos_espera, 'MINUTE'))
    loop
      update orden_nodo
         set estado = 'EXPIRADA',
             motivo_falla = 'El nodo no confirmo la orden en ' || v_minutos_espera || ' minutos'
       where id_orden = r_orden.id_orden;

      if r_orden.id_evento is not null then
        update evento_servicio
           set estado = 'FALLIDO', detalle = 'La orden ' || r_orden.tipo || ' expiro sin confirmacion del nodo'
         where id_evento = r_orden.id_evento and estado = 'PENDIENTE';
      end if;

      -- Una sola alerta abierta por nodo y tipo
      update alerta_nodo
         set ocurrencias = ocurrencias + 1, fecha_ultima = systimestamp
       where id_nodo = r_orden.id_nodo and id_tipo_alerta = v_id_tipo_alerta and estado <> 'RESUELTA';
      if sql%rowcount = 0 then
        insert into alerta_nodo (id_empresa, id_nodo, id_tipo_alerta, detalle)
        values (p_id_empresa, r_orden.id_nodo, v_id_tipo_alerta,
                'El nodo no confirmo la orden ' || r_orden.tipo || ' a tiempo');
      end if;
      p_expiradas := p_expiradas + 1;
    end loop;
  end expirar_ordenes;

  procedure anular_corte(p_id_evento in number, p_motivo in varchar2) is
    v_id_empresa  number;
    v_tipo        evento_servicio.tipo%type;
    v_estado      evento_servicio.estado%type;
    v_id_usuario  number;
  begin
    if trim(p_motivo) is null then
      raise_application_error(-20100, 'La anulacion del corte requiere un motivo');
    end if;
    begin
      select id_empresa, tipo, estado into v_id_empresa, v_tipo, v_estado
        from evento_servicio where id_evento = p_id_evento for update;
    exception
      when no_data_found then
        raise_application_error(-20100, 'El evento no existe');
    end;
    if v_tipo <> 'CORTE' or v_estado <> 'PENDIENTE' then
      raise_application_error(-20100, 'Solo se anula un corte pendiente');
    end if;

    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);
    update orden_nodo
       set estado = 'FALLIDA', motivo_falla = 'Corte anulado: ' || substr(p_motivo, 1, 200)
     where id_evento = p_id_evento and estado in ('PENDIENTE', 'ENVIADA');
    update evento_servicio
       set estado = 'ANULADO', motivo_anulacion = p_motivo,
           id_usuario_anulacion = v_id_usuario, fecha_anulacion = cast(systimestamp as timestamp)
     where id_evento = p_id_evento;
  end anular_corte;

  procedure registrar_aviso_erssan(
    p_id_evento          in number,
    p_fecha_notificacion in date,
    p_constancia         in varchar2)
  is
  begin
    update evento_servicio
       set fecha_notif_erssan = p_fecha_notificacion, constancia_erssan = p_constancia
     where id_evento = p_id_evento and tipo = 'CORTE' and estado = 'EJECUTADO';
    if sql%rowcount = 0 then
      raise_application_error(-20101, 'El aviso al ERSSAN se registra sobre un corte ejecutado');
    end if;
  end registrar_aviso_erssan;

end pkg_corte;
/

show errors package pkg_corte
show errors package body pkg_corte

prompt === PKG_PLAN_PAGO ===
-- 13E-1: PKG_PLAN_PAGO. Plan de pago para usuarios morosos: entrega inicial y cuotas mensuales.
-- No confirma la transaccion: lo hace quien lo llama.
-- Errores propios: ORA-20110 .. ORA-20113.
--
-- El plan toma la deuda vencida sin cubrir de la conexion, exige una entrega (porcentaje minimo de
-- PLAN_PAGO_ENTREGA_PCT) y reparte el resto en cuotas mensuales (maximo PLAN_PAGO_CUOTAS_MAX).
-- Mientras el plan esta vigente y al dia, la deuda que cubre no cuenta como mora ni permite el corte.
-- Cada cuota se paga con un pago confirmado, que se aplica a los comprobantes en el orden legal.

create or replace package pkg_plan_pago as
  -- Crea el plan y lo deja PENDIENTE (a la espera de la entrega). Sin entrega queda VIGENTE.
  function crear_plan(
    p_id_conexion         in number,
    p_entrega_pct         in number,
    p_cantidad_cuotas     in number,
    p_interes_anual_pct   in number default 0,
    p_fecha_primera_cuota in date   default null,
    p_dias_para_entrega   in number default 7) return number;

  -- Paga la proxima cuota pendiente (primero la entrega) con un pago confirmado y lo aplica
  procedure pagar_cuota(
    p_id_plan_pago in  number,
    p_id_pago      in  number,
    p_tipo         out varchar2,
    p_nro_cuota    out number);

  -- Declara incumplidos los planes vigentes con una cuota vencida sin pagar y
  -- anula los planes pendientes cuya entrega no se pago a tiempo
  procedure verificar_incumplimientos(
    p_id_empresa   in  number,
    p_incumplidos  out number,
    p_anulados     out number);

  -- Anula un plan que todavia no esta vigente
  procedure anular_plan(p_id_plan_pago in number, p_motivo in varchar2);
end pkg_plan_pago;
/

create or replace package body pkg_plan_pago as

  -- Cierra las cuotas que quedaron sin pagar cuando el plan termina antes de cumplirse (privado)
  procedure anular_cuotas_pendientes(p_id_plan_pago number) is
  begin
    update plan_pago_cuota set estado = 'ANULADA'
     where id_plan_pago = p_id_plan_pago and estado = 'PENDIENTE';
  end;

  function crear_plan(
    p_id_conexion         in number,
    p_entrega_pct         in number,
    p_cantidad_cuotas     in number,
    p_interes_anual_pct   in number default 0,
    p_fecha_primera_cuota in date   default null,
    p_dias_para_entrega   in number default 7) return number
  is
    v_id_empresa            number;
    v_id_usuario            number;
    v_deuda_total_gs        number;
    v_entrega_gs            number;
    v_saldo_financiado_gs   number;
    v_tasa_mensual          number;
    v_monto_cuota_gs        number;
    v_monto_ultima_cuota_gs number;
    v_fecha_primera_cuota   date := nvl(p_fecha_primera_cuota, add_months(trunc(sysdate), 1));
    v_id_plan_pago          number;
  begin
    begin
      select id_empresa into v_id_empresa from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20111, 'La conexion no existe');
    end;

    if p_entrega_pct is null or p_entrega_pct < 0 or p_entrega_pct >= 100
       or p_cantidad_cuotas is null or p_cantidad_cuotas < 1 or p_cantidad_cuotas <> trunc(p_cantidad_cuotas) then
      raise_application_error(-20111, 'La entrega debe ser menor al 100 % y las cuotas, un entero de al menos 1');
    end if;

    -- Deuda vencida que no cubre otro plan
    select nvl(sum(c.monto_total_gs - fn_aplicado_comprobante(c.id_comprobante)), 0)
      into v_deuda_total_gs
      from comprobante c
     where c.id_conexion = p_id_conexion
       and c.estado not in ('ANULADO', 'PAGADO')
       and c.fecha_vencimiento < trunc(sysdate)
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
       and not exists (select 1 from plan_pago_comprobante pc
                        where pc.id_comprobante = c.id_comprobante and pc.plan_activo = 'S');
    if v_deuda_total_gs <= 0 then
      raise_application_error(-20111, 'La conexion no tiene deuda vencida para incluir en un plan');
    end if;

    v_entrega_gs          := round(v_deuda_total_gs * p_entrega_pct / 100, 0);
    v_saldo_financiado_gs := v_deuda_total_gs - v_entrega_gs;
    if v_saldo_financiado_gs < p_cantidad_cuotas then
      raise_application_error(-20111, 'El saldo a financiar es menor que la cantidad de cuotas');
    end if;

    -- Cuota: sin interes se reparte el saldo y la ultima absorbe el resto; con interes, cuota francesa
    if nvl(p_interes_anual_pct, 0) = 0 then
      v_monto_cuota_gs        := trunc(v_saldo_financiado_gs / p_cantidad_cuotas);
      v_monto_ultima_cuota_gs := v_saldo_financiado_gs - v_monto_cuota_gs * (p_cantidad_cuotas - 1);
    else
      v_tasa_mensual          := p_interes_anual_pct / 1200;
      v_monto_cuota_gs        := ceil(v_saldo_financiado_gs * v_tasa_mensual
                                      / (1 - power(1 + v_tasa_mensual, -p_cantidad_cuotas)));
      v_monto_ultima_cuota_gs := v_monto_cuota_gs;
    end if;

    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);

    begin
      insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs,
                             saldo_financiado_gs, cantidad_cuotas, interes_anual_pct)
      values (v_id_empresa, p_id_conexion, v_id_usuario, v_deuda_total_gs, p_entrega_pct, v_entrega_gs,
              v_saldo_financiado_gs, p_cantidad_cuotas, nvl(p_interes_anual_pct, 0))
      returning id_plan_pago into v_id_plan_pago;
    exception
      when dup_val_on_index then
        raise_application_error(-20110, 'La conexion ya tiene un plan de pago abierto');
    end;

    insert into plan_pago_comprobante (id_plan_pago, id_comprobante, id_empresa, id_conexion, saldo_incluido_gs)
    select v_id_plan_pago, c.id_comprobante, v_id_empresa, p_id_conexion,
           c.monto_total_gs - fn_aplicado_comprobante(c.id_comprobante)
      from comprobante c
     where c.id_conexion = p_id_conexion
       and c.estado not in ('ANULADO', 'PAGADO')
       and c.fecha_vencimiento < trunc(sysdate)
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
       and not exists (select 1 from plan_pago_comprobante pc
                        where pc.id_comprobante = c.id_comprobante and pc.plan_activo = 'S'
                          and pc.id_plan_pago <> v_id_plan_pago);

    if v_entrega_gs > 0 then
      insert into plan_pago_cuota (id_empresa, id_conexion, id_plan_pago, nro_cuota, tipo, fecha_vencimiento, monto_gs)
      values (v_id_empresa, p_id_conexion, v_id_plan_pago, 0, 'ENTREGA',
              trunc(sysdate) + p_dias_para_entrega, v_entrega_gs);
    end if;

    for v_numero_cuota in 1 .. p_cantidad_cuotas loop
      insert into plan_pago_cuota (id_empresa, id_conexion, id_plan_pago, nro_cuota, tipo, fecha_vencimiento, monto_gs)
      values (v_id_empresa, p_id_conexion, v_id_plan_pago, v_numero_cuota, 'CUOTA',
              add_months(v_fecha_primera_cuota, v_numero_cuota - 1),
              case when v_numero_cuota = p_cantidad_cuotas then v_monto_ultima_cuota_gs else v_monto_cuota_gs end);
    end loop;

    update plan_pago set estado = 'PENDIENTE', fecha_confirmacion = systimestamp
     where id_plan_pago = v_id_plan_pago;

    -- Sin entrega no hay nada que esperar: el plan arranca vigente
    if v_entrega_gs = 0 then
      update plan_pago set estado = 'VIGENTE', fecha_inicio = systimestamp
       where id_plan_pago = v_id_plan_pago;
    end if;

    return v_id_plan_pago;
  end crear_plan;

  procedure pagar_cuota(
    p_id_plan_pago in  number,
    p_id_pago      in  number,
    p_tipo         out varchar2,
    p_nro_cuota    out number)
  is
    v_estado_plan        plan_pago.estado%type;
    v_id_conexion_plan   number;
    v_id_conexion_pago   number;
    v_estado_pago        pago.estado%type;
    v_monto_pago_gs      number;
    v_pagos_de_cuotas    number;
    v_id_cuota_plan      number;
    v_monto_cuota_gs     number;
    v_cuotas_pendientes  number;
    v_aplicado_gs        number;
    v_saldo_a_favor_gs   number;
  begin
    begin
      select estado, id_conexion into v_estado_plan, v_id_conexion_plan
        from plan_pago where id_plan_pago = p_id_plan_pago for update;
    exception
      when no_data_found then
        raise_application_error(-20113, 'El plan de pago no existe');
    end;
    if v_estado_plan not in ('PENDIENTE', 'VIGENTE') then
      raise_application_error(-20113, 'El plan no admite pagos en estado ' || v_estado_plan);
    end if;

    begin
      select id_conexion, estado, monto_gs into v_id_conexion_pago, v_estado_pago, v_monto_pago_gs
        from pago where id_pago = p_id_pago;
    exception
      when no_data_found then
        raise_application_error(-20112, 'El pago no existe');
    end;
    if v_id_conexion_pago <> v_id_conexion_plan or v_estado_pago <> 'CONFIRMADO' then
      raise_application_error(-20112, 'El pago debe estar confirmado y ser de la misma conexion del plan');
    end if;

    select count(*) into v_pagos_de_cuotas from plan_pago_cuota where id_pago = p_id_pago;
    if v_pagos_de_cuotas > 0 then
      raise_application_error(-20112, 'Ese pago ya se uso para pagar una cuota');
    end if;

    -- La entrega es la cuota 0: se paga primero
    begin
      select id_cuota_plan, tipo, nro_cuota, monto_gs
        into v_id_cuota_plan, p_tipo, p_nro_cuota, v_monto_cuota_gs
        from plan_pago_cuota
       where id_plan_pago = p_id_plan_pago and estado = 'PENDIENTE'
       order by nro_cuota
       fetch first 1 row only;
    exception
      when no_data_found then
        raise_application_error(-20113, 'El plan no tiene cuotas pendientes');
    end;
    if v_monto_pago_gs < v_monto_cuota_gs then
      raise_application_error(-20112, 'El pago (' || v_monto_pago_gs || ' Gs.) no alcanza la cuota (' || v_monto_cuota_gs || ' Gs.)');
    end if;

    update plan_pago_cuota
       set estado = 'PAGADA', fecha_pago = trunc(sysdate), id_pago = p_id_pago
     where id_cuota_plan = v_id_cuota_plan;

    if p_tipo = 'ENTREGA' then
      update plan_pago set estado = 'VIGENTE', fecha_inicio = systimestamp where id_plan_pago = p_id_plan_pago;
    else
      select count(*) into v_cuotas_pendientes
        from plan_pago_cuota where id_plan_pago = p_id_plan_pago and estado = 'PENDIENTE';
      if v_cuotas_pendientes = 0 then
        update plan_pago set estado = 'CUMPLIDO', fecha_cierre = systimestamp where id_plan_pago = p_id_plan_pago;
      end if;
    end if;

    pkg_pagos.imputar_pago(p_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);
  end pagar_cuota;

  procedure verificar_incumplimientos(
    p_id_empresa   in  number,
    p_incumplidos  out number,
    p_anulados     out number)
  is
    v_id_usuario number := fn_actor_auditoria(p_id_empresa, null);
  begin
    p_incumplidos := 0;
    p_anulados    := 0;

    for r_plan in (
      select p.id_plan_pago
        from plan_pago p
       where p.id_empresa = p_id_empresa and p.estado = 'VIGENTE'
         and exists (select 1 from plan_pago_cuota q
                      where q.id_plan_pago = p.id_plan_pago and q.estado = 'PENDIENTE'
                        and q.fecha_vencimiento < trunc(sysdate)))
    loop
      update plan_pago
         set estado = 'INCUMPLIDO', fecha_cierre = systimestamp,
             motivo_cierre = 'Cuota vencida sin pagar', id_usuario_cierre = v_id_usuario
       where id_plan_pago = r_plan.id_plan_pago;
      anular_cuotas_pendientes(r_plan.id_plan_pago);
      p_incumplidos := p_incumplidos + 1;
    end loop;

    for r_plan in (
      select p.id_plan_pago
        from plan_pago p
       where p.id_empresa = p_id_empresa and p.estado = 'PENDIENTE'
         and exists (select 1 from plan_pago_cuota q
                      where q.id_plan_pago = p.id_plan_pago and q.tipo = 'ENTREGA' and q.estado = 'PENDIENTE'
                        and q.fecha_vencimiento < trunc(sysdate)))
    loop
      update plan_pago
         set estado = 'ANULADO', fecha_cierre = systimestamp,
             motivo_cierre = 'Entrega no pagada a tiempo', id_usuario_cierre = v_id_usuario
       where id_plan_pago = r_plan.id_plan_pago;
      anular_cuotas_pendientes(r_plan.id_plan_pago);
      p_anulados := p_anulados + 1;
    end loop;
  end verificar_incumplimientos;

  procedure anular_plan(p_id_plan_pago in number, p_motivo in varchar2) is
    v_id_empresa number;
    v_estado     plan_pago.estado%type;
    v_id_usuario number;
  begin
    if trim(p_motivo) is null then
      raise_application_error(-20113, 'La anulacion del plan requiere un motivo');
    end if;
    begin
      select id_empresa, estado into v_id_empresa, v_estado
        from plan_pago where id_plan_pago = p_id_plan_pago for update;
    exception
      when no_data_found then
        raise_application_error(-20113, 'El plan de pago no existe');
    end;
    if v_estado not in ('BORRADOR', 'PENDIENTE') then
      raise_application_error(-20113, 'Solo se anula un plan que todavia no esta vigente (estado actual: ' || v_estado || ')');
    end if;

    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);
    update plan_pago
       set estado = 'ANULADO', fecha_cierre = systimestamp, motivo_cierre = p_motivo, id_usuario_cierre = v_id_usuario
     where id_plan_pago = p_id_plan_pago;
    anular_cuotas_pendientes(p_id_plan_pago);
  end anular_plan;

end pkg_plan_pago;
/

show errors package pkg_plan_pago
show errors package body pkg_plan_pago

prompt === PKG_NOTIFICACION ===
-- 13F-1: PKG_NOTIFICACION. Arma las notificaciones (correo y WhatsApp) a partir de las plantillas de cada prestadora.
-- No confirma la transaccion: lo hace quien lo llama (el job diario, mas adelante).
-- Errores propios: ORA-20120 (datos de la notificacion), ORA-20121 (estado del envio).
--
-- Flujo:
--   1) notificar_comprobante / notificar_pago / notificar_evento arman la notificacion de un hecho concreto.
--      generar_pendientes recorre los hechos recientes que todavia no se notificaron (para el job diario).
--   2) Por cada canal activo (CORREO, WHATSAPP) con plantilla se crea un envio PENDIENTE. Si la persona no tiene
--      correo o telefono, el envio queda OMITIDO. SMS no es canal del sistema (ni en las plantillas ni en las restricciones).
--   3) El proceso externo que envia (correo / WhatsApp) toma los PENDIENTE y reporta con marcar_envio.
--      reintentar_fallidos vuelve a poner en cola los fallidos que no llegaron al maximo de intentos.
-- En los envios por CORREO, la primera linea del mensaje es el asunto y el resto es el cuerpo.

create or replace package pkg_notificacion as
  -- Valores de los marcadores de la plantilla, por ejemplo v('nombre') := 'Ana'
  type t_valores is table of varchar2(500) index by varchar2(30);

  -- Crea la notificacion y sus envios. Es idempotente: el mismo hecho y tipo no se notifica dos veces
  -- (devuelve la notificacion existente).
  function crear(
    p_id_empresa      in number,
    p_id_persona      in number,
    p_codigo_tipo     in varchar2,
    p_entidad_origen  in varchar2,
    p_id_origen       in number,
    p_valores         in t_valores) return number;

  function notificar_comprobante(p_id_comprobante in number) return number;
  function notificar_pago(p_id_pago in number) return number;
  -- MORA -> DEUDA_ACUMULADA; AVISO_CORTE, CORTE y REACTIVACION con su propio tipo. Otros tipos: no notifica (null)
  function notificar_evento(p_id_evento in number) return number;

  procedure generar_pendientes(
    p_id_empresa  in  number,
    p_dias_atras  in  number,
    p_creadas     out number);

  procedure marcar_envio(
    p_id_envio      in number,
    p_estado        in varchar2,
    p_id_proveedor  in varchar2 default null,
    p_error         in varchar2 default null);

  procedure reintentar_fallidos(
    p_id_empresa     in  number,
    p_intentos_max   in  number,
    p_reencolados    out number);
end pkg_notificacion;
/

create or replace package body pkg_notificacion as

  function formato_gs(p_monto number) return varchar2 is
  begin
    return to_char(round(nvl(p_monto, 0)), 'FM999G999G999G990', 'NLS_NUMERIC_CHARACTERS='',.''');
  end;

  function formato_fecha(p_fecha date) return varchar2 is
  begin
    return to_char(p_fecha, 'DD/MM/YYYY');
  end;

  -- Reemplaza cada {{marcador}} por su valor; los marcadores sin valor quedan vacios
  function armar_texto(p_plantilla varchar2, p_valores t_valores) return varchar2 is
    v_texto  varchar2(4000) := p_plantilla;
    v_clave  varchar2(30)   := p_valores.first;
  begin
    while v_clave is not null loop
      v_texto := replace(v_texto, '{{' || v_clave || '}}', p_valores(v_clave));
      v_clave := p_valores.next(v_clave);
    end loop;
    return regexp_replace(v_texto, '\{\{[a-z_]+\}\}', '');
  end;

  function datos_empresa(p_id_empresa number, p_valores in out nocopy t_valores) return boolean is
    v_nombre    empresa.nombre%type;
    v_telefono  empresa.telefono%type;
    v_email     empresa.email%type;
  begin
    select nombre, telefono, email into v_nombre, v_telefono, v_email from empresa where id_empresa = p_id_empresa;
    p_valores('empresa')  := v_nombre;
    p_valores('contacto') := case when v_telefono is not null and v_email is not null then v_telefono || ' / ' || v_email
                                  else nvl(v_telefono, nvl(v_email, v_nombre)) end;
    return true;
  exception
    when no_data_found then return false;
  end;

  function crear(
    p_id_empresa      in number,
    p_id_persona      in number,
    p_codigo_tipo     in varchar2,
    p_entidad_origen  in varchar2,
    p_id_origen       in number,
    p_valores         in t_valores) return number
  is
    v_id_tipo_notificacion  number;
    v_id_notificacion       number;
    v_id_usuario            number;
    v_nombre_persona        varchar2(220);
    v_email_persona         persona.email%type;
    v_telefono_persona      persona.telefono%type;
    v_valores               t_valores := p_valores;
    v_texto                 varchar2(4000);
    v_destino               varchar2(150);
  begin
    begin
      select id_tipo_notificacion into v_id_tipo_notificacion
        from tipo_notificacion where codigo = p_codigo_tipo and estado = 'ACTIVO';
    exception
      when no_data_found then
        raise_application_error(-20120, 'El tipo de notificacion ' || p_codigo_tipo || ' no existe o esta inactivo');
    end;

    begin
      select nombre || ' ' || apellido, email, telefono
        into v_nombre_persona, v_email_persona, v_telefono_persona
        from persona where id_persona = p_id_persona and id_empresa = p_id_empresa;
    exception
      when no_data_found then
        raise_application_error(-20120, 'La persona no existe en esa prestadora');
    end;

    -- El mismo hecho y tipo no se notifica dos veces
    begin
      select min(id_notificacion) into v_id_notificacion
        from notificacion
       where id_empresa = p_id_empresa and id_tipo_notificacion = v_id_tipo_notificacion
         and entidad_origen = p_entidad_origen and id_origen = p_id_origen and id_persona = p_id_persona;
      if v_id_notificacion is not null then
        return v_id_notificacion;
      end if;
    end;

    if not datos_empresa(p_id_empresa, v_valores) then
      raise_application_error(-20120, 'La prestadora no existe');
    end if;
    v_valores('nombre') := v_nombre_persona;
    -- Los valores que mando quien llama prevalecen sobre los de la prestadora
    declare
      v_clave varchar2(30) := p_valores.first;
    begin
      while v_clave is not null loop
        v_valores(v_clave) := p_valores(v_clave);
        v_clave := p_valores.next(v_clave);
      end loop;
    end;

    v_id_usuario := fn_actor_auditoria(p_id_empresa, null);
    insert into notificacion (id_empresa, id_persona, id_tipo_notificacion, id_usuario, entidad_origen, id_origen)
    values (p_id_empresa, p_id_persona, v_id_tipo_notificacion, v_id_usuario, p_entidad_origen, p_id_origen)
    returning id_notificacion into v_id_notificacion;

    for r_plantilla in (
      select canal, asunto, cuerpo
        from plantilla_notificacion
       where id_empresa = p_id_empresa and id_tipo_notificacion = v_id_tipo_notificacion
         and estado = 'ACTIVA' and canal in ('CORREO', 'WHATSAPP'))
    loop
      v_destino := case r_plantilla.canal when 'CORREO' then v_email_persona else v_telefono_persona end;
      v_texto   := armar_texto(r_plantilla.cuerpo, v_valores);
      if r_plantilla.canal = 'CORREO' then
        v_texto := armar_texto(r_plantilla.asunto, v_valores) || chr(10) || v_texto;
      end if;

      insert into notificacion_envio (id_empresa, id_notificacion, canal, destino, mensaje, estado)
      values (p_id_empresa, v_id_notificacion, r_plantilla.canal, v_destino, substr(v_texto, 1, 2000),
              case when v_destino is null then 'OMITIDO' else 'PENDIENTE' end);
    end loop;

    return v_id_notificacion;
  end crear;

  function notificar_comprobante(p_id_comprobante in number) return number is
    v_valores        t_valores;
    v_id_empresa     number;
    v_id_persona     number;
    v_numero         comprobante.numero%type;
    v_periodo        date;
    v_monto_total_gs number;
    v_vencimiento    date;
  begin
    begin
      select id_empresa, id_persona, numero, periodo, monto_total_gs, fecha_vencimiento
        into v_id_empresa, v_id_persona, v_numero, v_periodo, v_monto_total_gs, v_vencimiento
        from comprobante where id_comprobante = p_id_comprobante and estado <> 'ANULADO';
    exception
      when no_data_found then
        raise_application_error(-20120, 'El comprobante no existe o esta anulado');
    end;
    v_valores('numero')      := v_numero;
    v_valores('periodo')     := to_char(v_periodo, 'MM/YYYY');
    v_valores('monto')       := formato_gs(v_monto_total_gs);
    v_valores('vencimiento') := formato_fecha(v_vencimiento);
    return crear(v_id_empresa, v_id_persona, 'COMPROBANTE_EMITIDO', 'COMPROBANTE', p_id_comprobante, v_valores);
  end notificar_comprobante;

  function notificar_pago(p_id_pago in number) return number is
    v_valores        t_valores;
    v_id_empresa     number;
    v_id_conexion    number;
    v_id_persona     number;
    v_monto_gs       number;
    v_estado         pago.estado%type;
    v_referencia     pago.referencia_externa%type;
    v_comprobantes   varchar2(300);
  begin
    begin
      select p.id_empresa, p.id_conexion, c.id_persona, p.monto_gs, p.estado, p.referencia_externa
        into v_id_empresa, v_id_conexion, v_id_persona, v_monto_gs, v_estado, v_referencia
        from pago p join conexion c on c.id_conexion = p.id_conexion
       where p.id_pago = p_id_pago;
    exception
      when no_data_found then
        raise_application_error(-20120, 'El pago no existe');
    end;
    if v_estado <> 'CONFIRMADO' then
      raise_application_error(-20120, 'Solo se notifica un pago confirmado');
    end if;

    select listagg(numero, ', ') within group (order by numero)
      into v_comprobantes
      from (select distinct k.numero
              from pago_aplicacion a join comprobante k on k.id_comprobante = a.id_comprobante
             where a.id_pago = p_id_pago and a.estado = 'VIGENTE');

    v_valores('monto')  := formato_gs(v_monto_gs);
    v_valores('numero') := nvl(v_comprobantes, v_referencia);
    v_valores('saldo')  := formato_gs(pkg_pagos.deuda_conexion(v_id_conexion));
    return crear(v_id_empresa, v_id_persona, 'PAGO_RECIBIDO', 'PAGO', p_id_pago, v_valores);
  end notificar_pago;

  function notificar_evento(p_id_evento in number) return number is
    v_valores        t_valores;
    v_id_empresa     number;
    v_id_conexion    number;
    v_id_persona     number;
    v_id_comprobante number;
    v_tipo_evento    evento_servicio.tipo%type;
    v_estado         evento_servicio.estado%type;
    v_dias_mora      number;
    v_fecha_ejec     date;
    v_codigo_tipo    varchar2(30);
    v_numero         comprobante.numero%type;
    v_vencimiento    date;
  begin
    begin
      select e.id_empresa, e.id_conexion, c.id_persona, e.id_comprobante, e.tipo, e.estado, e.dias_mora,
             cast(e.fecha_ejecucion as date)
        into v_id_empresa, v_id_conexion, v_id_persona, v_id_comprobante, v_tipo_evento, v_estado, v_dias_mora,
             v_fecha_ejec
        from evento_servicio e join conexion c on c.id_conexion = e.id_conexion
       where e.id_evento = p_id_evento;
    exception
      when no_data_found then
        raise_application_error(-20120, 'El evento no existe');
    end;

    if v_estado <> 'EJECUTADO' then
      return null;
    end if;
    v_codigo_tipo := case v_tipo_evento
                       when 'MORA'          then 'DEUDA_ACUMULADA'
                       when 'AVISO_CORTE'   then 'AVISO_CORTE'
                       when 'CORTE'         then 'CORTE'
                       when 'REACTIVACION'  then 'REACTIVACION'
                     end;
    if v_codigo_tipo is null then
      return null;
    end if;

    select numero, fecha_vencimiento into v_numero, v_vencimiento
      from comprobante where id_comprobante = v_id_comprobante;
    v_valores('numero')      := v_numero;
    v_valores('vencimiento') := formato_fecha(v_vencimiento);
    v_valores('dias_mora')   := to_char(v_dias_mora);
    v_valores('fecha')       := formato_fecha(nvl(v_fecha_ejec, trunc(sysdate)));

    if v_codigo_tipo in ('DEUDA_ACUMULADA', 'AVISO_CORTE') then
      v_valores('saldo') := formato_gs(pkg_mora.deuda_vencida_gs(v_id_conexion));
    elsif v_codigo_tipo = 'CORTE' then
      v_valores('saldo') := formato_gs(pkg_corte.deuda_sin_cubrir_gs(v_id_conexion));
    end if;

    -- Fecha desde la que se puede cortar: el plazo de la intimacion corre en dias habiles
    if v_codigo_tipo = 'AVISO_CORTE' then
      v_valores('fecha_corte') := formato_fecha(
        fn_fecha_limite(trunc(sysdate), fn_parametro(v_id_empresa, 'DIAS_GRACIA_CORTE'), 'HABILES') + 1);
    elsif v_codigo_tipo = 'CORTE' then
      v_valores('fecha_corte') := formato_fecha(nvl(v_fecha_ejec, trunc(sysdate)));
    end if;

    return crear(v_id_empresa, v_id_persona, v_codigo_tipo, 'EVENTO_SERVICIO', p_id_evento, v_valores);
  end notificar_evento;

  procedure generar_pendientes(
    p_id_empresa  in  number,
    p_dias_atras  in  number,
    p_creadas     out number)
  is
    v_desde          timestamp := cast(systimestamp as timestamp) - numtodsinterval(p_dias_atras, 'DAY');
    v_id_notificacion number;
  begin
    p_creadas := 0;

    for r_comprobante in (
      select c.id_comprobante from comprobante c
       where c.id_empresa = p_id_empresa and c.tipo = 'MENSUAL' and c.estado <> 'ANULADO'
         and c.fecha_emision >= v_desde
         and not exists (select 1 from notificacion n join tipo_notificacion t on t.id_tipo_notificacion = n.id_tipo_notificacion
                          where n.entidad_origen = 'COMPROBANTE' and n.id_origen = c.id_comprobante
                            and t.codigo = 'COMPROBANTE_EMITIDO'))
    loop
      v_id_notificacion := notificar_comprobante(r_comprobante.id_comprobante);
      p_creadas := p_creadas + 1;
    end loop;

    for r_pago in (
      select p.id_pago from pago p
       where p.id_empresa = p_id_empresa and p.estado = 'CONFIRMADO' and p.fecha_pago >= v_desde
         and not exists (select 1 from notificacion n join tipo_notificacion t on t.id_tipo_notificacion = n.id_tipo_notificacion
                          where n.entidad_origen = 'PAGO' and n.id_origen = p.id_pago and t.codigo = 'PAGO_RECIBIDO'))
    loop
      v_id_notificacion := notificar_pago(r_pago.id_pago);
      p_creadas := p_creadas + 1;
    end loop;

    for r_evento in (
      select e.id_evento from evento_servicio e
       where e.id_empresa = p_id_empresa and e.estado = 'EJECUTADO'
         and e.tipo in ('MORA', 'AVISO_CORTE', 'CORTE', 'REACTIVACION')
         and e.fecha_ejecucion >= v_desde
         and not exists (select 1 from notificacion n where n.entidad_origen = 'EVENTO_SERVICIO' and n.id_origen = e.id_evento))
    loop
      v_id_notificacion := notificar_evento(r_evento.id_evento);
      if v_id_notificacion is not null then
        p_creadas := p_creadas + 1;
      end if;
    end loop;
  end generar_pendientes;

  procedure marcar_envio(
    p_id_envio      in number,
    p_estado        in varchar2,
    p_id_proveedor  in varchar2 default null,
    p_error         in varchar2 default null)
  is
    v_estado_actual  notificacion_envio.estado%type;
  begin
    begin
      select estado into v_estado_actual from notificacion_envio where id_envio = p_id_envio for update;
    exception
      when no_data_found then
        raise_application_error(-20121, 'El envio no existe');
    end;

    if p_estado not in ('ENVIADO', 'ENTREGADO', 'FALLIDO') then
      raise_application_error(-20121, 'El estado del envio debe ser ENVIADO, ENTREGADO o FALLIDO');
    end if;
    if v_estado_actual not in ('PENDIENTE', 'ENVIADO') then
      raise_application_error(-20121, 'Un envio ' || v_estado_actual || ' ya no cambia de estado');
    end if;
    if p_estado = 'FALLIDO' and trim(p_error) is null then
      raise_application_error(-20121, 'Un envio fallido requiere el motivo del error');
    end if;

    update notificacion_envio
       set estado        = p_estado,
           intentos      = intentos + case when v_estado_actual = 'PENDIENTE' then 1 else 0 end,
           id_proveedor  = nvl(p_id_proveedor, id_proveedor),
           error         = case when p_estado = 'FALLIDO' then substr(p_error, 1, 250) else null end,
           fecha_envio   = case when p_estado in ('ENVIADO', 'ENTREGADO') then nvl(fecha_envio, systimestamp) else fecha_envio end,
           fecha_entrega = case when p_estado = 'ENTREGADO' then systimestamp else fecha_entrega end
     where id_envio = p_id_envio;
  end marcar_envio;

  procedure reintentar_fallidos(
    p_id_empresa     in  number,
    p_intentos_max   in  number,
    p_reencolados    out number)
  is
  begin
    update notificacion_envio
       set estado = 'PENDIENTE', error = null
     where id_empresa = p_id_empresa and estado = 'FALLIDO' and intentos < p_intentos_max;
    p_reencolados := sql%rowcount;
  end reintentar_fallidos;

end pkg_notificacion;
/

show errors package pkg_notificacion
show errors package body pkg_notificacion

prompt === PKG_PAGO_ONLINE ===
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

prompt === VISTAS DE REPORTES ===
-- 13H-1: vistas de reportes (solo lectura, sin tablas nuevas).
--   V_MES_EMPRESA        calendario mensual de cada prestadora, desde su primer movimiento hasta el mes actual
--   V_ERSSAN_ANEXO_XVI   informacion comercial mensual (Reglamento de Calidad, Anexo XVI, datos comerciales)
--   V_ERSSAN_ANEXO_XVII  informacion administrativa y financiera mensual (Anexo XVII)
--   V_TASA_RETRIBUTIVA   declaracion jurada: tasa facturada, cobrada, depositada y saldo por depositar
-- Criterios (documentados para la tesis):
--   * El mes de un comprobante es el de su fecha de emision; el de un cobro, el de su fecha de pago.
--   * Las columnas NULL corresponden a datos que el sistema no registra (planta, quimicos, personal, inversion).
--   * La tasa va incluida en el total del comprobante: ventas de agua = total - tasa.

create or replace view v_mes_empresa as
select o.id_empresa, add_months(o.primer_mes, n.n) as mes
  from (select id_empresa, trunc(min(fecha), 'MM') as primer_mes
          from (select id_empresa, cast(fecha_emision as date) as fecha from comprobante
                union all select id_empresa, cast(fecha_pago as date) from pago
                union all select id_empresa, fecha_comprobante from egreso)
         group by id_empresa) o
  join (select level - 1 as n from dual connect by level <= 240) n
    on add_months(o.primer_mes, n.n) <= trunc(sysdate, 'MM');

create or replace view v_erssan_anexo_xvi as
with facturacion as (
  select id_empresa, trunc(cast(fecha_emision as date), 'MM') as mes,
         count(case when consumo_presunto = 'N' and consumo_m3 > 0  then 1 end) as con_micromedicion,
         count(case when consumo_presunto = 'S'                     then 1 end) as sin_micromedicion,
         count(case when consumo_presunto = 'N' and consumo_m3 = 0  then 1 end) as con_medidor_trancado,
         nvl(sum(consumo_m3), 0)                                                  as volumen_facturado_m3,
         nvl(sum(case when consumo_presunto = 'N' then consumo_m3 end), 0)        as volumen_micromedido_m3
    from comprobante
   where tipo = 'MENSUAL' and estado <> 'ANULADO'
   group by id_empresa, trunc(cast(fecha_emision as date), 'MM')
),
cortadas as (
  -- Conexiones cuyo ultimo evento ejecutado hasta fin de mes fue un corte y que no se facturaron ese mes
  select m.id_empresa, m.mes, count(*) as cantidad
    from v_mes_empresa m
    join conexion c on c.id_empresa = m.id_empresa
   where (select e.tipo from evento_servicio e
           where e.id_conexion = c.id_conexion and e.tipo in ('CORTE', 'REACTIVACION')
             and e.estado = 'EJECUTADO' and e.fecha_ejecucion < cast(add_months(m.mes, 1) as timestamp)
           order by e.fecha_ejecucion desc, e.id_evento desc
           fetch first 1 row only) = 'CORTE'
     and not exists (select 1 from comprobante k
                      where k.id_conexion = c.id_conexion and k.tipo = 'MENSUAL' and k.estado <> 'ANULADO'
                        and trunc(cast(k.fecha_emision as date), 'MM') = m.mes)
   group by m.id_empresa, m.mes
)
select m.id_empresa,
       extract(year from m.mes)  as anio,
       extract(month from m.mes) as mes,
       nvl(f.con_micromedicion, 0)    as conexiones_con_micromedicion,
       nvl(f.sin_micromedicion, 0)    as conexiones_directas_sin_micromedicion,
       nvl(f.con_medidor_trancado, 0) as conexiones_medidor_trancado,
       0                              as conexiones_medidor_enterrado,
       nvl(k.cantidad, 0)             as conexiones_cortadas,
       nvl(f.con_micromedicion, 0) + nvl(f.sin_micromedicion, 0) + nvl(f.con_medidor_trancado, 0)
         + nvl(k.cantidad, 0)         as total_conexiones,
       nvl(f.volumen_facturado_m3, 0)   as volumen_total_facturado_m3,
       nvl(f.volumen_micromedido_m3, 0) as volumen_total_micromedido_m3,
       cast(null as number) as conexiones_habilitadas_alcantarillado,
       cast(null as number) as conexiones_facturadas_alcantarillado
  from v_mes_empresa m
  left join facturacion f on f.id_empresa = m.id_empresa and f.mes = m.mes
  left join cortadas    k on k.id_empresa = m.id_empresa and k.mes = m.mes;

create or replace view v_erssan_anexo_xvii as
with facturacion as (
  select id_empresa, trunc(cast(fecha_emision as date), 'MM') as mes,
         sum(monto_total_gs) as facturado_gs,
         sum(case when tipo = 'MENSUAL'  then monto_total_gs - tasa_retributiva_gs else 0 end) as ventas_agua_gs,
         sum(case when tipo = 'CONEXION' then monto_total_gs - tasa_retributiva_gs else 0 end) as otros_ingresos_gs
    from comprobante
   where estado <> 'ANULADO'
   group by id_empresa, trunc(cast(fecha_emision as date), 'MM')
),
cobranza as (
  select id_empresa, trunc(cast(fecha_pago as date), 'MM') as mes, sum(monto_gs) as cobrado_gs
    from pago
   where estado = 'CONFIRMADO'
   group by id_empresa, trunc(cast(fecha_pago as date), 'MM')
),
gastos as (
  select g.id_empresa, trunc(g.fecha_comprobante, 'MM') as mes,
         sum(case when c.codigo = 'ENERGIA_ANDE'                      then g.monto_total_gs else 0 end) as energia_gs,
         sum(case when c.codigo in ('MANO_OBRA', 'INSUMOS_PLOMERIA')  then g.monto_total_gs else 0 end) as conservacion_gs,
         sum(case when c.codigo in ('INSUMOS_OFICINA', 'OTROS')       then g.monto_total_gs else 0 end) as generales_gs
    from egreso g
    join categoria_egreso c on c.id_categoria_egreso = g.id_categoria_egreso
   where g.estado in ('PENDIENTE', 'PAGADO')
   group by g.id_empresa, trunc(g.fecha_comprobante, 'MM')
)
select m.id_empresa,
       extract(year from m.mes)  as anio,
       extract(month from m.mes) as mes,
       cast(null as number) as numero_total_empleados,
       cast(null as number) as servicios_personales_administrativo_gs,
       cast(null as number) as costos_totales_comercializacion_gs,
       nvl(g.conservacion_gs, 0) + nvl(g.energia_gs, 0) + nvl(g.generales_gs, 0) as total_gastos_operaciones_gs,
       cast(null as number) as remuneraciones_ordinarias_gs,
       cast(null as number) as remuneraciones_extraordinarias_gs,
       cast(null as number) as cargas_sociales_gs,
       cast(null as number) as combustibles_lubricantes_gs,
       nvl(g.conservacion_gs, 0) as gastos_conservacion_reparacion_gs,
       cast(null as number) as depreciacion_gs,
       cast(null as number) as productos_quimicos_gs,
       nvl(g.energia_gs, 0)  as energia_electrica_gs,
       nvl(g.generales_gs, 0) as gastos_generales_gs,
       nvl(f.ventas_agua_gs, 0) + nvl(f.otros_ingresos_gs, 0) as total_ingresos_operaciones_gs,
       nvl(f.ventas_agua_gs, 0)    as ventas_de_agua_gs,
       0                           as tasa_alcantarillado_gs,
       nvl(f.otros_ingresos_gs, 0) as otros_ingresos_explotacion_gs,
       nvl(f.facturado_gs, 0)      as cuentas_facturadas_gs,
       nvl(b.cobrado_gs, 0)        as cuentas_cobradas_gs,
       -- Saldo a fin de mes: lo facturado hasta ese mes menos lo aplicado hasta ese mes
       (select nvl(sum(c.monto_total_gs), 0) from comprobante c
         where c.id_empresa = m.id_empresa and c.estado <> 'ANULADO'
           and c.fecha_emision < cast(add_months(m.mes, 1) as timestamp))
       - (select nvl(sum(a.monto_aplicado_gs), 0) from pago_aplicacion a
            join comprobante c on c.id_comprobante = a.id_comprobante
           where a.id_empresa = m.id_empresa and a.estado = 'VIGENTE' and c.estado <> 'ANULADO'
             and a.fecha_aplicacion < cast(add_months(m.mes, 1) as timestamp)) as cuentas_por_cobrar_acumuladas_gs,
       cast(null as number) as inversion_presupuestada_gs,
       cast(null as number) as inversion_realizada_gs
  from v_mes_empresa m
  left join facturacion f on f.id_empresa = m.id_empresa and f.mes = m.mes
  left join cobranza    b on b.id_empresa = m.id_empresa and b.mes = m.mes
  left join gastos      g on g.id_empresa = m.id_empresa and g.mes = m.mes;

create or replace view v_tasa_retributiva as
with facturada as (
  select id_empresa, trunc(cast(fecha_emision as date), 'MM') as mes, sum(tasa_retributiva_gs) as tasa_gs
    from comprobante where estado <> 'ANULADO'
   group by id_empresa, trunc(cast(fecha_emision as date), 'MM')
),
cobrada as (
  select id_empresa, trunc(cast(fecha_aplicacion as date), 'MM') as mes, sum(monto_tasa_gs) as tasa_gs
    from pago_aplicacion where estado = 'VIGENTE'
   group by id_empresa, trunc(cast(fecha_aplicacion as date), 'MM')
),
depositada as (
  select g.id_empresa, trunc(q.fecha_pago, 'MM') as mes, sum(q.monto_gs) as tasa_gs
    from egreso_cuota q
    join egreso g on g.id_egreso = q.id_egreso
    join categoria_egreso c on c.id_categoria_egreso = g.id_categoria_egreso
   where q.estado = 'PAGADA' and c.codigo = 'TASA_ERSSAN'
   group by g.id_empresa, trunc(q.fecha_pago, 'MM')
),
mensual as (
  select m.id_empresa, m.mes,
         nvl(f.tasa_gs, 0) as tasa_facturada_gs,
         nvl(c.tasa_gs, 0) as tasa_cobrada_gs,
         nvl(d.tasa_gs, 0) as tasa_depositada_gs
    from v_mes_empresa m
    left join facturada  f on f.id_empresa = m.id_empresa and f.mes = m.mes
    left join cobrada    c on c.id_empresa = m.id_empresa and c.mes = m.mes
    left join depositada d on d.id_empresa = m.id_empresa and d.mes = m.mes
)
select id_empresa, extract(year from mes) as anio, extract(month from mes) as mes,
       tasa_facturada_gs, tasa_cobrada_gs, tasa_depositada_gs,
       sum(tasa_cobrada_gs - tasa_depositada_gs) over (partition by id_empresa order by mes) as saldo_por_depositar_gs
  from mensual;

prompt === PKG_PROCESO_DIARIO ===
-- 13I-1: PKG_PROCESO_DIARIO. Une los procesos de negocio en una sola corrida diaria por prestadora.
-- ejecutar_empresa no confirma la transaccion (lo hace el llamador); ejecutar_todas confirma por prestadora.
-- Error propio: ORA-20140 (la corrida termino con pasos fallidos; el mensaje los lista).
--
-- Orden de los pasos (cada uno corre aislado: si uno falla se deshace solo ese paso y siguen los demas):
--    1 emision        emite el periodo anterior (repetible: omite lo ya emitido; toma las conexiones nuevas)
--    2 pedidos        vence los pedidos de pago online sin respuesta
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

    -- 2 pedidos de pago online vencidos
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

-- Verificacion final: ningun objeto invalido y todos los paquetes presentes
begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW','PACKAGE','PACKAGE BODY')) loop
    begin
      execute immediate 'alter ' || replace(r_objeto.object_type, ' BODY', '') || ' ' || r_objeto.object_name || ' compile'
                        || case when r_objeto.object_type = 'PACKAGE BODY' then ' body' end;
    exception when others then null;
    end;
  end loop;
end;
/

declare
  v_invalidos number;
  v_paquetes  number;
begin
  select count(*) into v_invalidos from user_objects where status <> 'VALID';
  select count(*) into v_paquetes from user_objects
   where object_type = 'PACKAGE BODY' and status = 'VALID'
     and object_name in ('PKG_NODO','PKG_FACTURACION','PKG_PAGOS','PKG_MORA','PKG_CORTE','PKG_PLAN_PAGO',
                         'PKG_NOTIFICACION','PKG_PAGO_ONLINE','PKG_PROCESO_DIARIO');
  if v_invalidos > 0 or v_paquetes <> 9 then
    raise_application_error(-20999, 'Instalacion incompleta: objetos invalidos=' || v_invalidos || ', paquetes validos=' || v_paquetes || ' de 9');
  end if;
  dbms_output.put_line('09_procesos.sql terminado: 9 paquetes y 4 vistas validos, sin objetos invalidos');
end;
/
