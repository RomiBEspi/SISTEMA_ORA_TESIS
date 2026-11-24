-- 13D-1: PKG_MORA. Vencimiento de comprobantes, estado de mora, aviso previo de corte e intimacion.
-- No confirma la transaccion: lo hace quien lo llama (el job diario, mas adelante).
-- Errores propios: ORA-20090 .. ORA-20092.
--
-- Flujo:
--   1) actualizar_mora: los comprobantes vencidos sin pagar pasan a VENCIDO, se registra el evento MORA
--      y la conexion pasa a EN_MORA.
--   2) generar_avisos_corte: con DIAS_MORA_CORTE dias de mora (92 por defecto) se registra el AVISO_CORTE.
--   3) emitir_intimacion / registrar_notificacion_intimacion: el administrador envia el telegrama colacionado
--      (o nota) y registra su constancia y su notificacion. El plazo corre en dias habiles.
--   4) regularizar_conexiones: si la deuda se cancela, se cierra la intimacion y la conexion vuelve a ACTIVO.

create or replace package pkg_mora as
  -- Deuda vencida y sin cubrir (ni pago ni plan de pago vigente y al dia) de una conexion
  function deuda_vencida_gs(p_id_conexion in number) return number;

  procedure actualizar_mora(
    p_id_empresa            in  number,
    p_comprobantes_vencidos out number,
    p_eventos_mora          out number,
    p_conexiones_en_mora    out number);

  procedure generar_avisos_corte(
    p_id_empresa in  number,
    p_avisos     out number);

  -- Emite la intimacion previa al corte. p_fecha_emision permite registrar una intimacion enviada antes.
  function emitir_intimacion(
    p_id_conexion       in number,
    p_medio             in varchar2,
    p_numero_constancia in varchar2,
    p_fecha_emision     in date default null) return number;

  procedure registrar_notificacion_intimacion(
    p_id_intimacion      in number,
    p_fecha_notificacion in date,
    p_fecha_recepcion    in date default null);

  -- Ultimo dia del plazo de la intimacion (dias habiles, o la prorroga si es posterior)
  function fecha_limite_intimacion(p_id_intimacion in number) return date;

  procedure regularizar_conexiones(
    p_id_empresa               in  number,
    p_conexiones_normalizadas  out number,
    p_intimaciones_cerradas    out number);
end pkg_mora;
/

