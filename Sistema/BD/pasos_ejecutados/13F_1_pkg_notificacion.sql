-- 13F-1: PKG_NOTIFICACION. Arma las notificaciones (correo y WhatsApp) a partir de las plantillas de cada prestadora.
-- No confirma la transaccion: lo hace quien lo llama (el job diario, mas adelante).
-- Errores propios: ORA-20120 (datos de la notificacion), ORA-20121 (estado del envio).
--
-- Flujo:
--   1) notificar_comprobante / notificar_pago / notificar_evento arman la notificacion de un hecho concreto.
--      generar_pendientes recorre los hechos recientes que todavia no se notificaron (para el job diario).
--   2) Por cada canal activo (CORREO, WHATSAPP) con plantilla se crea un envio PENDIENTE. Si la persona no tiene
--      correo o telefono, el envio queda OMITIDO. SMS no se envia (hay plantillas, pero ya no es canal del sistema).
--   3) El proceso externo que envia (correo / WhatsApp) toma los PENDIENTE y reporta con marcar_envio.
--      reintentar_fallidos vuelve a poner en cola los fallidos que no llegaron al maximo de intentos.
-- En los envios por CORREO, la primera linea del mensaje es el asunto y el resto es el cuerpo.

create or replace package pkg_notificacion as
  -- Valores de los marcadores de la plantilla, por ejemplo v('nombre') := 'Ana'
  type t_valores is table of varchar2(500) index by varchar2(30);

  -- Crea la notificacion y sus envios. Es idempotente: el mismo hecho y tipo no se notifica dos veces
  -- (devuelve la notificacion existente).
  function crear(
    p_id_empresa      in number,
    p_id_persona      in number,
    p_codigo_tipo     in varchar2,
    p_entidad_origen  in varchar2,
    p_id_origen       in number,
    p_valores         in t_valores) return number;

  function notificar_comprobante(p_id_comprobante in number) return number;
  function notificar_pago(p_id_pago in number) return number;
  -- MORA -> DEUDA_ACUMULADA; AVISO_CORTE, CORTE y REACTIVACION con su propio tipo. Otros tipos: no notifica (null)
  function notificar_evento(p_id_evento in number) return number;

  procedure generar_pendientes(
    p_id_empresa  in  number,
    p_dias_atras  in  number,
    p_creadas     out number);

  procedure marcar_envio(
    p_id_envio      in number,
    p_estado        in varchar2,
    p_id_proveedor  in varchar2 default null,
    p_error         in varchar2 default null);

  procedure reintentar_fallidos(
    p_id_empresa     in  number,
    p_intentos_max   in  number,
    p_reencolados    out number);
end pkg_notificacion;
/

