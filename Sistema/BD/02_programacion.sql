-- =====================================================================
-- AGUATERA - Archivo 02: funciones y triggers
-- 10 funciones y 33 triggers de validacion.
-- Ejecutar despues del archivo 01 y antes de cargar datos (03 y 04).
--
-- Codigos de error propios (ORA-20001 a ORA-20068):
--   20001 pasarela: tipo de pieza no admitido
--   20002 nodo: tipo de pieza no admitido
--   20003 pieza activa en un nodo (no puede ir en una pasarela)
--   20004 pieza activa en una pasarela (no puede ir en un nodo)
--   20005 placa LORA sin ID_LORA o CLAVE_LORA
--   20006 ID_LORA o CLAVE_LORA en una pieza que no es placa LORA
--   20007 solo un CAUDALIMETRO puede calibrarse
--   20008 parametro fuera del rango permitido
--   20009 parametro inexistente
--   20010 auditoria de solo insercion
--   20011 el plan no incluye medicion (alta de nodo)
--   20012 baja de plan con nodos activos
--   20013 funcion de plan desconocida
--   20014 tarifa: se crea pendiente / requiere cargo fijo para aprobarse
--   20015 los cargos de una tarifa aprobada no se modifican
--   20016 tarifa con cargo variable en un plan sin medicion
--   20017 reactivacion con comprobantes con saldo pendiente
--   20018 la tasa del BCP solo se carga a nivel de plataforma
--   20019 el interes moratorio supera la tasa activa del BCP
--   20020 egreso: la cantidad de cuotas cargadas no coincide con la indicada
--   20021 egreso: la suma de las cuotas no coincide con el monto total
--   20022 egreso: supera la cantidad maxima de cuotas (parametro EGRESO_CUOTAS_MAX)
--   20023 egreso: la suma del detalle no coincide con el monto total
--   20024 egreso: pasar a pagado con cuotas pendientes
--   20025 egreso: anulacion con cuotas pendientes o ya pagadas
--   20026 egreso: el monto y la cantidad de cuotas no se modifican tras confirmar
--   20027 cuota de egreso: operacion no admitida por el estado del egreso
--   20028 detalle de egreso: solo se modifica mientras el egreso es borrador
--   20029 egreso: no vuelve a un estado anterior
--   20030 cuota de egreso pagada: no se modifica
--   20031 pago: las aplicaciones superan el monto del pago
--   20032 pago: las aplicaciones superan el total del comprobante
--   20033 pago: solo se aplican pagos confirmados
--   20034 pago: no se aplica a un comprobante anulado
--   20035 comprobante: pasa a pagado solo si los pagos aplicados cubren su total
--   20036 pago: no se anula con aplicaciones vigentes
--   20037 aplicacion de pago: solo se revierte, no se modifica
--   20038 pago: el monto de un pago confirmado no se modifica
--   20039 tasa retributiva: solo la carga la plataforma
--   20040 tasa retributiva: no se modifica, se reemplaza con otra vigencia
--   20041 pago: la tasa percibida supera la facturada en el comprobante
--   20042 orden al nodo: solo a nodos activos
--   20043 orden al nodo: el tipo no corresponde al evento de servicio
--   20044 orden al nodo: estado inicial o transicion no permitidos
--   20045 orden al nodo: no se modifica (solo su estado y su confirmacion)
--   20046 evento por nodo: no se ejecuta sin orden confirmada por el nodo
--   20047 plan de pago: los comprobantes incluidos no suman la deuda
--   20048 plan de pago: la entrega es menor al porcentaje exigido
--   20049 plan de pago: la entrega y las cuotas no coinciden con los terminos
--   20050 plan de pago: supera la cantidad maxima de cuotas
--   20051 plan de pago: el interes supera el permitido a la prestadora
--   20052 plan de pago: estado inicial o transicion no permitidos
--   20053 corte: no se corta una conexion con plan de pago vigente y al dia
--   20054 plan de pago: comprobante no apto o saldo mayor al pendiente
--   20055 plan de pago: comprobantes y cuotas solo se modifican en borrador
--   20056 plan de pago: una cuota pagada no se modifica; solo se paga con un pago confirmado
--   20057 feriado: solo lo carga la plataforma
--   20058 intimacion: plazo menor al exigido
--   20059 intimacion: estado inicial, transicion o modificacion no permitidos
--   20060 intimacion: la conexion no tiene deuda con la mora minima
--   20061 corte: sin intimacion notificada y con el plazo vencido
--   20062 plazo en dias habiles: falta el calendario de feriados del ano
--   20063 pago online: el simulador solo en pruebas; la configuracion no cambia de empresa, proveedor ni ambiente
--   20064 pedido de pago: configuracion o proveedor inactivos
--   20065 traza de pagos online: no se modifica ni se borra
--   20066 pedido de pago: estado inicial, transicion o datos no permitidos
--   20067 pedido de pago: aprobacion o reversa sin el pago correspondiente
--   20068 auditoria: no se pudo identificar al usuario
-- =====================================================================

