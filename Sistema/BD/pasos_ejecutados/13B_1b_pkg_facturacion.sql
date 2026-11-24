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

begin
  for r_objeto in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
