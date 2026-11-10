-- =====================================================================
-- AGUATERA - Paso 11H: tarifa, tasa retributiva y limites legales
-- Consumo base de la tarifa (15 m3 para permisionarios); tasa retributiva por tramos de
-- conexiones (art. 22 de la Ley 1614 y art. 30 del Decreto 18880); limites de plazos segun la ley.
-- Orden: 11H_1 (limites y columnas), 11H_2 (tabla de tasa), 11H_3 (funcion y triggers),
--        11H_4 (pruebas y limpieza), 11H_5 (carga de la tasa del 2 % para mas de 200 conexiones).
-- RF propuestos: RF-41 (consumo base), RF-42 (tasa retributiva), RF-43 (tasa discriminada en el comprobante).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

create or replace function fn_tasa_retributiva(p_id_empresa number, p_fecha date default trunc(sysdate))
return number
is
  v_pct    number;
  v_conex  number;
begin
  select count(*) into v_conex
    from conexion where id_empresa = p_id_empresa and estado = 'ACTIVA';

  select t.porcentaje into v_pct
    from tasa_retributiva t
    join empresa e on e.id_regimen = t.id_regimen
                  and e.id_tipo_prestadora = t.id_tipo_prestadora
   where e.id_empresa = p_id_empresa
     and t.conexiones_umbral < v_conex
     and t.fecha_vigencia_desde <= p_fecha
     and (t.fecha_vigencia_hasta is null or t.fecha_vigencia_hasta >= p_fecha)
   order by t.conexiones_umbral desc, t.fecha_vigencia_desde desc
   fetch first 1 row only;
  return v_pct;
exception
  when no_data_found then
    return 0;
end;
/

create or replace trigger trg_tasaret_valida
before insert or update on tasa_retributiva
for each row
declare
  v_sistema  empresa.es_sistema%type;
begin
  if inserting then
    select e.es_sistema into v_sistema
      from usuario u join empresa e on e.id_empresa = u.id_empresa
     where u.id_usuario = :new.id_usuario;

    if v_sistema <> 'S' then
      raise_application_error(-20039, 'La tasa retributiva solo la carga la plataforma');
    end if;
  end if;

  if updating
     and (:new.porcentaje <> :old.porcentaje
          or :new.id_regimen <> :old.id_regimen
          or :new.id_tipo_prestadora <> :old.id_tipo_prestadora
          or :new.conexiones_umbral <> :old.conexiones_umbral
          or :new.fecha_vigencia_desde <> :old.fecha_vigencia_desde
          or :new.resolucion_erssan <> :old.resolucion_erssan) then
    raise_application_error(-20040,
      'La tasa no se modifica: cargue una nueva vigencia que la reemplace');
  end if;
exception
  when no_data_found then null;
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
       or :new.monto_tasa_gs <> :old.monto_tasa_gs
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
  v_tasa_comp    number;
  v_tasa_aplic   number;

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

      select monto_total_gs, tasa_retributiva_gs into v_total_comp, v_tasa_comp
        from comprobante where id_comprobante = g_filas(i).id_comprobante;

      if fn_aplicado_comprobante(g_filas(i).id_comprobante) > v_total_comp then
        raise_application_error(-20032,
          'Las aplicaciones superan el total del comprobante (' || v_total_comp || ' Gs.)');
      end if;

      select nvl(sum(monto_tasa_gs), 0) into v_tasa_aplic
        from pago_aplicacion where id_comprobante = g_filas(i).id_comprobante and estado = 'VIGENTE';

      if v_tasa_aplic > v_tasa_comp then
        raise_application_error(-20041,
          'La tasa retributiva percibida supera la facturada en el comprobante (' || v_tasa_comp || ' Gs.)');
      end if;
    end loop;
  end after statement;

end trg_pagoaplic_tope;
/