set sqlblanklines on
set define off
whenever sqlerror exit failure rollback

-- ---------------------------------------------------------------------
-- Funciones
-- ---------------------------------------------------------------------

create or replace function fn_parametro(p_id_empresa number, p_codigo varchar2)
return number
is
  v_valor number;
begin
  select nvl((select pe.valor from parametro_empresa pe
               where pe.id_empresa = p_id_empresa and pe.id_parametro = p.id_parametro),
             p.valor_defecto)
    into v_valor
    from parametro p
   where p.codigo = p_codigo;
  return v_valor;
exception
  when no_data_found then
    raise_application_error(-20009, 'Parametro inexistente: ' || p_codigo);
end;
/

create or replace function fn_plan_incluye(p_id_empresa number, p_funcion varchar2)
return varchar2
is
  v_resultado varchar2(1);
begin
  if upper(p_funcion) not in ('MEDICION','DASHBOARDS') then
    raise_application_error(-20013, 'Funcion de plan desconocida: ' || p_funcion);
  end if;

  select case upper(p_funcion)
           when 'MEDICION'   then p.incluye_medicion
           when 'DASHBOARDS' then p.incluye_dashboards
         end
    into v_resultado
    from suscripcion s
    join plan_servicio p on p.id_plan = s.id_plan
   where s.id_empresa = p_id_empresa
     and s.fecha_fin is null;

  return v_resultado;
exception
  when no_data_found then
    return 'N';
end;
/

create or replace function fn_interes_efectivo(p_id_empresa number)
return number
is
  v_id_plat number;
begin
  select id_empresa into v_id_plat from empresa where es_sistema = 'S';
  return least(fn_parametro(p_id_empresa, 'INTERES_MORA_ANUAL_PCT'),
               fn_parametro(v_id_plat, 'TASA_ACTIVA_BCP_PCT'));
end;
/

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

create or replace function fn_fecha_limite(p_fecha_base date, p_dias number, p_tipo varchar2)
return date
is
  v_fecha     date;
  v_resta     number := p_dias;
  v_dia       varchar2(3);
  v_feriados  number;
  v_anio      number := 0;
  v_cargado   number;
begin
  if p_fecha_base is null or p_dias is null then
    return null;
  end if;
  v_fecha := trunc(p_fecha_base);

  if p_tipo = 'CORRIDOS' then
    return v_fecha + p_dias;
  end if;

  while v_resta > 0 loop
    v_fecha := v_fecha + 1;

    if extract(year from v_fecha) <> v_anio then
      v_anio := extract(year from v_fecha);
      select count(*) into v_cargado from feriado
       where fecha >= trunc(v_fecha, 'YYYY') and fecha < add_months(trunc(v_fecha, 'YYYY'), 12);
      if v_cargado = 0 then
        raise_application_error(-20062,
          'Falta cargar el calendario de feriados del ano ' || v_anio);
      end if;
    end if;

    v_dia := to_char(v_fecha, 'DY', 'NLS_DATE_LANGUAGE=ENGLISH');
    select count(*) into v_feriados from feriado where fecha = v_fecha;
    if v_dia not in ('SAT','SUN') and v_feriados = 0 then
      v_resta := v_resta - 1;
    end if;
  end loop;
  return v_fecha;
