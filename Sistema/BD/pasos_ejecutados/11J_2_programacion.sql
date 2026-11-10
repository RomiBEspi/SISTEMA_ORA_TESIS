create or replace function fn_plan_al_dia(p_id_plan_pago number)
return varchar2
is
  v_estado   plan_pago.estado%type;
  v_vencidas number;
begin
  select estado into v_estado from plan_pago where id_plan_pago = p_id_plan_pago;
  if v_estado <> 'VIGENTE' then
    return 'N';
  end if;

  select count(*) into v_vencidas
    from plan_pago_cuota
   where id_plan_pago = p_id_plan_pago
     and estado = 'PENDIENTE'
     and fecha_vencimiento < trunc(sysdate);

  if v_vencidas > 0 then
    return 'N';
  end if;
  return 'S';
exception
  when no_data_found then
    return 'N';
end;
/

create or replace function fn_plan_cubre(p_id_comprobante number)
return number
is
  v_n number;
begin
  select count(*) into v_n
    from plan_pago_comprobante pc
    join plan_pago p on p.id_plan_pago = pc.id_plan_pago
   where pc.id_comprobante = p_id_comprobante
     and p.estado = 'VIGENTE'
     and fn_plan_al_dia(p.id_plan_pago) = 'S';
  if v_n > 0 then
    return 1;
  end if;
  return 0;
end;
/

create or replace trigger trg_evsrv_reactiva
before insert or update on evento_servicio
for each row
declare
  v_deuda number;
begin
  if :new.tipo = 'REACTIVACION' and :new.estado = 'EJECUTADO' then
    select count(*) into v_deuda
      from comprobante c
     where c.id_conexion = :new.id_conexion
       and c.estado <> 'ANULADO'
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
       and fn_plan_cubre(c.id_comprobante) = 0;
    if v_deuda > 0 then
      raise_application_error(-20017,
        'No se puede reactivar: la conexion tiene comprobantes con saldo pendiente');
    end if;
  end if;
end;
/

create or replace trigger trg_evsrv_plan
before insert or update on evento_servicio
for each row
declare
  v_plan_vigente number;
  v_sin_cubrir   number;
begin
  if :new.tipo = 'CORTE' and :new.estado in ('PENDIENTE','EJECUTADO') then
    select count(*) into v_plan_vigente
      from plan_pago p
     where p.id_conexion = :new.id_conexion
       and p.estado = 'VIGENTE'
       and fn_plan_al_dia(p.id_plan_pago) = 'S';

    if v_plan_vigente > 0 then
      select count(*) into v_sin_cubrir
        from comprobante c
       where c.id_conexion = :new.id_conexion
         and c.estado <> 'ANULADO'
         and c.fecha_vencimiento < trunc(sysdate)
         and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
         and fn_plan_cubre(c.id_comprobante) = 0;

      if v_sin_cubrir = 0 then
        raise_application_error(-20053,
          'No se corta una conexion con plan de pago vigente y al dia');
      end if;
    end if;
  end if;
end;
/

create or replace trigger trg_plan_valida
before insert or update on plan_pago
for each row
declare
  v_suma      number;
  v_cuotas    number;
  v_max_nro   number;
  v_suma_cuo  number;
  v_entregas  number;
  v_suma_ent  number;
  v_n         number;
