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
    v_pref  varchar2(10) := p_prefijo || to_char(p_periodo, 'YYYYMM') || '-';
    v_sig   number;
    v_dummy number;
  begin
    -- bloquea la fila de la empresa para que dos emisiones simultaneas no repitan numero
    select id_empresa into v_dummy from empresa where id_empresa = p_id_empresa for update;
    select nvl(max(to_number(substr(numero, length(v_pref) + 1))), 0) + 1
      into v_sig
      from comprobante
     where id_empresa = p_id_empresa
       and numero like v_pref || '%'
       and regexp_like(substr(numero, length(v_pref) + 1), '^[0-9]+$');
    return v_pref || lpad(v_sig, 5, '0');
  end;

  function tarifa_vigente(p_id_empresa number, p_periodo date) return number is
    v_id     number;
    v_inicio date := trunc(p_periodo, 'MM');
    v_fin    date := add_months(trunc(p_periodo, 'MM'), 1) - 1;
  begin
    select id_tarifa into v_id
      from tarifa
     where id_empresa = p_id_empresa
       and estado in ('VIGENTE', 'REEMPLAZADA')
       and fecha_vigencia_desde <= v_fin
       and (fecha_vigencia_hasta is null or fecha_vigencia_hasta >= v_inicio)
     order by fecha_vigencia_desde desc
     fetch first 1 row only;
    return v_id;
  exception
    when no_data_found then return null;
  end;

  procedure consumo_periodo(
    p_id_conexion in  number,
    p_periodo     in  date,
    p_consumo_m3  out number,
    p_presunto    out varchar2)
  is
    v_periodo date := trunc(p_periodo, 'MM');
    v_emp     number;
    v_n       number;
    v_litros  number;
    v_tarifa  number;
    v_pres_m3 number;
  begin
    select id_empresa into v_emp from conexion where id_conexion = p_id_conexion;

    if fn_plan_incluye(v_emp, 'MEDICION') = 'S' then
      select count(*), nvl(sum(coalesce(l.consumo_corregido_l, l.consumo_intervalo_l)), 0)
        into v_n, v_litros
        from lectura l
        join nodo n on n.id_nodo = l.id_nodo
       where n.id_conexion = p_id_conexion
         and l.fecha_medicion >= v_periodo
         and l.fecha_medicion <  add_months(v_periodo, 1)
         and coalesce(l.consumo_corregido_l, l.consumo_intervalo_l) is not null;
    else
      v_n := 0;
    end if;

    if v_n > 0 then
      p_consumo_m3 := round(v_litros / 1000, 3);
      p_presunto   := 'N';
    else
      v_tarifa := tarifa_vigente(v_emp, v_periodo);
      if v_tarifa is null then
        p_consumo_m3 := 0;
      else
        select consumo_presunto_m3 into v_pres_m3 from tarifa where id_tarifa = v_tarifa;
        p_consumo_m3 := v_pres_m3;
      end if;
      p_presunto := 'S';
    end if;
  end;

  function emitir_comprobante(
    p_id_conexion   in number,
    p_periodo       in date,
    p_fecha_emision in timestamp default null) return number
  is
    v_periodo   date := trunc(p_periodo, 'MM');
    v_emision   timestamp := nvl(p_fecha_emision, cast(systimestamp as timestamp));
    v_emp       number;
    v_persona   number;
    v_estado    conexion.estado%type;
    v_creada    date;
    v_existe    number;
    v_tarifa    number;
    v_base      number;
    v_consumo   number;
    v_presunto  varchar2(1);
    v_fijo      number;
    v_fijo_suj  varchar2(1);
    v_cv        number;
    v_cv_suj    varchar2(1);
    v_exceso    number;
    v_sub_fijo  number;
    v_sub_cv    number := 0;
    v_total     number;
    v_sujeto    number;
    v_pct       number;
    v_tasa      number;
    v_dias      number;
    v_venc      date;
    v_numero    varchar2(30);
    v_usuario   number;
    v_id        number;
  begin
    begin
      select id_empresa, id_persona, estado, fecha_creacion
        into v_emp, v_persona, v_estado, v_creada
        from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20070, 'La conexion no existe');
    end;

    if v_estado <> 'ACTIVA' or trunc(v_creada) >= add_months(v_periodo, 1) then
      raise_application_error(-20070, 'La conexion no estaba activa en el periodo ' || to_char(v_periodo, 'YYYY-MM'));
    end if;

    if trunc(v_emision) < add_months(v_periodo, 1) then
      raise_application_error(-20071, 'El periodo ' || to_char(v_periodo, 'YYYY-MM') || ' todavia no cerro');
    end if;

    select count(*) into v_existe from comprobante
     where id_conexion = p_id_conexion and tipo = 'MENSUAL'
       and periodo = v_periodo and estado <> 'ANULADO';
    if v_existe > 0 then
      raise_application_error(-20073, 'La conexion ya tiene comprobante del periodo ' || to_char(v_periodo, 'YYYY-MM'));
    end if;

    v_tarifa := tarifa_vigente(v_emp, v_periodo);
    if v_tarifa is null then
      raise_application_error(-20072, 'No hay tarifa aprobada para el periodo ' || to_char(v_periodo, 'YYYY-MM'));
    end if;
    select consumo_base_m3 into v_base from tarifa where id_tarifa = v_tarifa;

    begin
      select tc.valor_gs, t.sujeto_tasa into v_fijo, v_fijo_suj
        from tarifa_cargo tc join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
       where tc.id_tarifa = v_tarifa and t.codigo = 'CARGO_FIJO';
    exception
      when no_data_found then
        raise_application_error(-20074, 'La tarifa no tiene CARGO_FIJO');
    end;
    begin
      select tc.valor_gs, t.sujeto_tasa into v_cv, v_cv_suj
        from tarifa_cargo tc join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
       where tc.id_tarifa = v_tarifa and t.codigo = 'CV_AGUA_POTABLE';
    exception
      when no_data_found then v_cv := null;
    end;

    consumo_periodo(p_id_conexion, v_periodo, v_consumo, v_presunto);

    -- El cargo fijo cubre el consumo base; el variable se cobra solo sobre el excedente
    v_exceso   := greatest(v_consumo - v_base, 0);
    v_sub_fijo := round(1 * v_fijo, 0);
    if v_cv is not null and v_exceso > 0 then
      v_sub_cv := round(v_exceso * v_cv, 0);
    end if;
    v_total  := v_sub_fijo + v_sub_cv;
    v_sujeto := (case when v_fijo_suj = 'S' then v_sub_fijo else 0 end)
              + (case when v_cv_suj = 'S' then v_sub_cv else 0 end);

    -- La tasa retributiva forma parte del total cobrado (no se suma): se registra su parte
    v_pct  := fn_tasa_retributiva(v_emp, trunc(v_emision));
    v_tasa := round(v_sujeto * v_pct / 100, 0);

    -- Vence DIAS_VENCIMIENTO dias despues del cierre del periodo, y nunca con menos
    -- de ese plazo desde la emision (la factura debe recibirse con 10 dias de anticipacion)
    v_dias := fn_parametro(v_emp, 'DIAS_VENCIMIENTO');
    v_venc := greatest(trunc(v_emision), add_months(v_periodo, 1) - 1) + v_dias;

    v_numero  := siguiente_numero(v_emp, 'C', v_periodo);
    v_usuario := fn_actor_auditoria(v_emp, null);

    insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo,
                             periodo, consumo_m3, consumo_presunto, monto_total_gs,
                             tasa_retributiva_pct, tasa_retributiva_gs, fecha_emision, fecha_vencimiento)
    values (v_emp, p_id_conexion, v_persona, v_tarifa, v_usuario, v_numero, 'MENSUAL',
            v_periodo, v_consumo, v_presunto, v_total, v_pct, v_tasa, v_emision, v_venc)
    returning id_comprobante into v_id;

    insert into detalle_comprobante (id_empresa, id_comprobante, concepto, descripcion, cantidad,
                                     precio_unitario_gs, subtotal_gs)
    values (v_emp, v_id, 'CARGO_FIJO',
            'Cargo fijo mensual (incluye ' || to_char(v_base) || ' m3)', 1, v_fijo, v_sub_fijo);

    if v_sub_cv > 0 then
      insert into detalle_comprobante (id_empresa, id_comprobante, concepto, descripcion, cantidad,
                                       precio_unitario_gs, subtotal_gs)
      values (v_emp, v_id, 'CV_AGUA_POTABLE',
              'Consumo excedente sobre ' || to_char(v_base) || ' m3', v_exceso, v_cv, v_sub_cv);
    end if;

    return v_id;
  end emitir_comprobante;

  function emitir_conexion(
    p_id_conexion   in number,
    p_fecha_emision in timestamp default null) return number
  is
    v_emision  timestamp := nvl(p_fecha_emision, cast(systimestamp as timestamp));
    v_periodo  date := trunc(cast(v_emision as date), 'MM');
    v_emp      number;
    v_persona  number;
    v_estado   conexion.estado%type;
    v_existe   number;
    v_tarifa   number;
    v_valor    number;
    v_dias     number;
    v_numero   varchar2(30);
    v_usuario  number;
    v_id       number;
  begin
    begin
      select id_empresa, id_persona, estado into v_emp, v_persona, v_estado
        from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20070, 'La conexion no existe');
    end;
    if v_estado = 'INACTIVA' then
      raise_application_error(-20070, 'La conexion esta inactiva');
    end if;

    select count(*) into v_existe from comprobante
     where id_conexion = p_id_conexion and tipo = 'CONEXION' and estado <> 'ANULADO';
    if v_existe > 0 then
      raise_application_error(-20073, 'La conexion ya tiene su comprobante de cargo de conexion');
    end if;

    v_tarifa := tarifa_vigente(v_emp, trunc(cast(v_emision as date)));
    if v_tarifa is null then
      raise_application_error(-20072, 'No hay tarifa aprobada a la fecha de emision');
    end if;
    begin
      select tc.valor_gs into v_valor
        from tarifa_cargo tc join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
       where tc.id_tarifa = v_tarifa and t.codigo = 'CARGO_CONEXION';
    exception
      when no_data_found then
        raise_application_error(-20074, 'La tarifa no tiene CARGO_CONEXION');
    end;

    v_dias    := fn_parametro(v_emp, 'DIAS_VENCIMIENTO');
    v_numero  := siguiente_numero(v_emp, 'X', v_periodo);
    v_usuario := fn_actor_auditoria(v_emp, null);

    insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo,
                             periodo, consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
    values (v_emp, p_id_conexion, v_persona, v_tarifa, v_usuario, v_numero, 'CONEXION',
            v_periodo, 0, round(v_valor, 0), v_emision, trunc(cast(v_emision as date)) + v_dias)
    returning id_comprobante into v_id;

    insert into detalle_comprobante (id_empresa, id_comprobante, concepto, descripcion, cantidad,
                                     precio_unitario_gs, subtotal_gs)
    values (v_emp, v_id, 'CARGO_CONEXION', 'Cargo por conexion domiciliaria (pago unico)', 1, v_valor, round(v_valor, 0));

    return v_id;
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
    v_id number;
  begin
    p_emitidos := 0;
    p_omitidos := 0;
    p_errores  := 0;
    p_detalle  := null;

    for c in (select id_conexion, codigo from conexion
               where id_empresa = p_id_empresa and estado = 'ACTIVA'
               order by id_conexion) loop
      savepoint sp_conexion;
      begin
        v_id := emitir_comprobante(c.id_conexion, p_periodo, p_fecha_emision);
        p_emitidos := p_emitidos + 1;
      exception
        when others then
          rollback to sp_conexion;
          if sqlcode = -20073 then
            p_omitidos := p_omitidos + 1;
          else
            p_errores := p_errores + 1;
            if length(nvl(p_detalle, '')) < 3500 then
              p_detalle := p_detalle || c.codigo || ': ' || substr(sqlerrm, 1, 150) || chr(10);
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
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
  end loop;
end;
/