end;
/

-- ---------------------------------------------------------------------
-- Dispositivos, pasarelas y nodos
-- ---------------------------------------------------------------------

create or replace trigger trg_pasdisp_valida
before insert or update on pasarela_dispositivo
for each row
declare
  v_codigo  tipo_dispositivo.codigo%type;
  v_cuenta  number;
begin
  if :new.fecha_fin is null then
    select codigo into v_codigo
      from tipo_dispositivo where id_tipo_dispositivo = :new.id_tipo_dispositivo;

    if v_codigo not in ('PASARELA','RECEPTOR_LORA') then
      raise_application_error(-20001,
        'Una pasarela solo admite piezas PASARELA o RECEPTOR_LORA, no ' || v_codigo);
    end if;

    select count(*) into v_cuenta
      from nodo_dispositivo
     where id_dispositivo = :new.id_dispositivo and fecha_fin is null;

    if v_cuenta > 0 then
      raise_application_error(-20003,
        'La pieza ya esta activa en un nodo');
    end if;
  end if;
end;
/

create or replace trigger trg_nododisp_valida
before insert or update on nodo_dispositivo
for each row
declare
  v_codigo  tipo_dispositivo.codigo%type;
  v_cuenta  number;
begin
  if :new.fecha_fin is null then
    select codigo into v_codigo
      from tipo_dispositivo where id_tipo_dispositivo = :new.id_tipo_dispositivo;

    if v_codigo not in ('LORA','CAUDALIMETRO','ELECTROVALVULA') then
      raise_application_error(-20002,
        'Un nodo solo admite piezas LORA, CAUDALIMETRO o ELECTROVALVULA, no ' || v_codigo);
    end if;

    select count(*) into v_cuenta
      from pasarela_dispositivo
     where id_dispositivo = :new.id_dispositivo and fecha_fin is null;

    if v_cuenta > 0 then
      raise_application_error(-20004,
        'La pieza ya esta activa en una pasarela');
    end if;
  end if;
end;
/

create or replace trigger trg_disp_lora
before insert or update on dispositivo
for each row
declare
  v_codigo  tipo_dispositivo.codigo%type;
begin
  select codigo into v_codigo
    from tipo_dispositivo where id_tipo_dispositivo = :new.id_tipo_dispositivo;

  if v_codigo = 'LORA' and (:new.id_lora is null or :new.clave_lora is null) then
    raise_application_error(-20005,
      'Una placa LORA requiere ID_LORA y CLAVE_LORA');
  end if;

  if v_codigo <> 'LORA' and (:new.id_lora is not null or :new.clave_lora is not null) then
    raise_application_error(-20006,
      'Solo una placa LORA puede tener ID_LORA o CLAVE_LORA');
  end if;
end;
/

create or replace trigger trg_calib_valida
before insert or update on calibracion
for each row
declare
  v_codigo  tipo_dispositivo.codigo%type;
begin
  select t.codigo into v_codigo
    from dispositivo d
    join tipo_dispositivo t on t.id_tipo_dispositivo = d.id_tipo_dispositivo
   where d.id_dispositivo = :new.id_dispositivo;

  if v_codigo <> 'CAUDALIMETRO' then
    raise_application_error(-20007,
      'Solo un CAUDALIMETRO puede calibrarse, no ' || v_codigo);
  end if;
end;
/

create or replace trigger trg_nodo_plan
before insert on nodo
for each row
begin
  if fn_plan_incluye(:new.id_empresa, 'MEDICION') <> 'S' then
    raise_application_error(-20011,
      'El plan de la prestadora no incluye medicion: no se pueden registrar nodos');
  end if;
