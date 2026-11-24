-- 13I-1: PKG_PROCESO_DIARIO. Une los procesos de negocio en una sola corrida diaria por prestadora.
-- ejecutar_empresa no confirma la transaccion (lo hace el llamador); ejecutar_todas confirma por prestadora.
-- Error propio: ORA-20140 (la corrida termino con pasos fallidos; el mensaje los lista).
--
-- Orden de los pasos (cada uno corre aislado: si uno falla se deshace solo ese paso y siguen los demas):
--    1 emision        emite el periodo anterior (repetible: omite lo ya emitido; toma las conexiones nuevas)
--    2 pedidos        vence los pedidos de pago online sin respuesta
--    3 planes         planes vigentes con una cuota vencida -> INCUMPLIDO; entregas sin pagar -> ANULADO
--    4 mora           comprobantes vencidos -> VENCIDO, evento MORA y conexion EN_MORA
--    5 avisos         aviso previo de corte (DIAS_MORA_CORTE dias de mora)
--    6 regularizacion conexiones sin deuda vuelven a ACTIVO y cierran su intimacion
--    7 cortes         programa los cortes con intimacion notificada y plazo vencido
--    8 reactivaciones programa la reactivacion de las conexiones cortadas que ya no deben
--    9 eventos        cierra los eventos cuya orden confirmo el nodo
--   10 ordenes        vence las ordenes que el nodo no confirmo a tiempo
--   11 notificaciones arma las notificaciones de lo ocurrido en los ultimos DIAS_NOTIFICACION dias
--   12 reintentos     vuelve a encolar los envios fallidos (hasta INTENTOS_ENVIO)
-- La intimacion previa al corte NO se emite sola: la firma y la envia el administrador (telegrama colacionado).

create or replace package pkg_proceso_diario as
  DIAS_NOTIFICACION  constant number := 3;
  INTENTOS_ENVIO     constant number := 3;

  procedure ejecutar_empresa(
    p_id_empresa in  number,
    p_resumen    out varchar2,
    p_errores    out varchar2);

  -- Para el job: recorre las prestadoras activas (menos la del sistema) y confirma cada una
  procedure ejecutar_todas;
end pkg_proceso_diario;
/