create or replace package body pkg_mora as

  function deuda_vencida_gs(p_id_conexion in number) return number is
    v_deuda_gs number;
  begin
    select nvl(sum(c.monto_total_gs - fn_aplicado_comprobante(c.id_comprobante)), 0)
      into v_deuda_gs
      from comprobante c
     where c.id_conexion = p_id_conexion
       and c.estado <> 'ANULADO'
       and c.fecha_vencimiento < trunc(sysdate)
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
       and fn_plan_cubre(c.id_comprobante) = 0;
    return v_deuda_gs;
  end deuda_vencida_gs;

  procedure actualizar_mora(
    p_id_empresa            in  number,
    p_comprobantes_vencidos out number,
    p_eventos_mora          out number,
    p_conexiones_en_mora    out number)
  is
    v_id_usuario number := fn_actor_auditoria(p_id_empresa, null);
  begin
    p_comprobantes_vencidos := 0;
    p_eventos_mora          := 0;
    p_conexiones_en_mora    := 0;

    -- 1. Comprobantes emitidos cuyo vencimiento paso y siguen con saldo
    update comprobante c
       set estado = 'VENCIDO'
     where c.id_empresa = p_id_empresa
       and c.estado = 'EMITIDO'
       and c.fecha_vencimiento < trunc(sysdate)
       and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante);
    p_comprobantes_vencidos := sql%rowcount;

    -- 2. Un evento MORA por comprobante vencido y sin cubrir (no se repite)
    for r_comprobante in (
      select c.id_comprobante, c.id_conexion, trunc(sysdate) - c.fecha_vencimiento as dias_mora
        from comprobante c
       where c.id_empresa = p_id_empresa
         and c.estado = 'VENCIDO'
         and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
         and fn_plan_cubre(c.id_comprobante) = 0
         and not exists (select 1 from evento_servicio e
                          where e.id_comprobante = c.id_comprobante and e.tipo = 'MORA'))
    loop
      insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado,
                                   medio, dias_mora, fecha_ejecucion)
      values (p_id_empresa, r_comprobante.id_conexion, r_comprobante.id_comprobante, v_id_usuario,
              'MORA', 'EJECUTADO', 'AUTOMATICO', r_comprobante.dias_mora, systimestamp);
      p_eventos_mora := p_eventos_mora + 1;
    end loop;

    -- 3. Conexiones activas con deuda vencida sin cubrir pasan a EN_MORA
    update conexion x
       set estado_servicio = 'EN_MORA', fecha_modificacion = sysdate
     where x.id_empresa = p_id_empresa
       and x.estado = 'ACTIVA'
       and x.estado_servicio = 'ACTIVO'
       and deuda_vencida_gs(x.id_conexion) > 0;
    p_conexiones_en_mora := sql%rowcount;
  end actualizar_mora;

  procedure generar_avisos_corte(
    p_id_empresa in  number,
    p_avisos     out number)
  is
    v_id_usuario        number := fn_actor_auditoria(p_id_empresa, null);
    v_dias_mora_corte   number := fn_parametro(p_id_empresa, 'DIAS_MORA_CORTE');
  begin
    p_avisos := 0;

    -- Por conexion en mora: su comprobante sin cubrir mas antiguo, si ya supera los dias de mora del corte
    for r_aviso in (
      select c.id_conexion,
             min(c.id_comprobante) keep (dense_rank first order by c.fecha_vencimiento, c.id_comprobante) as id_comprobante,
             trunc(sysdate) - min(c.fecha_vencimiento) as dias_mora
        from comprobante c
        join conexion x on x.id_conexion = c.id_conexion
       where c.id_empresa = p_id_empresa
         and x.estado_servicio = 'EN_MORA'
         and c.estado <> 'ANULADO'
         and c.fecha_vencimiento < trunc(sysdate)
         and c.monto_total_gs > fn_aplicado_comprobante(c.id_comprobante)
         and fn_plan_cubre(c.id_comprobante) = 0
       group by c.id_conexion
      having min(c.fecha_vencimiento) <= trunc(sysdate) - v_dias_mora_corte)
    loop
      declare
        v_avisos_previos number;
      begin
        select count(*) into v_avisos_previos
          from evento_servicio e
         where e.id_conexion = r_aviso.id_conexion
           and e.id_comprobante = r_aviso.id_comprobante
           and e.tipo = 'AVISO_CORTE';
        if v_avisos_previos = 0 then
          insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado,
                                       medio, dias_mora, fecha_ejecucion)
          values (p_id_empresa, r_aviso.id_conexion, r_aviso.id_comprobante, v_id_usuario,
                  'AVISO_CORTE', 'EJECUTADO', 'AUTOMATICO', r_aviso.dias_mora, systimestamp);
          p_avisos := p_avisos + 1;
        end if;
      end;
    end loop;
  end generar_avisos_corte;

  function emitir_intimacion(
    p_id_conexion       in number,
    p_medio             in varchar2,
    p_numero_constancia in varchar2,
    p_fecha_emision     in date default null) return number
  is
    v_id_empresa                number;
    v_id_usuario                number;
    v_intimaciones_abiertas     number;
    v_deuda_acumulada_gs        number;
    v_id_tarifa                 number;
    v_costo_desconexion_gs      number := 0;
    v_costo_reconexion_gs       number := 0;
    v_plazo_dias                number;
    v_id_intimacion             number;
  begin
    begin
      select id_empresa into v_id_empresa from conexion where id_conexion = p_id_conexion;
    exception
      when no_data_found then
        raise_application_error(-20091, 'La conexion no existe');
    end;

    select count(*) into v_intimaciones_abiertas
      from intimacion
     where id_conexion = p_id_conexion and estado in ('EMITIDA', 'NOTIFICADA');
    if v_intimaciones_abiertas > 0 then
      raise_application_error(-20090, 'La conexion ya tiene una intimacion abierta');
    end if;

    v_deuda_acumulada_gs := deuda_vencida_gs(p_id_conexion);
    if v_deuda_acumulada_gs <= 0 then
      raise_application_error(-20091, 'La conexion no tiene deuda vencida sin cubrir');
    end if;

    -- Cargos de desconexion y reconexion de la tarifa vigente (cero si la tarifa no los define)
    v_id_tarifa := pkg_facturacion.tarifa_vigente(v_id_empresa, trunc(sysdate));
    if v_id_tarifa is not null then
      select nvl(max(case when t.codigo = 'CARGO_DESCONEXION' then tc.valor_gs end), 0),
             nvl(max(case when t.codigo = 'CARGO_RECONEXION' then tc.valor_gs end), 0)
        into v_costo_desconexion_gs, v_costo_reconexion_gs
        from tarifa_cargo tc join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
       where tc.id_tarifa = v_id_tarifa;
    end if;

    v_plazo_dias := fn_parametro(v_id_empresa, 'DIAS_GRACIA_CORTE');
    v_id_usuario := fn_actor_auditoria(v_id_empresa, null);

    insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia,
                            deuda_acumulada_gs, costo_desconexion_gs, costo_reconexion_gs,
                            plazo_dias, fecha_emision)
    values (v_id_empresa, p_id_conexion, v_id_usuario, p_medio, p_numero_constancia,
            v_deuda_acumulada_gs, round(v_costo_desconexion_gs, 0), round(v_costo_reconexion_gs, 0),
            v_plazo_dias, nvl(p_fecha_emision, trunc(sysdate)))
    returning id_intimacion into v_id_intimacion;

    return v_id_intimacion;
  end emitir_intimacion;

  procedure registrar_notificacion_intimacion(
    p_id_intimacion      in number,
    p_fecha_notificacion in date,
    p_fecha_recepcion    in date default null)
  is
  begin
    update intimacion
       set estado = 'NOTIFICADA',
           fecha_notificacion = p_fecha_notificacion,
           fecha_recepcion = p_fecha_recepcion
     where id_intimacion = p_id_intimacion and estado = 'EMITIDA';
    if sql%rowcount = 0 then
      raise_application_error(-20092, 'Solo se notifica una intimacion que esta emitida');
    end if;
  end registrar_notificacion_intimacion;

  function fecha_limite_intimacion(p_id_intimacion in number) return date is
    v_fecha_limite date;
  begin
    select greatest(fn_fecha_limite(nvl(i.fecha_recepcion, i.fecha_notificacion), i.plazo_dias, i.plazo_tipo),
                    nvl(i.fecha_prorroga, i.fecha_notificacion))
      into v_fecha_limite
      from intimacion i
     where i.id_intimacion = p_id_intimacion and i.fecha_notificacion is not null;
    return v_fecha_limite;
  exception
    when no_data_found then
      return null;
  end fecha_limite_intimacion;

  procedure regularizar_conexiones(
    p_id_empresa               in  number,
    p_conexiones_normalizadas  out number,
    p_intimaciones_cerradas    out number)
  is
  begin
    p_conexiones_normalizadas := 0;
    p_intimaciones_cerradas   := 0;

    -- Intimaciones abiertas de conexiones que ya no deben nada vencido
    for r_intimacion in (
      select i.id_intimacion, i.estado
        from intimacion i
       where i.id_empresa = p_id_empresa
         and i.estado in ('EMITIDA', 'NOTIFICADA')
         and deuda_vencida_gs(i.id_conexion) = 0)
    loop
      if r_intimacion.estado = 'NOTIFICADA' then
        update intimacion set estado = 'REGULARIZADA', motivo_cierre = 'Deuda regularizada'
         where id_intimacion = r_intimacion.id_intimacion;
      else
        update intimacion set estado = 'ANULADA', motivo_cierre = 'Deuda regularizada antes de notificar'
         where id_intimacion = r_intimacion.id_intimacion;
      end if;
      p_intimaciones_cerradas := p_intimaciones_cerradas + 1;
    end loop;

    -- Conexiones en mora que quedaron al dia
    update conexion x
       set estado_servicio = 'ACTIVO', fecha_modificacion = sysdate
     where x.id_empresa = p_id_empresa
       and x.estado_servicio = 'EN_MORA'
       and deuda_vencida_gs(x.id_conexion) = 0;
    p_conexiones_normalizadas := sql%rowcount;
  end regularizar_conexiones;

end pkg_mora;
/

show errors package pkg_mora
show errors package body pkg_mora

begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
