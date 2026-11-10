create or replace function fn_fecha_limite(p_fecha_base date, p_dias number, p_tipo varchar2)
return date
is
  v_fecha     date;
  v_resta     number := p_dias;
  v_dia       varchar2(3);
  v_feriados  number;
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
    v_dia := to_char(v_fecha, 'DY', 'NLS_DATE_LANGUAGE=ENGLISH');
    select count(*) into v_feriados from feriado where fecha = v_fecha;
    if v_dia not in ('SAT','SUN') and v_feriados = 0 then
      v_resta := v_resta - 1;
    end if;
  end loop;
  return v_fecha;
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

begin
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','VIEW')) loop
    execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
  end loop;
end;
/
