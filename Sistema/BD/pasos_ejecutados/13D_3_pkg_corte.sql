-- 13D-3: PKG_CORTE. Corte y reactivacion del servicio, con orden al nodo (plan Estandar) o manual (plan Basico).
-- No confirma la transaccion: lo hace quien lo llama (el job diario, mas adelante).
-- Errores propios: ORA-20100 .. ORA-20101.
--
-- Flujo del corte:
--   programar_cortes  -> evento CORTE pendiente (con orden CERRAR si hay nodo activo, o manual si no)
--   marcar_orden_enviada -> la pasarela local tomo la orden
--   (el nodo confirma con una lectura de valvula CERRADA: PKG_NODO.recibir_lectura)
--   completar_eventos -> el evento queda EJECUTADO y la conexion CORTADO
--   registrar_aviso_erssan -> constancia del aviso al ERSSAN
-- Flujo de la reactivacion: igual, con orden ABRIR, cuando la conexion no debe nada.
-- Las reglas de las tablas siguen mandando: intimacion notificada y plazo vencido, plan de pago al dia, etc.

create or replace package pkg_corte as
  -- Deuda de la conexion sin cubrir (vencida o no), sin contar lo cubierto por un plan de pago al dia
  function deuda_sin_cubrir_gs(p_id_conexion in number) return number;

  procedure programar_cortes(
    p_id_empresa in  number,
    p_cortes     out number,
    p_errores    out number);

  procedure programar_reactivaciones(
    p_id_empresa     in  number,
    p_reactivaciones out number,
    p_errores        out number);

  -- La pasarela local tomo la orden para enviarla al nodo
  procedure marcar_orden_enviada(p_id_orden in number);

  -- Ejecuta un corte o reactivacion MANUAL (sin nodo)
  procedure ejecutar_manual(p_id_evento in number);

  -- Cierra los eventos cuyo nodo confirmo la orden
  procedure completar_eventos(
    p_id_empresa  in  number,
    p_completados out number);

  -- Vence las ordenes que el nodo no confirmo a tiempo (MINUTOS_CONFIRMACION_ORDEN)
  procedure expirar_ordenes(
    p_id_empresa in  number,
    p_expiradas  out number);

  -- El administrador anula un corte pendiente antes de ejecutarse
  procedure anular_corte(p_id_evento in number, p_motivo in varchar2);

  procedure registrar_aviso_erssan(
    p_id_evento          in number,
    p_fecha_notificacion in date,
    p_constancia         in varchar2);
end pkg_corte;
/

