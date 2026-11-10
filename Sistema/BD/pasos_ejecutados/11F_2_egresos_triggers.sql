-- =====================================================================
-- AGUATERA - Paso 11F: egresos de la prestadora
-- Tablas: CATEGORIA_EGRESO, BENEFICIARIO, EGRESO, EGRESO_CUOTA, DETALLE_EGRESO.
-- Orden: 11F_1 (estructura), 11F_2 (triggers), 11F_3 (pruebas y limpieza).
-- RF propuestos: RF-35 (registrar egresos), RF-36 (cuotas y su pago), RF-37 (consulta y balance).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

create or replace trigger trg_egreso_valida
before update on egreso
for each row
declare
  v_cuotas      number;
  v_suma        number;
  v_max         number;
  v_det         number;
  v_det_suma    number;
  v_pendientes  number;
  v_pagadas     number;
begin
  if (:old.estado in ('PAGADO','ANULADO') and :new.estado <> :old.estado)
     or (:old.estado <> 'BORRADOR' and :new.estado = 'BORRADOR') then
    raise_application_error(-20029, 'El egreso no puede volver a un estado anterior');
  end if;

  if :old.estado <> 'BORRADOR'
     and (:new.monto_total_gs <> :old.monto_total_gs
          or :new.cantidad_cuotas <> :old.cantidad_cuotas) then
    raise_application_error(-20026,
      'El monto y la cantidad de cuotas no se modifican una vez confirmado el egreso');
  end if;

  if :old.estado = 'BORRADOR' and :new.estado = 'PENDIENTE' then
    select count(*), nvl(sum(monto_gs), 0) into v_cuotas, v_suma
      from egreso_cuota
     where id_egreso = :new.id_egreso and estado <> 'ANULADA';

    if v_cuotas <> :new.cantidad_cuotas then
      raise_application_error(-20020,
        'La cantidad de cuotas cargadas no coincide con la indicada en el egreso');
    end if;

    if v_suma <> :new.monto_total_gs then
      raise_application_error(-20021,
        'La suma de las cuotas no coincide con el monto total del egreso');
    end if;

    v_max := fn_parametro(:new.id_empresa, 'EGRESO_CUOTAS_MAX');
    if :new.cantidad_cuotas > v_max then
      raise_application_error(-20022,
        'El egreso supera la cantidad maxima de cuotas permitida (' || v_max || ')');
    end if;

    select count(*), nvl(sum(subtotal_gs), 0) into v_det, v_det_suma
      from detalle_egreso where id_egreso = :new.id_egreso;

    if v_det > 0 and v_det_suma <> :new.monto_total_gs then
      raise_application_error(-20023,
        'La suma del detalle no coincide con el monto total del egreso');
    end if;
  end if;

  if :new.estado = 'PAGADO' and :old.estado <> 'PAGADO' then
    select count(*) into v_pendientes
      from egreso_cuota where id_egreso = :new.id_egreso and estado = 'PENDIENTE';

    if :old.estado <> 'PENDIENTE' or v_pendientes > 0 then
      raise_application_error(-20024,
        'Un egreso solo pasa a pagado cuando no tiene cuotas pendientes');
    end if;
  end if;

  if :new.estado = 'ANULADO' and :old.estado = 'PENDIENTE' then
    select count(case when estado = 'PENDIENTE' then 1 end),
           count(case when estado = 'PAGADA' then 1 end)
      into v_pendientes, v_pagadas
      from egreso_cuota where id_egreso = :new.id_egreso;

    if v_pagadas > 0 then
      raise_application_error(-20025, 'No se puede anular un egreso con cuotas ya pagadas');
    end if;
    if v_pendientes > 0 then
      raise_application_error(-20025, 'Anule primero las cuotas pendientes del egreso');
    end if;
  end if;
end;
/

create or replace trigger trg_egcuota_valida
before insert or update on egreso_cuota
for each row
declare
  v_estado  egreso.estado%type;
begin
  select estado into v_estado from egreso where id_egreso = :new.id_egreso;

  if inserting and v_estado <> 'BORRADOR' then
    raise_application_error(-20027,
      'Las cuotas solo se agregan mientras el egreso esta en borrador');
  end if;

  if updating then
    if :old.estado = 'PAGADA' then
      raise_application_error(-20030, 'Una cuota pagada no se modifica');
    end if;

    if v_estado <> 'BORRADOR'
       and (:new.monto_gs <> :old.monto_gs
            or :new.fecha_vencimiento <> :old.fecha_vencimiento
            or :new.nro_cuota <> :old.nro_cuota) then
      raise_application_error(-20027,
        'El importe y el vencimiento de las cuotas no se modifican despues de confirmar el egreso');
    end if;

    if :new.estado = 'PAGADA' and :old.estado <> 'PAGADA' and v_estado <> 'PENDIENTE' then
      raise_application_error(-20027, 'Solo se paga una cuota de un egreso pendiente');
    end if;
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_detegreso_valida
before insert or update or delete on detalle_egreso
for each row
declare
  v_id      egreso.id_egreso%type;
  v_estado  egreso.estado%type;
begin
  if deleting then
    v_id := :old.id_egreso;
  else
    v_id := :new.id_egreso;
  end if;

  select estado into v_estado from egreso where id_egreso = v_id;

  if v_estado <> 'BORRADOR' then
    raise_application_error(-20028,
      'El detalle solo se modifica mientras el egreso esta en borrador');
  end if;
exception
  when no_data_found then null;
end;
/