begin
  if inserting then
    if :new.estado <> 'BORRADOR' then
      raise_application_error(-20052, 'Un plan de pago nace en borrador');
    end if;
  end if;

  if updating then
    if :old.estado <> 'BORRADOR'
       and (:new.id_conexion <> :old.id_conexion
            or :new.deuda_total_gs <> :old.deuda_total_gs
            or :new.entrega_pct <> :old.entrega_pct
            or :new.entrega_gs <> :old.entrega_gs
            or :new.saldo_financiado_gs <> :old.saldo_financiado_gs
            or :new.cantidad_cuotas <> :old.cantidad_cuotas
            or :new.interes_anual_pct <> :old.interes_anual_pct) then
      raise_application_error(-20052, 'Los terminos de un plan confirmado no se modifican');
    end if;

    if :old.estado in ('CUMPLIDO','INCUMPLIDO','ANULADO') and :new.estado <> :old.estado then
      raise_application_error(-20052, 'Un plan cerrado no cambia de estado');
    end if;

    if (:old.estado = 'BORRADOR'  and :new.estado not in ('BORRADOR','PENDIENTE','ANULADO'))
       or (:old.estado = 'PENDIENTE' and :new.estado not in ('PENDIENTE','VIGENTE','ANULADO'))
       or (:old.estado = 'VIGENTE'   and :new.estado not in ('VIGENTE','CUMPLIDO','INCUMPLIDO')) then
      raise_application_error(-20052, 'Transicion de estado no permitida para el plan de pago');
    end if;

    if :old.estado = 'BORRADOR' and :new.estado = 'PENDIENTE' then
      select nvl(sum(saldo_incluido_gs), 0) into v_suma
        from plan_pago_comprobante where id_plan_pago = :new.id_plan_pago;
      if v_suma <> :new.deuda_total_gs then
        raise_application_error(-20047,
          'Los comprobantes incluidos no suman la deuda total del plan');
      end if;

      if :new.entrega_pct < fn_parametro(:new.id_empresa, 'PLAN_PAGO_ENTREGA_PCT') then
        raise_application_error(-20048,
          'La entrega es menor al porcentaje exigido por la prestadora');
      end if;
      if :new.entrega_gs <> round(:new.deuda_total_gs * :new.entrega_pct / 100, 0) then
        raise_application_error(-20048,
          'La entrega no coincide con el porcentaje de la deuda');
      end if;

      if :new.cantidad_cuotas > fn_parametro(:new.id_empresa, 'PLAN_PAGO_CUOTAS_MAX') then
        raise_application_error(-20050,
          'El plan supera la cantidad maxima de cuotas de la prestadora');
      end if;

      if :new.interes_anual_pct > fn_interes_efectivo(:new.id_empresa) then
        raise_application_error(-20051,
          'El interes del plan supera el interes permitido a la prestadora');
      end if;

      select count(case when tipo = 'CUOTA' then 1 end),
             nvl(max(case when tipo = 'CUOTA' then nro_cuota end), 0),
             nvl(sum(case when tipo = 'CUOTA' then monto_gs end), 0),
             count(case when tipo = 'ENTREGA' then 1 end),
             nvl(sum(case when tipo = 'ENTREGA' then monto_gs end), 0)
        into v_cuotas, v_max_nro, v_suma_cuo, v_entregas, v_suma_ent
        from plan_pago_cuota where id_plan_pago = :new.id_plan_pago;

      if v_cuotas <> :new.cantidad_cuotas
         or v_max_nro <> :new.cantidad_cuotas
         or v_suma_cuo < :new.saldo_financiado_gs
         or (:new.interes_anual_pct = 0 and v_suma_cuo <> :new.saldo_financiado_gs)
         or (:new.entrega_gs > 0 and (v_entregas <> 1 or v_suma_ent <> :new.entrega_gs))
         or (:new.entrega_gs = 0 and v_entregas <> 0) then
        raise_application_error(-20049,
          'La entrega y las cuotas cargadas no coinciden con los terminos del plan');
      end if;
    end if;

    if :old.estado = 'PENDIENTE' and :new.estado = 'VIGENTE' then
      select count(*) into v_n
        from plan_pago_cuota
       where id_plan_pago = :new.id_plan_pago and tipo = 'ENTREGA' and estado = 'PENDIENTE';
      if v_n > 0 then
        raise_application_error(-20052, 'El plan pasa a vigente cuando se paga la entrega');
      end if;
    end if;

    if :new.estado = 'CUMPLIDO' and :old.estado <> 'CUMPLIDO' then
      select count(*) into v_n
        from plan_pago_cuota where id_plan_pago = :new.id_plan_pago and estado = 'PENDIENTE';
      if v_n > 0 then
        raise_application_error(-20052, 'El plan se cumple cuando se pagan todas las cuotas');
      end if;
    end if;

    if :new.estado = 'INCUMPLIDO' and :old.estado <> 'INCUMPLIDO' then
      select count(*) into v_n
        from plan_pago_cuota
       where id_plan_pago = :new.id_plan_pago and estado = 'PENDIENTE'
         and fecha_vencimiento < trunc(sysdate);
      if v_n = 0 then
        raise_application_error(-20052,
          'El plan solo se declara incumplido con una cuota vencida sin pagar');
      end if;
    end if;

    if :new.estado in ('CUMPLIDO','INCUMPLIDO','ANULADO')
       and :old.estado not in ('CUMPLIDO','INCUMPLIDO','ANULADO') then
      update plan_pago_comprobante set plan_activo = 'N' where id_plan_pago = :new.id_plan_pago;
    end if;
  end if;