create or replace package body pkg_corte as

  function deuda_sin_cubrir_gs(p_id_conexion in number) return number is
    v_deuda_gs number;
  begin
    select nvl(sum(c.monto_total_gs - fn_aplicado_comprobante(c.id_comprobante)), 0)
      into v_deuda_gs
      from comprobante c
     where c.id_conexion = p_id_conexion
       and c.estado <> 'ANULADO'
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
       and fn_plan_cubre(c.id_comprobante) = 0;
    return v_deuda_gs;
  end deuda_sin_cubrir_gs;

  -- Nodo activo de la conexion si el plan de la prestadora mide; null si no hay
  function nodo_activo_de(p_id_empresa number, p_id_conexion number) return number is
    v_id_nodo number;
  begin
    if fn_plan_incluye(p_id_empresa, 'MEDICION') <> 'S' then
      return null;
    end if;
    select id_nodo into v_id_nodo
      from nodo
     where id_conexion = p_id_conexion and estado = 'ACTIVO'
     order by id_nodo desc
     fetch first 1 row only;
    return v_id_nodo;
  exception
    when no_data_found then return null;
  end nodo_activo_de;

  procedure programar_cortes(
    p_id_empresa in  number,
    p_cortes     out number,
    p_errores    out number)
  is
    v_id_usuario     number := fn_actor_auditoria(p_id_empresa, null);
    v_id_nodo        number;
    v_id_evento      number;
    v_dias_mora      number;
  begin
    p_cortes  := 0;
    p_errores := 0;

    for r_candidata in (
      select x.id_conexion, i.id_intimacion,
             (select min(c.id_comprobante) keep (dense_rank first order by c.fecha_vencimiento, c.id_comprobante)
                from comprobante c
               where c.id_conexion = x.id_conexion
                 and c.estado <> 'ANULADO'
                 and c.fecha_vencimiento < trunc(sysdate)
                 and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
                 and fn_plan_cubre(c.id_comprobante) = 0) as id_comprobante
        from conexion x
        join intimacion i on i.id_conexion = x.id_conexion and i.estado = 'NOTIFICADA'
       where x.id_empresa = p_id_empresa
         and x.estado = 'ACTIVA'
         and x.estado_servicio = 'EN_MORA'
         and trunc(sysdate) > pkg_mora.fecha_limite_intimacion(i.id_intimacion)
         and pkg_mora.deuda_vencida_gs(x.id_conexion) > 0
         and not exists (select 1 from evento_servicio e
                          where e.id_conexion = x.id_conexion and e.tipo = 'CORTE' and e.estado = 'PENDIENTE'))
    loop
      savepoint sp_corte;
      begin
        v_id_nodo := nodo_activo_de(p_id_empresa, r_candidata.id_conexion);
        select trunc(sysdate) - fecha_vencimiento into v_dias_mora
          from comprobante where id_comprobante = r_candidata.id_comprobante;

        insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_nodo, id_usuario, tipo,
                                     estado, medio, dias_mora, fecha_programada, detalle)
        values (p_id_empresa, r_candidata.id_conexion, r_candidata.id_comprobante, v_id_nodo, v_id_usuario,
                'CORTE', 'PENDIENTE', case when v_id_nodo is null then 'MANUAL' else 'AUTOMATICO' end,
                v_dias_mora, cast(systimestamp as timestamp), 'Intimacion ' || r_candidata.id_intimacion)
        returning id_evento into v_id_evento;

        if v_id_nodo is not null then
          insert into orden_nodo (id_empresa, id_nodo, id_evento, id_usuario, tipo, origen, contador_orden, estado)
          values (p_id_empresa, v_id_nodo, v_id_evento, v_id_usuario, 'CERRAR', 'AUTOMATICA', 0, 'PENDIENTE');
        end if;
        p_cortes := p_cortes + 1;
      exception
        when others then
          rollback to sp_corte;
          p_errores := p_errores + 1;
      end;
    end loop;
  end programar_cortes;

  procedure programar_reactivaciones(
    p_id_empresa     in  number,
    p_reactivaciones out number,
    p_errores        out number)
  is
    v_id_usuario     number := fn_actor_auditoria(p_id_empresa, null);
    v_id_nodo        number;
    v_id_evento      number;
  begin
    p_reactivaciones := 0;
    p_errores        := 0;

    for r_candidata in (
      select x.id_conexion,
             (select max(c.id_comprobante) from comprobante c
               where c.id_conexion = x.id_conexion and c.estado <> 'ANULADO') as id_comprobante
        from conexion x
       where x.id_empresa = p_id_empresa
         and x.estado = 'ACTIVA'
         and x.estado_servicio = 'CORTADO'
         and deuda_sin_cubrir_gs(x.id_conexion) = 0
         and not exists (select 1 from evento_servicio e
                          where e.id_conexion = x.id_conexion and e.tipo = 'REACTIVACION' and e.estado = 'PENDIENTE'))
    loop
      savepoint sp_reactivacion;
      begin
        v_id_nodo := nodo_activo_de(p_id_empresa, r_candidata.id_conexion);

        insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_nodo, id_usuario, tipo,
                                     estado, medio, fecha_solicitud, detalle)
        values (p_id_empresa, r_candidata.id_conexion, r_candidata.id_comprobante, v_id_nodo, v_id_usuario,
                'REACTIVACION', 'PENDIENTE', case when v_id_nodo is null then 'MANUAL' else 'AUTOMATICO' end,
                cast(systimestamp as timestamp), 'Deuda cancelada')
        returning id_evento into v_id_evento;

        if v_id_nodo is not null then
          insert into orden_nodo (id_empresa, id_nodo, id_evento, id_usuario, tipo, origen, contador_orden, estado)
          values (p_id_empresa, v_id_nodo, v_id_evento, v_id_usuario, 'ABRIR', 'AUTOMATICA', 0, 'PENDIENTE');
        end if;
        p_reactivaciones := p_reactivaciones + 1;
      exception
        when others then
          rollback to sp_reactivacion;
          p_errores := p_errores + 1;
      end;
    end loop;
  end programar_reactivaciones;

  procedure marcar_orden_enviada(p_id_orden in number) is
  begin
    update orden_nodo
       set estado = 'ENVIADA', fecha_envio = cast(systimestamp as timestamp), intentos = intentos + 1
     where id_orden = p_id_orden and estado = 'PENDIENTE';
    if sql%rowcount = 0 then
      raise_application_error(-20101, 'Solo se envia una orden pendiente');
    end if;
  end marcar_orden_enviada;

  procedure ejecutar_manual(p_id_evento in number) is
    v_id_conexion  number;
    v_tipo         evento_servicio.tipo%type;
    v_estado       evento_servicio.estado%type;
    v_medio        evento_servicio.medio%type;
  begin
    begin
      select id_conexion, tipo, estado, medio into v_id_conexion, v_tipo, v_estado, v_medio
        from evento_servicio where id_evento = p_id_evento for update;
    exception
      when no_data_found then
        raise_application_error(-20101, 'El evento no existe');
    end;
    if v_tipo not in ('CORTE', 'REACTIVACION') or v_estado <> 'PENDIENTE' or v_medio <> 'MANUAL' then
      raise_application_error(-20101, 'Solo se ejecuta a mano un corte o reactivacion MANUAL pendiente');
    end if;

    update evento_servicio
       set estado = 'EJECUTADO', fecha_ejecucion = cast(systimestamp as timestamp)
     where id_evento = p_id_evento;
    update conexion
       set estado_servicio = case v_tipo when 'CORTE' then 'CORTADO' else 'ACTIVO' end,
           fecha_modificacion = sysdate
     where id_conexion = v_id_conexion;
  end ejecutar_manual;

  procedure completar_eventos(
    p_id_empresa  in  number,
    p_completados out number)
  is
  begin
    p_completados := 0;
    for r_evento in (
      select e.id_evento, e.tipo, e.id_conexion, o.fecha_confirmacion
        from evento_servicio e
        join orden_nodo o on o.id_evento = e.id_evento and o.estado = 'CONFIRMADA'
       where e.id_empresa = p_id_empresa
         and e.estado = 'PENDIENTE'
         and e.id_nodo is not null
         and e.tipo in ('CORTE', 'REACTIVACION'))
    loop
      update evento_servicio
         set estado = 'EJECUTADO', fecha_ejecucion = r_evento.fecha_confirmacion
       where id_evento = r_evento.id_evento;
      update conexion
         set estado_servicio = case r_evento.tipo when 'CORTE' then 'CORTADO' else 'ACTIVO' end,
             fecha_modificacion = sysdate
       where id_conexion = r_evento.id_conexion;
      p_completados := p_completados + 1;
    end loop;
  end completar_eventos;

  procedure expirar_ordenes(
    p_id_empresa in  number,
    p_expiradas  out number)
  is
    v_minutos_espera  number := fn_parametro(p_id_empresa, 'MINUTOS_CONFIRMACION_ORDEN');
    v_id_tipo_alerta  number;
  begin
    p_expiradas := 0;
    select id_tipo_alerta into v_id_tipo_alerta from tipo_alerta where codigo = 'SIN_CONFIRMACION';

    for r_orden in (
      select o.id_orden, o.id_nodo, o.id_evento, o.tipo
        from orden_nodo o
       where o.id_empresa = p_id_empresa
         and o.estado in ('PENDIENTE', 'ENVIADA')
         and nvl(o.fecha_envio, o.fecha_creacion) < cast(systimestamp as timestamp) - numtodsinterval(v_minutos_espera, 'MINUTE'))
    loop
      update orden_nodo
         set estado = 'EXPIRADA',
             motivo_falla = 'El nodo no confirmo la orden en ' || v_minutos_espera || ' minutos'
       where id_orden = r_orden.id_orden;

      if r_orden.id_evento is not null then
        update evento_servicio
           set estado = 'FALLIDO', detalle = 'La orden ' || r_orden.tipo || ' expiro sin confirmacion del nodo'
         where id_evento = r_orden.id_evento and estado = 'PENDIENTE';
      end if;

      -- Una sola alerta abierta por nodo y tipo
      update alerta_nodo
         set ocurrencias = ocurrencias + 1, fecha_ultima = systimestamp
       where id_nodo = r_orden.id_nodo and id_tipo_alerta = v_id_tipo_alerta and estado <> 'RESUELTA';
      if sql%rowcount = 0 then
        insert into alerta_nodo (id_empresa, id_nodo, id_tipo_alerta, detalle)
        values (p_id_empresa, r_orden.id_nodo, v_id_tipo_alerta,
                'El nodo no confirmo la orden ' || r_orden.tipo || ' a tiempo');
      end if;
      p_expiradas := p_expiradas + 1;
    end loop;
  end expirar_ordenes;

  procedure anular_corte(p_id_evento in number, p_motivo in varchar2) is
    v_id_empresa  number;
    v_tipo        evento_servicio.tipo%type;
    v_estado      evento_servicio.estado%type;
    v_id_usuario  number;
  begin
    if trim(p_motivo) is null then
      raise_application_error(-20100, 'La anulacion del corte requiere un motivo');
    end if;
    begin
      select id_empresa, tipo, estado into v_id_empresa, v_tipo, v_estado
        from evento_servicio where id_evento = p_id_evento for update;
    exception
      when no_data_found then
        raise_application_error(-20100, 'El evento no existe');
    end;
    if v_tipo <> 'CORTE' or v_estado <> 'PENDIENTE' then
      raise_application_error(-20100, 'Solo se anula un corte pendiente');
    end if;

    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);
    update orden_nodo
       set estado = 'FALLIDA', motivo_falla = 'Corte anulado: ' || substr(p_motivo, 1, 200)
     where id_evento = p_id_evento and estado in ('PENDIENTE', 'ENVIADA');
    update evento_servicio
       set estado = 'ANULADO', motivo_anulacion = p_motivo,
           id_usuario_anulacion = v_id_usuario, fecha_anulacion = cast(systimestamp as timestamp)
     where id_evento = p_id_evento;
  end anular_corte;

  procedure registrar_aviso_erssan(
    p_id_evento          in number,
    p_fecha_notificacion in date,
    p_constancia         in varchar2)
  is
  begin
    update evento_servicio
       set fecha_notif_erssan = p_fecha_notificacion, constancia_erssan = p_constancia
     where id_evento = p_id_evento and tipo = 'CORTE' and estado = 'EJECUTADO';
    if sql%rowcount = 0 then
      raise_application_error(-20101, 'El aviso al ERSSAN se registra sobre un corte ejecutado');
    end if;
  end registrar_aviso_erssan;

end pkg_corte;
/

show errors package pkg_corte
show errors package body pkg_corte

begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