end;
/

-- ---------------------------------------------------------------------
-- Suscripcion y planes
-- ---------------------------------------------------------------------

create or replace trigger trg_susc_valida
before insert on suscripcion
for each row
declare
  v_medicion  plan_servicio.incluye_medicion%type;
  v_nodos     number;
begin
  select incluye_medicion into v_medicion
    from plan_servicio where id_plan = :new.id_plan;

  if v_medicion = 'N' and :new.fecha_fin is null then
    select count(*) into v_nodos
      from nodo where id_empresa = :new.id_empresa and estado <> 'INACTIVO';
    if v_nodos > 0 then
      raise_application_error(-20012,
        'La prestadora tiene nodos activos: el plan nuevo no incluye medicion');
    end if;
  end if;
exception
  when no_data_found then null;
end;
/

-- ---------------------------------------------------------------------
-- Tarifas
-- ---------------------------------------------------------------------

create or replace trigger trg_tarifa_aprueba
before insert or update on tarifa
for each row
declare
  v_fijos      number;
  v_variables  number;
begin
  if inserting and :new.estado = 'VIGENTE' then
    raise_application_error(-20014,
      'Una tarifa se crea pendiente de aprobacion: cargue sus cargos y luego apruebela');
  end if;

  if updating and :new.estado = 'VIGENTE' and :old.estado <> 'VIGENTE' then
    select count(case when t.codigo = 'CARGO_FIJO' then 1 end),
           count(case when t.unidad = 'GS_M3' then 1 end)
      into v_fijos, v_variables
      from tarifa_cargo tc
      join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
     where tc.id_tarifa = :new.id_tarifa;

    if v_fijos = 0 then
      raise_application_error(-20014, 'Una tarifa vigente requiere al menos el CARGO_FIJO');
    end if;
    if v_variables > 0 and fn_plan_incluye(:new.id_empresa, 'MEDICION') <> 'S' then
      raise_application_error(-20016,
        'El plan de la prestadora no incluye medicion: no puede aprobar una tarifa con cargo variable');
    end if;
  end if;
end;
/

create or replace trigger trg_tarcargo_inmutable
before insert or update or delete on tarifa_cargo
for each row
declare
  v_id      tarifa.id_tarifa%type;
  v_estado  tarifa.estado%type;
begin
  if deleting then
    v_id := :old.id_tarifa;
  else
    v_id := :new.id_tarifa;
  end if;

  select estado into v_estado from tarifa where id_tarifa = v_id;

  if v_estado <> 'PENDIENTE_APROBACION' then
    raise_application_error(-20015, 'Los cargos de una tarifa aprobada no se modifican');
  end if;
exception
  when no_data_found then null;
end;
/

-- ---------------------------------------------------------------------
-- Reactivacion del servicio
-- ---------------------------------------------------------------------

create or replace trigger trg_evsrv_reactiva
before insert or update on evento_servicio
for each row
declare
  v_deuda number;
begin
  if :new.tipo = 'REACTIVACION' and :new.estado = 'EJECUTADO'
     and (inserting or :old.estado <> 'EJECUTADO') then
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

-- ---------------------------------------------------------------------
-- Pagos y su aplicacion a comprobantes
-- ---------------------------------------------------------------------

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

-- ---------------------------------------------------------------------
-- Egresos de la prestadora
-- ---------------------------------------------------------------------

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

-- ---------------------------------------------------------------------
-- Tasa retributiva del ERSSAN
-- ---------------------------------------------------------------------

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

-- ---------------------------------------------------------------------
-- Ordenes a los nodos
-- ---------------------------------------------------------------------

create or replace trigger trg_orden_valida
before insert or update on orden_nodo
for each row
declare
  v_estado_nodo  nodo.estado%type;
  v_tipo_evento  evento_servicio.tipo%type;
  v_contador     number;