create or replace package body pkg_notificacion as

  function formato_gs(p_monto number) return varchar2 is
  begin
    return to_char(round(nvl(p_monto, 0)), 'FM999G999G999G990', 'NLS_NUMERIC_CHARACTERS='',.''');
  end;

  function formato_fecha(p_fecha date) return varchar2 is
  begin
    return to_char(p_fecha, 'DD/MM/YYYY');
  end;

  -- Reemplaza cada {{marcador}} por su valor; los marcadores sin valor quedan vacios
  function armar_texto(p_plantilla varchar2, p_valores t_valores) return varchar2 is
    v_texto  varchar2(4000) := p_plantilla;
    v_clave  varchar2(30)   := p_valores.first;
  begin
    while v_clave is not null loop
      v_texto := replace(v_texto, '{{' || v_clave || '}}', p_valores(v_clave));
      v_clave := p_valores.next(v_clave);
    end loop;
    return regexp_replace(v_texto, '\{\{[a-z_]+\}\}', '');
  end;

  function datos_empresa(p_id_empresa number, p_valores in out nocopy t_valores) return boolean is
    v_nombre    empresa.nombre%type;
    v_telefono  empresa.telefono%type;
    v_email     empresa.email%type;
  begin
    select nombre, telefono, email into v_nombre, v_telefono, v_email from empresa where id_empresa = p_id_empresa;
    p_valores('empresa')  := v_nombre;
    p_valores('contacto') := case when v_telefono is not null and v_email is not null then v_telefono || ' / ' || v_email
                                  else nvl(v_telefono, nvl(v_email, v_nombre)) end;
    return true;
  exception
    when no_data_found then return false;
  end;

  function crear(
    p_id_empresa      in number,
    p_id_persona      in number,
    p_codigo_tipo     in varchar2,
    p_entidad_origen  in varchar2,
    p_id_origen       in number,
    p_valores         in t_valores) return number
  is
    v_id_tipo_notificacion  number;
    v_id_notificacion       number;
    v_id_usuario            number;
    v_nombre_persona        varchar2(220);
    v_email_persona         persona.email%type;
    v_telefono_persona      persona.telefono%type;
    v_valores               t_valores := p_valores;
    v_texto                 varchar2(4000);
    v_destino               varchar2(150);
  begin
    begin
      select id_tipo_notificacion into v_id_tipo_notificacion
        from tipo_notificacion where codigo = p_codigo_tipo and estado = 'ACTIVO';
    exception
      when no_data_found then
        raise_application_error(-20120, 'El tipo de notificacion ' || p_codigo_tipo || ' no existe o esta inactivo');
    end;

    begin
      select nombre || ' ' || apellido, email, telefono
        into v_nombre_persona, v_email_persona, v_telefono_persona
        from persona where id_persona = p_id_persona and id_empresa = p_id_empresa;
    exception
      when no_data_found then
        raise_application_error(-20120, 'La persona no existe en esa prestadora');
    end;

    -- El mismo hecho y tipo no se notifica dos veces
    begin
      select min(id_notificacion) into v_id_notificacion
        from notificacion
       where id_empresa = p_id_empresa and id_tipo_notificacion = v_id_tipo_notificacion
         and entidad_origen = p_entidad_origen and id_origen = p_id_origen and id_persona = p_id_persona;
      if v_id_notificacion is not null then
        return v_id_notificacion;
      end if;
    end;

    if not datos_empresa(p_id_empresa, v_valores) then
      raise_application_error(-20120, 'La prestadora no existe');
    end if;
    v_valores('nombre') := v_nombre_persona;
    -- Los valores que mando quien llama prevalecen sobre los de la prestadora
    declare
      v_clave varchar2(30) := p_valores.first;
    begin
      while v_clave is not null loop
        v_valores(v_clave) := p_valores(v_clave);
        v_clave := p_valores.next(v_clave);
      end loop;
    end;

    v_id_usuario := fn_actor_auditoria(p_id_empresa, null);
    insert into notificacion (id_empresa, id_persona, id_tipo_notificacion, id_usuario, entidad_origen, id_origen)
    values (p_id_empresa, p_id_persona, v_id_tipo_notificacion, v_id_usuario, p_entidad_origen, p_id_origen)
    returning id_notificacion into v_id_notificacion;

    for r_plantilla in (
      select canal, asunto, cuerpo
        from plantilla_notificacion
       where id_empresa = p_id_empresa and id_tipo_notificacion = v_id_tipo_notificacion
         and estado = 'ACTIVA' and canal in ('CORREO', 'WHATSAPP'))
    loop
      v_destino := case r_plantilla.canal when 'CORREO' then v_email_persona else v_telefono_persona end;
      v_texto   := armar_texto(r_plantilla.cuerpo, v_valores);
      if r_plantilla.canal = 'CORREO' then
        v_texto := armar_texto(r_plantilla.asunto, v_valores) || chr(10) || v_texto;
      end if;

      insert into notificacion_envio (id_empresa, id_notificacion, canal, destino, mensaje, estado)
      values (p_id_empresa, v_id_notificacion, r_plantilla.canal, v_destino, substr(v_texto, 1, 2000),
              case when v_destino is null then 'OMITIDO' else 'PENDIENTE' end);
    end loop;

    return v_id_notificacion;
  end crear;

  function notificar_comprobante(p_id_comprobante in number) return number is
    v_valores        t_valores;
    v_id_empresa     number;
    v_id_persona     number;
    v_numero         comprobante.numero%type;
    v_periodo        date;
    v_monto_total_gs number;
    v_vencimiento    date;
  begin
    begin
      select id_empresa, id_persona, numero, periodo, monto_total_gs, fecha_vencimiento
        into v_id_empresa, v_id_persona, v_numero, v_periodo, v_monto_total_gs, v_vencimiento
        from comprobante where id_comprobante = p_id_comprobante and estado <> 'ANULADO';
    exception
      when no_data_found then
        raise_application_error(-20120, 'El comprobante no existe o esta anulado');
    end;
    v_valores('numero')      := v_numero;
    v_valores('periodo')     := to_char(v_periodo, 'MM/YYYY');
    v_valores('monto')       := formato_gs(v_monto_total_gs);
    v_valores('vencimiento') := formato_fecha(v_vencimiento);
    return crear(v_id_empresa, v_id_persona, 'COMPROBANTE_EMITIDO', 'COMPROBANTE', p_id_comprobante, v_valores);
  end notificar_comprobante;

  function notificar_pago(p_id_pago in number) return number is
    v_valores        t_valores;
    v_id_empresa     number;
    v_id_conexion    number;
    v_id_persona     number;
    v_monto_gs       number;
    v_estado         pago.estado%type;
    v_referencia     pago.referencia_externa%type;
    v_comprobantes   varchar2(300);
  begin
    begin
      select p.id_empresa, p.id_conexion, c.id_persona, p.monto_gs, p.estado, p.referencia_externa
        into v_id_empresa, v_id_conexion, v_id_persona, v_monto_gs, v_estado, v_referencia
        from pago p join conexion c on c.id_conexion = p.id_conexion
       where p.id_pago = p_id_pago;
    exception
      when no_data_found then
        raise_application_error(-20120, 'El pago no existe');
    end;
    if v_estado <> 'CONFIRMADO' then
      raise_application_error(-20120, 'Solo se notifica un pago confirmado');
    end if;

    select listagg(numero, ', ') within group (order by numero)
      into v_comprobantes
      from (select distinct k.numero
              from pago_aplicacion a join comprobante k on k.id_comprobante = a.id_comprobante
             where a.id_pago = p_id_pago and a.estado = 'VIGENTE');

    v_valores('monto')  := formato_gs(v_monto_gs);
    v_valores('numero') := nvl(v_comprobantes, v_referencia);
    v_valores('saldo')  := formato_gs(pkg_pagos.deuda_conexion(v_id_conexion));
    return crear(v_id_empresa, v_id_persona, 'PAGO_RECIBIDO', 'PAGO', p_id_pago, v_valores);
  end notificar_pago;

  function notificar_evento(p_id_evento in number) return number is
    v_valores        t_valores;
    v_id_empresa     number;
    v_id_conexion    number;
    v_id_persona     number;
    v_id_comprobante number;
    v_tipo_evento    evento_servicio.tipo%type;
    v_estado         evento_servicio.estado%type;
    v_dias_mora      number;
    v_fecha_ejec     date;
    v_codigo_tipo    varchar2(30);
    v_numero         comprobante.numero%type;
    v_vencimiento    date;
  begin
    begin
      select e.id_empresa, e.id_conexion, c.id_persona, e.id_comprobante, e.tipo, e.estado, e.dias_mora,
             cast(e.fecha_ejecucion as date)
        into v_id_empresa, v_id_conexion, v_id_persona, v_id_comprobante, v_tipo_evento, v_estado, v_dias_mora,
             v_fecha_ejec
        from evento_servicio e join conexion c on c.id_conexion = e.id_conexion
       where e.id_evento = p_id_evento;
    exception
      when no_data_found then
        raise_application_error(-20120, 'El evento no existe');
    end;

    if v_estado <> 'EJECUTADO' then
      return null;
    end if;
    v_codigo_tipo := case v_tipo_evento
                       when 'MORA'          then 'DEUDA_ACUMULADA'
                       when 'AVISO_CORTE'   then 'AVISO_CORTE'
                       when 'CORTE'         then 'CORTE'
                       when 'REACTIVACION'  then 'REACTIVACION'
                     end;
    if v_codigo_tipo is null then
      return null;
    end if;

    select numero, fecha_vencimiento into v_numero, v_vencimiento
      from comprobante where id_comprobante = v_id_comprobante;
    v_valores('numero')      := v_numero;
    v_valores('vencimiento') := formato_fecha(v_vencimiento);
    v_valores('dias_mora')   := to_char(v_dias_mora);
    v_valores('fecha')       := formato_fecha(nvl(v_fecha_ejec, trunc(sysdate)));

    if v_codigo_tipo in ('DEUDA_ACUMULADA', 'AVISO_CORTE') then
      v_valores('saldo') := formato_gs(pkg_mora.deuda_vencida_gs(v_id_conexion));
    elsif v_codigo_tipo = 'CORTE' then
      v_valores('saldo') := formato_gs(pkg_corte.deuda_sin_cubrir_gs(v_id_conexion));
    end if;

    -- Fecha desde la que se puede cortar: el plazo de la intimacion corre en dias habiles
    if v_codigo_tipo = 'AVISO_CORTE' then
      v_valores('fecha_corte') := formato_fecha(
        fn_fecha_limite(trunc(sysdate), fn_parametro(v_id_empresa, 'DIAS_GRACIA_CORTE'), 'HABILES') + 1);
    elsif v_codigo_tipo = 'CORTE' then
      v_valores('fecha_corte') := formato_fecha(nvl(v_fecha_ejec, trunc(sysdate)));
    end if;

    return crear(v_id_empresa, v_id_persona, v_codigo_tipo, 'EVENTO_SERVICIO', p_id_evento, v_valores);
  end notificar_evento;

  procedure generar_pendientes(
    p_id_empresa  in  number,
    p_dias_atras  in  number,
    p_creadas     out number)
  is
    v_desde          timestamp := cast(systimestamp as timestamp) - numtodsinterval(p_dias_atras, 'DAY');
    v_id_notificacion number;
  begin
    p_creadas := 0;

    for r_comprobante in (
      select c.id_comprobante from comprobante c
       where c.id_empresa = p_id_empresa and c.tipo = 'MENSUAL' and c.estado <> 'ANULADO'
         and c.fecha_emision >= v_desde
         and not exists (select 1 from notificacion n join tipo_notificacion t on t.id_tipo_notificacion = n.id_tipo_notificacion
                          where n.entidad_origen = 'COMPROBANTE' and n.id_origen = c.id_comprobante
                            and t.codigo = 'COMPROBANTE_EMITIDO'))
    loop
      v_id_notificacion := notificar_comprobante(r_comprobante.id_comprobante);
      p_creadas := p_creadas + 1;
    end loop;

    for r_pago in (
      select p.id_pago from pago p
       where p.id_empresa = p_id_empresa and p.estado = 'CONFIRMADO' and p.fecha_pago >= v_desde
         and not exists (select 1 from notificacion n join tipo_notificacion t on t.id_tipo_notificacion = n.id_tipo_notificacion
                          where n.entidad_origen = 'PAGO' and n.id_origen = p.id_pago and t.codigo = 'PAGO_RECIBIDO'))
    loop
      v_id_notificacion := notificar_pago(r_pago.id_pago);
      p_creadas := p_creadas + 1;
    end loop;

    for r_evento in (
      select e.id_evento from evento_servicio e
       where e.id_empresa = p_id_empresa and e.estado = 'EJECUTADO'
         and e.tipo in ('MORA', 'AVISO_CORTE', 'CORTE', 'REACTIVACION')
         and e.fecha_ejecucion >= v_desde
         and not exists (select 1 from notificacion n where n.entidad_origen = 'EVENTO_SERVICIO' and n.id_origen = e.id_evento))
    loop
      v_id_notificacion := notificar_evento(r_evento.id_evento);
      if v_id_notificacion is not null then
        p_creadas := p_creadas + 1;
      end if;
    end loop;
  end generar_pendientes;

  procedure marcar_envio(
    p_id_envio      in number,
    p_estado        in varchar2,
    p_id_proveedor  in varchar2 default null,
    p_error         in varchar2 default null)
  is
    v_estado_actual  notificacion_envio.estado%type;
  begin
    begin
      select estado into v_estado_actual from notificacion_envio where id_envio = p_id_envio for update;
    exception
      when no_data_found then
        raise_application_error(-20121, 'El envio no existe');
    end;

    if p_estado not in ('ENVIADO', 'ENTREGADO', 'FALLIDO') then
      raise_application_error(-20121, 'El estado del envio debe ser ENVIADO, ENTREGADO o FALLIDO');
    end if;
    if v_estado_actual not in ('PENDIENTE', 'ENVIADO') then
      raise_application_error(-20121, 'Un envio ' || v_estado_actual || ' ya no cambia de estado');
    end if;
    if p_estado = 'FALLIDO' and trim(p_error) is null then
      raise_application_error(-20121, 'Un envio fallido requiere el motivo del error');
    end if;

    update notificacion_envio
       set estado        = p_estado,
           intentos      = intentos + case when v_estado_actual = 'PENDIENTE' then 1 else 0 end,
           id_proveedor  = nvl(p_id_proveedor, id_proveedor),
           error         = case when p_estado = 'FALLIDO' then substr(p_error, 1, 250) else null end,
           fecha_envio   = case when p_estado in ('ENVIADO', 'ENTREGADO') then nvl(fecha_envio, systimestamp) else fecha_envio end,
           fecha_entrega = case when p_estado = 'ENTREGADO' then systimestamp else fecha_entrega end
     where id_envio = p_id_envio;
  end marcar_envio;

  procedure reintentar_fallidos(
    p_id_empresa     in  number,
    p_intentos_max   in  number,
    p_reencolados    out number)
  is
  begin
    update notificacion_envio
       set estado = 'PENDIENTE', error = null
     where id_empresa = p_id_empresa and estado = 'FALLIDO' and intentos < p_intentos_max;
    p_reencolados := sql%rowcount;
  end reintentar_fallidos;

end pkg_notificacion;
/

show errors package pkg_notificacion
show errors package body pkg_notificacion

begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
