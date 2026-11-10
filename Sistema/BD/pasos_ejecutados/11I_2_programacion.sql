-- =====================================================================
-- AGUATERA - Paso 11I: seguimiento del nodo y ordenes de cierre y apertura
-- Estado que reporta el nodo en cada lectura; ORDEN_NODO con contador anti-repeticion asignado por la base;
-- un corte o reactivacion por nodo solo se ejecuta con la orden confirmada; vista V_NODO_SEGUIMIENTO.
-- Orden: 11I_1 (estructura y permisos), 11I_2 (triggers, vista y recompilacion), 11I_3 (pruebas y limpieza).
-- RF propuestos: RF-44 (estado del nodo), RF-45 (ordenes al nodo), RF-46 (seguimiento actual de cada nodo).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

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

create or replace view v_nodo_seguimiento as
select n.id_nodo,
       n.id_empresa,
       n.id_conexion,
       n.codigo,
       n.estado as estado_nodo,
       l.fecha_medicion as ultima_medicion,
       l.fecha_recepcion as ultima_recepcion,
       round((cast(systimestamp as date) - cast(l.fecha_recepcion as date)) * 1440) as minutos_sin_datos,
       l.litros_acumulados,
       l.estado_valvula,
       l.rssi_dbm,
       l.snr_db,
       l.bateria_mv,
       l.version_firmware,
       (select count(*) from alerta_nodo a
         where a.id_nodo = n.id_nodo and a.estado <> 'RESUELTA') as alertas_abiertas,
       o.tipo as ultima_orden_tipo,
       o.estado as ultima_orden_estado,
       o.fecha_creacion as ultima_orden_fecha
  from nodo n
  left join (select x.*, row_number() over (partition by x.id_nodo
                                            order by x.fecha_recepcion desc, x.id_lectura desc) as rn
               from lectura x) l
         on l.id_nodo = n.id_nodo and l.rn = 1
  left join (select y.*, row_number() over (partition by y.id_nodo
                                            order by y.contador_orden desc) as rn
               from orden_nodo y) o
         on o.id_nodo = n.id_nodo and o.rn = 1;

begin
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','VIEW')) loop
    execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
  end loop;
end;
/
