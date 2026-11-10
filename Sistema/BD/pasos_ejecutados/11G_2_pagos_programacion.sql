-- =====================================================================
-- AGUATERA - Paso 11G: pagos y aplicacion a comprobantes
-- PAGO pasa a ser la transaccion de una conexion; PAGO_APLICACION dice a que comprobante se aplico cuanto.
-- El excedente queda como saldo a favor (FN_SALDO_A_FAVOR) y se aplica al siguiente comprobante.
-- Requisito: PAGO y PAGO_CONCILIACION vacias (la estructura de PAGO cambia).
-- Orden: 11G_1 (estructura), 11G_2 (funciones y triggers), 11G_3 (pruebas y limpieza).
-- RF propuestos: RF-38 (pago a varios comprobantes), RF-39 (saldo a favor), RF-40 (reversion de pagos).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

create or replace function fn_aplicado_comprobante(p_id_comprobante number)
return number
is
  v_total number;
begin
  select nvl(sum(monto_aplicado_gs), 0) into v_total
    from pago_aplicacion
   where id_comprobante = p_id_comprobante and estado = 'VIGENTE';
  return v_total;
end;
/

create or replace function fn_saldo_comprobante(p_id_comprobante number)
return number
is
  v_monto number;
begin
  select monto_total_gs into v_monto from comprobante where id_comprobante = p_id_comprobante;
  return greatest(v_monto - fn_aplicado_comprobante(p_id_comprobante), 0);
exception
  when no_data_found then
    return null;
end;
/

create or replace function fn_saldo_a_favor(p_id_conexion number)
return number
is
  v_saldo number;
begin
  select nvl(sum(p.monto_gs - nvl((select sum(a.monto_aplicado_gs)
                                     from pago_aplicacion a
                                    where a.id_pago = p.id_pago and a.estado = 'VIGENTE'), 0)), 0)
    into v_saldo
    from pago p
   where p.id_conexion = p_id_conexion and p.estado = 'CONFIRMADO';
  return v_saldo;
end;
/

create or replace trigger trg_pagoaplic_valida
before insert or update on pago_aplicacion
for each row
declare
  v_estado_pago  pago.estado%type;
  v_estado_comp  comprobante.estado%type;
begin
  if updating then
    if :old.estado = 'REVERTIDA'
       or :new.monto_aplicado_gs <> :old.monto_aplicado_gs
       or :new.id_pago <> :old.id_pago
       or :new.id_comprobante <> :old.id_comprobante then
      raise_application_error(-20037, 'Una aplicacion solo se revierte: no se modifica');
    end if;
  end if;

  if inserting then
    select estado into v_estado_pago from pago where id_pago = :new.id_pago;
    if v_estado_pago <> 'CONFIRMADO' then
      raise_application_error(-20033, 'Solo se aplican pagos confirmados');
    end if;

    select estado into v_estado_comp from comprobante where id_comprobante = :new.id_comprobante;
    if v_estado_comp = 'ANULADO' then
      raise_application_error(-20034, 'No se aplica un pago a un comprobante anulado');
    end if;
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_pagoaplic_tope
for insert or update on pago_aplicacion
compound trigger

  type t_fila is record (id_pago number, id_comprobante number);
  type t_filas is table of t_fila index by pls_integer;
  g_filas        t_filas;
  g_n            pls_integer := 0;
  v_monto_pago   number;
  v_aplicado     number;
  v_total_comp   number;

  after each row is
  begin
    g_n := g_n + 1;
    g_filas(g_n).id_pago        := :new.id_pago;
    g_filas(g_n).id_comprobante := :new.id_comprobante;
  end after each row;

  after statement is
  begin
    for i in 1 .. g_n loop
      select monto_gs into v_monto_pago from pago where id_pago = g_filas(i).id_pago;
      select nvl(sum(monto_aplicado_gs), 0) into v_aplicado
        from pago_aplicacion where id_pago = g_filas(i).id_pago and estado = 'VIGENTE';

      if v_aplicado > v_monto_pago then
        raise_application_error(-20031,
          'Las aplicaciones superan el monto del pago (' || v_monto_pago || ' Gs.)');
      end if;

      select monto_total_gs into v_total_comp
        from comprobante where id_comprobante = g_filas(i).id_comprobante;

      if fn_aplicado_comprobante(g_filas(i).id_comprobante) > v_total_comp then
        raise_application_error(-20032,
          'Las aplicaciones superan el total del comprobante (' || v_total_comp || ' Gs.)');
      end if;
    end loop;
  end after statement;

end trg_pagoaplic_tope;
/

create or replace trigger trg_pago_valida
before update on pago
for each row
declare
  v_vigentes number;
begin
  if :old.estado = 'CONFIRMADO' and :new.monto_gs <> :old.monto_gs then
    raise_application_error(-20038, 'El monto de un pago confirmado no se modifica');
  end if;

  if :old.estado = 'CONFIRMADO' and :new.estado in ('ANULADO','RECHAZADO') then
    select count(*) into v_vigentes
      from pago_aplicacion where id_pago = :new.id_pago and estado = 'VIGENTE';

    if v_vigentes > 0 then
      raise_application_error(-20036,
        'No se anula un pago con aplicaciones vigentes: revierta primero las aplicaciones');
    end if;
  end if;
end;
/

create or replace trigger trg_comp_pagado
before update of estado on comprobante
for each row
begin
  if :new.estado = 'PAGADO' and :old.estado <> 'PAGADO'
     and fn_aplicado_comprobante(:new.id_comprobante) < :new.monto_total_gs then
    raise_application_error(-20035,
      'El comprobante solo pasa a pagado cuando los pagos aplicados cubren su total');
  end if;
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
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante);
    if v_deuda > 0 then
      raise_application_error(-20017,
        'No se puede reactivar: la conexion tiene comprobantes con saldo pendiente');
    end if;
  end if;
end;
/