end;
/

create or replace trigger trg_plancomp_valida
before insert or update on plan_pago_comprobante
for each row
declare
  v_estado_plan  plan_pago.estado%type;
  v_estado_comp  comprobante.estado%type;
begin
  if updating
     and :new.plan_activo <> :old.plan_activo
     and :new.id_plan_pago = :old.id_plan_pago
     and :new.id_comprobante = :old.id_comprobante
     and :new.saldo_incluido_gs = :old.saldo_incluido_gs then
    return;
  end if;

  select estado into v_estado_plan from plan_pago where id_plan_pago = :new.id_plan_pago;
  if v_estado_plan <> 'BORRADOR' then
    raise_application_error(-20055,
      'Los comprobantes del plan solo se modifican mientras el plan esta en borrador');
  end if;

  select estado into v_estado_comp from comprobante where id_comprobante = :new.id_comprobante;
  if v_estado_comp in ('ANULADO','PAGADO') then
    raise_application_error(-20054,
      'No se incluye en un plan un comprobante anulado o pagado');
  end if;

  if :new.saldo_incluido_gs > fn_saldo_comprobante(:new.id_comprobante) then
    raise_application_error(-20054,
      'El saldo incluido supera el saldo pendiente del comprobante');
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_plancuota_valida
before insert or update on plan_pago_cuota
for each row
declare
  v_estado_plan  plan_pago.estado%type;
  v_estado_pago  pago.estado%type;
begin
  select estado into v_estado_plan from plan_pago where id_plan_pago = :new.id_plan_pago;

  if inserting and v_estado_plan <> 'BORRADOR' then
    raise_application_error(-20055,
      'Las cuotas solo se agregan mientras el plan esta en borrador');
  end if;

  if updating then
    if :old.estado = 'PAGADA' then
      raise_application_error(-20056, 'Una cuota pagada no se modifica');
    end if;

    if v_estado_plan <> 'BORRADOR'
       and (:new.monto_gs <> :old.monto_gs
            or :new.fecha_vencimiento <> :old.fecha_vencimiento
            or :new.nro_cuota <> :old.nro_cuota
            or :new.tipo <> :old.tipo) then
      raise_application_error(-20055,
        'El importe y el vencimiento de las cuotas no se modifican despues de confirmar el plan');
    end if;

    if :new.estado = 'PAGADA' and :old.estado <> 'PAGADA' then
      if (:new.tipo = 'ENTREGA' and v_estado_plan not in ('PENDIENTE','VIGENTE'))
         or (:new.tipo = 'CUOTA' and v_estado_plan <> 'VIGENTE') then
        raise_application_error(-20055,
          'La cuota no se puede pagar en el estado actual del plan');
      end if;

      select estado into v_estado_pago from pago where id_pago = :new.id_pago;
      if v_estado_pago <> 'CONFIRMADO' then
        raise_application_error(-20056, 'La cuota solo se paga con un pago confirmado');
      end if;
    end if;
  end if;
exception
  when no_data_found then null;
end;
/

begin
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','VIEW')) loop
    execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
  end loop;
end;
/
