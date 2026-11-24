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

begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