begin
  if inserting then
    if :new.estado <> 'PENDIENTE' then
      raise_application_error(-20044, 'Una orden nace pendiente');
    end if;

    select estado into v_estado_nodo from nodo where id_nodo = :new.id_nodo;
    if v_estado_nodo <> 'ACTIVO' then
      raise_application_error(-20042, 'Solo se envian ordenes a nodos activos');
    end if;

    if :new.id_evento is not null then
      select tipo into v_tipo_evento from evento_servicio where id_evento = :new.id_evento;
      if (:new.tipo = 'CERRAR' and v_tipo_evento <> 'CORTE')
         or (:new.tipo = 'ABRIR' and v_tipo_evento <> 'REACTIVACION') then
        raise_application_error(-20043,
          'El tipo de la orden no corresponde al evento de servicio');
      end if;
    end if;

    update nodo set ultimo_contador_orden = ultimo_contador_orden + 1
     where id_nodo = :new.id_nodo
    returning ultimo_contador_orden into v_contador;
    :new.contador_orden := v_contador;
  end if;

  if updating then
    if :new.id_nodo <> :old.id_nodo
       or :new.tipo <> :old.tipo
       or :new.origen <> :old.origen
       or :new.contador_orden <> :old.contador_orden
       or :new.id_usuario <> :old.id_usuario
       or nvl(:new.id_evento, -1) <> nvl(:old.id_evento, -1) then
      raise_application_error(-20045,
        'La orden no se modifica: solo cambian su estado y su confirmacion');
    end if;

    if :new.intentos < :old.intentos then
      raise_application_error(-20045, 'Los intentos de una orden no disminuyen');
    end if;

    if :old.estado in ('CONFIRMADA','FALLIDA','EXPIRADA') and :new.estado <> :old.estado then
      raise_application_error(-20044, 'Una orden cerrada no cambia de estado');
    end if;

    if :old.estado = 'PENDIENTE' and :new.estado = 'CONFIRMADA' then
      raise_application_error(-20044, 'Una orden debe enviarse antes de confirmarse');
    end if;

    if :old.estado = 'ENVIADA' and :new.estado = 'PENDIENTE' then
      raise_application_error(-20044, 'Una orden enviada no vuelve a pendiente');
    end if;
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_evsrv_orden
before insert or update on evento_servicio
for each row
declare
  v_confirmadas number;
begin
  if :new.estado = 'EJECUTADO' and :new.id_nodo is not null
     and :new.tipo in ('CORTE','REACTIVACION') then
    if inserting then
      raise_application_error(-20046,
        'Un corte o reactivacion por nodo nace pendiente: se ejecuta cuando el nodo confirma la orden');
    end if;

    select count(*) into v_confirmadas
      from orden_nodo where id_evento = :new.id_evento and estado = 'CONFIRMADA';

    if v_confirmadas = 0 then
      raise_application_error(-20046,
        'No hay una orden confirmada por el nodo para este evento');
    end if;
  end if;
end;
/

-- ---------------------------------------------------------------------
-- Planes de pago
-- ---------------------------------------------------------------------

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

-- ---------------------------------------------------------------------
-- Corte del servicio: planes de pago, intimacion previa y feriados
-- ---------------------------------------------------------------------

create or replace trigger trg_evsrv_plan
before insert or update on evento_servicio
for each row
declare
  v_plan_vigente number;
  v_sin_cubrir   number;
begin
  if :new.tipo = 'CORTE' and :new.estado in ('PENDIENTE','EJECUTADO')
     and (inserting or :old.estado <> :new.estado) then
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

create or replace trigger trg_feriado_valida
before insert on feriado
for each row
declare
  v_sistema  empresa.es_sistema%type;
begin
  select e.es_sistema into v_sistema
    from usuario u join empresa e on e.id_empresa = u.id_empresa
   where u.id_usuario = :new.id_usuario;

  if v_sistema <> 'S' then
    raise_application_error(-20057, 'El calendario de feriados solo lo carga la plataforma');
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_intim_valida
before insert or update on intimacion
for each row
declare
  v_min_plazo    number;
  v_mora_min     number;
  v_deuda_vieja  number;