create or replace package body pkg_proceso_diario as

  procedure ejecutar_empresa(
    p_id_empresa in  number,
    p_resumen    out varchar2,
    p_errores    out varchar2)
  is
    v_periodo_anterior     date := add_months(trunc(sysdate, 'MM'), -1);
    v_emitidos             number;
    v_omitidos             number;
    v_errores_emision      number;
    v_detalle_emision      varchar2(4000);
    v_expirados            number;
    v_incumplidos          number;
    v_anulados             number;
    v_comprobantes_vencidos number;
    v_eventos_mora         number;
    v_conexiones_en_mora   number;
    v_avisos               number;
    v_normalizadas         number;
    v_intimaciones_cerradas number;
    v_cortes               number;
    v_errores_cortes       number;
    v_reactivaciones       number;
    v_errores_reactivaciones number;
    v_completados          number;
    v_ordenes_expiradas    number;
    v_notificaciones       number;
    v_reencolados          number;
    v_texto_errores        varchar2(4000);

    procedure anotar_error(p_paso varchar2, p_mensaje varchar2) is
    begin
      v_texto_errores := substr(v_texto_errores || p_paso || ': ' || p_mensaje || chr(10), 1, 4000);
    end;
  begin
    -- 1 emision del periodo anterior
    begin
      savepoint antes_del_paso;
      pkg_facturacion.emitir_periodo(p_id_empresa, v_periodo_anterior, null,
                                     v_emitidos, v_omitidos, v_errores_emision, v_detalle_emision);
      if v_errores_emision > 0 then
        anotar_error('emision', v_errores_emision || ' conexiones con error: ' || substr(v_detalle_emision, 1, 500));
      end if;
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('emision', sqlerrm);
    end;

    -- 2 pedidos de pago online vencidos
    begin
      savepoint antes_del_paso;
      pkg_pago_online.expirar_pedidos(p_id_empresa, v_expirados);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('pedidos', sqlerrm);
    end;

    -- 3 planes de pago incumplidos o sin entrega
    begin
      savepoint antes_del_paso;
      pkg_plan_pago.verificar_incumplimientos(p_id_empresa, v_incumplidos, v_anulados);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('planes', sqlerrm);
    end;

    -- 4 mora
    begin
      savepoint antes_del_paso;
      pkg_mora.actualizar_mora(p_id_empresa, v_comprobantes_vencidos, v_eventos_mora, v_conexiones_en_mora);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('mora', sqlerrm);
    end;

    -- 5 aviso previo de corte
    begin
      savepoint antes_del_paso;
      pkg_mora.generar_avisos_corte(p_id_empresa, v_avisos);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('avisos', sqlerrm);
    end;

    -- 6 conexiones que regularizaron su deuda
    begin
      savepoint antes_del_paso;
      pkg_mora.regularizar_conexiones(p_id_empresa, v_normalizadas, v_intimaciones_cerradas);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('regularizacion', sqlerrm);
    end;

    -- 7 cortes
    begin
      savepoint antes_del_paso;
      pkg_corte.programar_cortes(p_id_empresa, v_cortes, v_errores_cortes);
      if v_errores_cortes > 0 then
        anotar_error('cortes', v_errores_cortes || ' conexiones no se pudieron programar');
      end if;
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('cortes', sqlerrm);
    end;

    -- 8 reactivaciones
    begin
      savepoint antes_del_paso;
      pkg_corte.programar_reactivaciones(p_id_empresa, v_reactivaciones, v_errores_reactivaciones);
      if v_errores_reactivaciones > 0 then
        anotar_error('reactivaciones', v_errores_reactivaciones || ' conexiones no se pudieron programar');
      end if;
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('reactivaciones', sqlerrm);
    end;

    -- 9 eventos confirmados por el nodo
    begin
      savepoint antes_del_paso;
      pkg_corte.completar_eventos(p_id_empresa, v_completados);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('eventos', sqlerrm);
    end;

    -- 10 ordenes que el nodo no confirmo
    begin
      savepoint antes_del_paso;
      pkg_corte.expirar_ordenes(p_id_empresa, v_ordenes_expiradas);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('ordenes', sqlerrm);
    end;

    -- 11 notificaciones
    begin
      savepoint antes_del_paso;
      pkg_notificacion.generar_pendientes(p_id_empresa, DIAS_NOTIFICACION, v_notificaciones);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('notificaciones', sqlerrm);
    end;

    -- 12 reintentos de envio
    begin
      savepoint antes_del_paso;
      pkg_notificacion.reintentar_fallidos(p_id_empresa, INTENTOS_ENVIO, v_reencolados);
    exception
      when others then
        rollback to savepoint antes_del_paso;
        anotar_error('reintentos', sqlerrm);
    end;

    p_resumen := 'emitidos=' || nvl(v_emitidos, 0) || ', omitidos=' || nvl(v_omitidos, 0)
              || ', pedidos_expirados=' || nvl(v_expirados, 0)
              || ', planes_incumplidos=' || nvl(v_incumplidos, 0) || ', planes_anulados=' || nvl(v_anulados, 0)
              || ', eventos_mora=' || nvl(v_eventos_mora, 0) || ', avisos_corte=' || nvl(v_avisos, 0)
              || ', normalizadas=' || nvl(v_normalizadas, 0)
              || ', cortes=' || nvl(v_cortes, 0) || ', reactivaciones=' || nvl(v_reactivaciones, 0)
              || ', eventos_completados=' || nvl(v_completados, 0) || ', ordenes_expiradas=' || nvl(v_ordenes_expiradas, 0)
              || ', notificaciones=' || nvl(v_notificaciones, 0) || ', envios_reencolados=' || nvl(v_reencolados, 0);
    p_errores := v_texto_errores;
  end ejecutar_empresa;

  procedure ejecutar_todas is
    v_resumen          varchar2(2000);
    v_errores          varchar2(4000);
    v_errores_totales  varchar2(4000);
  begin
    for r_empresa in (select id_empresa, nombre from empresa where estado = 'ACTIVA' and es_sistema = 'N' order by id_empresa) loop
      ejecutar_empresa(r_empresa.id_empresa, v_resumen, v_errores);
      commit;
      dbms_output.put_line(r_empresa.nombre || ': ' || v_resumen);
      if v_errores is not null then
        v_errores_totales := substr(v_errores_totales || r_empresa.nombre || ' -> ' || v_errores, 1, 3900);
      end if;
    end loop;

    -- Lo que se pudo hacer ya esta confirmado; el error hace visible la falla en el historial del job
    if v_errores_totales is not null then
      raise_application_error(-20140, 'La corrida diaria termino con pasos fallidos: ' || v_errores_totales);
    end if;
  end ejecutar_todas;

end pkg_proceso_diario;
/

show errors package pkg_proceso_diario
show errors package body pkg_proceso_diario

begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r_objeto.object_type || ' ' || r_objeto.object_name || ' compile';
  end loop;
end;
/
