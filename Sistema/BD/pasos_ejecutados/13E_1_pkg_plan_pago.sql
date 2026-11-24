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

begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