begin
  if inserting then
    if :new.estado <> 'EMITIDA' then
      raise_application_error(-20059, 'Una intimacion nace emitida');
    end if;

    v_min_plazo := fn_parametro(:new.id_empresa, 'DIAS_GRACIA_CORTE');
    if :new.plazo_dias < v_min_plazo then
      raise_application_error(-20058,
        'El plazo de la intimacion es menor al exigido (' || v_min_plazo || ' dias)');
    end if;

    v_mora_min := fn_parametro(:new.id_empresa, 'DIAS_MORA_CORTE');
    select count(*) into v_deuda_vieja
      from comprobante c
     where c.id_conexion = :new.id_conexion
       and c.estado <> 'ANULADO'
       and c.fecha_vencimiento <= trunc(sysdate) - v_mora_min
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
       and fn_plan_cubre(c.id_comprobante) = 0;
    if v_deuda_vieja = 0 then
      raise_application_error(-20060,
        'La conexion no tiene deuda sin cubrir con la mora minima para intimar');
    end if;
  end if;

  if updating then
    if :new.id_conexion <> :old.id_conexion
       or :new.medio <> :old.medio
       or :new.numero_constancia <> :old.numero_constancia
       or :new.deuda_acumulada_gs <> :old.deuda_acumulada_gs
       or :new.recargos_gs <> :old.recargos_gs
       or :new.costo_desconexion_gs <> :old.costo_desconexion_gs
       or :new.costo_reconexion_gs <> :old.costo_reconexion_gs
       or :new.plazo_dias <> :old.plazo_dias
       or :new.plazo_tipo <> :old.plazo_tipo
       or :new.fecha_emision <> :old.fecha_emision
       or (:old.fecha_notificacion is not null
           and :new.fecha_notificacion <> :old.fecha_notificacion) then
      raise_application_error(-20059, 'Los datos de una intimacion emitida no se modifican');
    end if;

    if :old.estado in ('REGULARIZADA','ANULADA') and :new.estado <> :old.estado then
      raise_application_error(-20059, 'Una intimacion cerrada no cambia de estado');
    end if;

    if (:old.estado = 'EMITIDA'    and :new.estado not in ('EMITIDA','NOTIFICADA','ANULADA'))
       or (:old.estado = 'NOTIFICADA' and :new.estado not in ('NOTIFICADA','REGULARIZADA','ANULADA')) then
      raise_application_error(-20059, 'Transicion de estado no permitida para la intimacion');
    end if;
  end if;
end;
/

create or replace trigger trg_evsrv_intimacion
before insert or update on evento_servicio
for each row
declare
  v_ok number;
begin
  if :new.tipo = 'CORTE' and :new.estado = 'EJECUTADO'
     and (inserting or :old.estado <> 'EJECUTADO') then
    select count(*) into v_ok
      from intimacion i
     where i.id_conexion = :new.id_conexion
       and i.estado = 'NOTIFICADA'
       and trunc(sysdate) > greatest(
             fn_fecha_limite(nvl(i.fecha_recepcion, i.fecha_notificacion), i.plazo_dias, i.plazo_tipo),
             nvl(i.fecha_prorroga, i.fecha_notificacion));
    if v_ok = 0 then
      raise_application_error(-20061,
        'No se corta sin una intimacion notificada y con el plazo vencido');
    end if;
  end if;
end;
/

-- ---------------------------------------------------------------------
-- Pago online (pasarelas de pago)
-- ---------------------------------------------------------------------

create or replace trigger trg_config_pago_valida
before insert or update on config_pago_empresa
for each row
declare
  v_codigo  proveedor_pago.codigo%type;
begin
  select codigo into v_codigo from proveedor_pago where id_proveedor = :new.id_proveedor;

  if v_codigo = 'SIMULADOR' and :new.ambiente = 'PRODUCCION' then
    raise_application_error(-20063, 'El simulador solo puede usarse en el ambiente de pruebas');
  end if;

  if updating
     and (:new.id_empresa <> :old.id_empresa
          or :new.id_proveedor <> :old.id_proveedor
          or :new.ambiente <> :old.ambiente) then
    raise_application_error(-20063,
      'La configuracion no cambia de empresa, proveedor ni ambiente: cree otra');
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_pedido_pago_valida
before insert or update on pedido_pago
for each row
declare
  v_estado_cfg   config_pago_empresa.estado%type;
  v_estado_prov  proveedor_pago.estado%type;
  v_minutos      config_pago_empresa.minutos_espera%type;
  v_estado_pago  pago.estado%type;
  v_monto_pago   pago.monto_gs%type;
  v_medio_pago   pago.medio_pago%type;
begin
  if inserting then
    if :new.estado <> 'CREADO' then
      raise_application_error(-20066, 'Un pedido de pago nace creado');
    end if;

    select c.estado, p.estado, c.minutos_espera
      into v_estado_cfg, v_estado_prov, v_minutos
      from config_pago_empresa c
      join proveedor_pago p on p.id_proveedor = c.id_proveedor
     where c.id_config = :new.id_config;

    if v_estado_cfg <> 'ACTIVA' or v_estado_prov <> 'ACTIVO' then
      raise_application_error(-20064,
        'La configuracion de pago o su proveedor no estan activos');
    end if;

    if :new.fecha_limite is null then
      :new.fecha_limite := systimestamp + numtodsinterval(v_minutos, 'MINUTE');
    end if;
  end if;

  if updating then
    if :new.id_empresa <> :old.id_empresa
       or :new.id_conexion <> :old.id_conexion
       or :new.id_config <> :old.id_config
       or :new.monto_gs <> :old.monto_gs
       or :new.moneda <> :old.moneda then
      raise_application_error(-20066, 'Los datos del pedido de pago no se modifican');
    end if;

    if :old.estado in ('RECHAZADO','CANCELADO','EXPIRADO','FALLIDO','REVERTIDO')
       and :new.estado <> :old.estado then
      raise_application_error(-20066, 'Un pedido de pago cerrado no cambia de estado');
    end if;

    if (:old.estado = 'CREADO'
        and :new.estado not in ('CREADO','EN_PROCESO','FALLIDO','CANCELADO'))
       or (:old.estado = 'EN_PROCESO'
           and :new.estado not in ('EN_PROCESO','APROBADO','RECHAZADO','CANCELADO','EXPIRADO'))
       or (:old.estado = 'APROBADO'
           and :new.estado not in ('APROBADO','REVERTIDO')) then
      raise_application_error(-20066, 'Transicion de estado no permitida para el pedido de pago');
    end if;

    if :new.estado = 'APROBADO' and :old.estado <> 'APROBADO' then
      if :new.id_pago is null then
        raise_application_error(-20067, 'Un pedido aprobado debe tener su pago confirmado');
      end if;
      select estado, monto_gs, medio_pago into v_estado_pago, v_monto_pago, v_medio_pago
        from pago where id_pago = :new.id_pago;
      if v_estado_pago <> 'CONFIRMADO'
         or v_monto_pago <> :new.monto_gs
         or v_medio_pago <> 'PASARELA' then
        raise_application_error(-20067,
          'El pago asociado debe estar confirmado, por pasarela y por el mismo monto del pedido');
      end if;
    end if;

    if :new.estado = 'REVERTIDO' and :old.estado <> 'REVERTIDO' then
      select estado into v_estado_pago from pago where id_pago = :new.id_pago;
      if v_estado_pago <> 'ANULADO' then
        raise_application_error(-20067,
          'El pago asociado debe estar anulado para revertir el pedido');
      end if;
    end if;
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_evpago_inmutable
before update or delete on evento_pago
for each row
begin
  raise_application_error(-20065, 'La traza de pagos online no se modifica ni se borra');
end;
/

-- ---------------------------------------------------------------------
-- Parametros por prestadora
-- ---------------------------------------------------------------------

create or replace trigger trg_parem_valida
before insert or update on parametro_empresa
for each row
declare
  v_codigo  parametro.codigo%type;
  v_min     parametro.valor_minimo%type;
  v_max     parametro.valor_maximo%type;
  v_accion  varchar2(6);
begin
  select codigo, valor_minimo, valor_maximo into v_codigo, v_min, v_max
    from parametro where id_parametro = :new.id_parametro;

  if :new.valor < v_min or :new.valor > v_max then
    raise_application_error(-20008,
      'El parametro ' || v_codigo || ' debe estar entre ' || v_min || ' y ' || v_max);
  end if;

  :new.fecha_modificacion := systimestamp;

  if inserting then
    v_accion := 'INSERT';
  else
    v_accion := 'UPDATE';
  end if;

  if inserting or :old.valor <> :new.valor then
    insert into auditoria_aplicativo
      (id_empresa, id_usuario, accion, entidad, id_registro, valor_anterior, valor_nuevo, detalle)
    values
      (:new.id_empresa, :new.id_usuario, v_accion,
       'PARAMETRO_EMPRESA', v_codigo,
       to_char(:old.valor), to_char(:new.valor), 'Cambio de parametro de la empresa');
  end if;
end;
/

create or replace trigger trg_parem_tope
for insert or update on parametro_empresa
compound trigger

  type t_fila is record (id_empresa number, id_parametro number, valor number);
  type t_filas is table of t_fila index by pls_integer;
  g_filas       t_filas;
  g_n           pls_integer := 0;
  v_codigo      parametro.codigo%type;
  v_es_sistema  empresa.es_sistema%type;
  v_id_plat     number;
  v_tasa        number;

  after each row is
  begin
    g_n := g_n + 1;
    g_filas(g_n).id_empresa   := :new.id_empresa;
    g_filas(g_n).id_parametro := :new.id_parametro;
    g_filas(g_n).valor        := :new.valor;
  end after each row;

  after statement is
  begin
    for i in 1 .. g_n loop
      select codigo into v_codigo from parametro where id_parametro = g_filas(i).id_parametro;
      select es_sistema into v_es_sistema from empresa where id_empresa = g_filas(i).id_empresa;

      if v_codigo = 'TASA_ACTIVA_BCP_PCT' and v_es_sistema <> 'S' then
        raise_application_error(-20018, 'La tasa del BCP solo se carga a nivel de plataforma');
      end if;

      if v_codigo = 'INTERES_MORA_ANUAL_PCT' then
        select id_empresa into v_id_plat from empresa where es_sistema = 'S';
        v_tasa := fn_parametro(v_id_plat, 'TASA_ACTIVA_BCP_PCT');
        if g_filas(i).valor > v_tasa then
          raise_application_error(-20019,
            'El interes moratorio no puede superar la tasa activa del BCP vigente (' || v_tasa || ' %)');
        end if;
      end if;
    end loop;
  end after statement;

end trg_parem_tope;
/

-- ---------------------------------------------------------------------
-- Auditoria de solo insercion
-- (el procedimiento de mantenimiento deshabilita estos triggers solo para
-- limpiar datos de prueba; nunca en produccion)
-- ---------------------------------------------------------------------

create or replace trigger trg_audapp_inmutable
before update or delete on auditoria_aplicativo
begin
  raise_application_error(-20010, 'La auditoria es de solo insercion: no se permite modificar ni borrar');
end;
/

create or replace trigger trg_auddb_inmutable
before update or delete on auditoria_db
begin
  raise_application_error(-20010, 'La auditoria es de solo insercion: no se permite modificar ni borrar');
end;
/

prompt 02_programacion.sql terminado
