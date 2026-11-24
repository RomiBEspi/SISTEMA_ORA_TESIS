-- 13D-2: pruebas funcionales de PKG_MORA. Todo se deshace al final con rollback.
-- Supone que hoy es posterior al 13/11/2026 (el comprobante de octubre vence el 12/11/2026).
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa              number;
  v_id_usuario_sistema      number;
  v_id_persona              number;
  v_id_tarifa               number;
  v_conexion_con_mora_grave number;   -- comprobantes de enero, marzo y octubre
  v_conexion_con_mora_leve  number;   -- solo el comprobante de octubre
  v_id_pago                 number;
  v_id_intimacion           number;
  v_id_intimacion_auxiliar  number;
  v_comprobantes_vencidos   number;
  v_eventos_mora            number;
  v_conexiones_en_mora      number;
  v_avisos                  number;
  v_conexiones_normalizadas number;
  v_intimaciones_cerradas   number;
  v_aplicado_gs             number;
  v_saldo_a_favor_gs        number;
  v_cantidad                number;
  v_fecha_limite            date;
  v_texto                   varchar2(300);
  v_pruebas_total           number := 0;
  v_pruebas_correctas       number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_pruebas_total := v_pruebas_total + 1;
    if p_condicion then
      v_pruebas_correctas := v_pruebas_correctas + 1;
      dbms_output.put_line('OK     ' || p_nombre);
    else
      dbms_output.put_line('FALLO  ' || p_nombre || ' -> ' || p_detalle);
    end if;
  end;

  function estado_servicio_de(p_id_conexion number) return varchar2 is
    v_estado conexion.estado_servicio%type;
  begin
    select estado_servicio into v_estado from conexion where id_conexion = p_id_conexion;
    return v_estado;
  end;

  procedure crear_conexion(p_codigo varchar2, p_id_conexion out number) is
  begin
    insert into conexion (id_empresa, id_persona, codigo, direccion)
      values (v_id_empresa, v_id_persona, p_codigo, 'Prueba 13D');
    select id_conexion into p_id_conexion from conexion where id_empresa = v_id_empresa and codigo = p_codigo;
    update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = p_id_conexion;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';

  -- Tarifa de prueba: fijo 20.000, desconexion 30.000, reconexion 40.000
  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Prueba 13D');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Prueba 13D';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 30000 from tipo_cargo where codigo = 'CARGO_DESCONEXION';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 40000 from tipo_cargo where codigo = 'CARGO_RECONEXION';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13D', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;

  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13D', '9999916');
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and cedula = '9999916';
  crear_conexion('CON-13D-GRAVE', v_conexion_con_mora_grave);
  crear_conexion('CON-13D-LEVE', v_conexion_con_mora_leve);

  -- Comprobantes de 20.000: enero (vence 11/02), marzo (vence 11/04) y octubre (vence 12/11)
  v_id_pago := pkg_facturacion.emitir_comprobante(v_conexion_con_mora_grave, date '2026-01-01', timestamp '2026-02-01 09:00:00');
  v_id_pago := pkg_facturacion.emitir_comprobante(v_conexion_con_mora_grave, date '2026-03-01', timestamp '2026-04-01 09:00:00');
  v_id_pago := pkg_facturacion.emitir_comprobante(v_conexion_con_mora_grave, date '2026-10-01', timestamp '2026-11-02 09:00:00');
  v_id_pago := pkg_facturacion.emitir_comprobante(v_conexion_con_mora_leve,  date '2026-10-01', timestamp '2026-11-02 09:00:00');
  verificar('M0 la conexion grave debe 60.000 y la leve 20.000',
            pkg_pagos.deuda_conexion(v_conexion_con_mora_grave) = 60000 and pkg_pagos.deuda_conexion(v_conexion_con_mora_leve) = 20000,
            pkg_pagos.deuda_conexion(v_conexion_con_mora_grave) || '/' || pkg_pagos.deuda_conexion(v_conexion_con_mora_leve));

  -- M1 actualizacion de la mora
  pkg_mora.actualizar_mora(v_id_empresa, v_comprobantes_vencidos, v_eventos_mora, v_conexiones_en_mora);
  verificar('M1 4 comprobantes vencidos, 4 eventos MORA y 2 conexiones en mora',
            v_comprobantes_vencidos = 4 and v_eventos_mora = 4 and v_conexiones_en_mora = 2,
            v_comprobantes_vencidos || '/' || v_eventos_mora || '/' || v_conexiones_en_mora);
  select count(*) into v_cantidad from comprobante
   where id_conexion = v_conexion_con_mora_grave and estado = 'VENCIDO';
  verificar('M1b los 3 comprobantes de la conexion grave quedan VENCIDO y la conexion EN_MORA',
            v_cantidad = 3 and estado_servicio_de(v_conexion_con_mora_grave) = 'EN_MORA', v_cantidad || '/' || estado_servicio_de(v_conexion_con_mora_grave));

  -- M2 repetir no duplica
  pkg_mora.actualizar_mora(v_id_empresa, v_comprobantes_vencidos, v_eventos_mora, v_conexiones_en_mora);
  verificar('M2 repetir la actualizacion no cambia nada',
            v_comprobantes_vencidos = 0 and v_eventos_mora = 0 and v_conexiones_en_mora = 0,
            v_comprobantes_vencidos || '/' || v_eventos_mora || '/' || v_conexiones_en_mora);

  -- M3 aviso previo de corte: solo la conexion con mas de 92 dias
  pkg_mora.generar_avisos_corte(v_id_empresa, v_avisos);
  verificar('M3 un solo aviso de corte (la conexion grave)', v_avisos = 1, 'avisos=' || v_avisos);
  pkg_mora.generar_avisos_corte(v_id_empresa, v_avisos);
  verificar('M3b repetir no duplica el aviso', v_avisos = 0, 'avisos=' || v_avisos);

  -- M4 intimacion (enviada hace 40 dias)
  v_id_intimacion := pkg_mora.emitir_intimacion(v_conexion_con_mora_grave, 'TELEGRAMA', 'TG-13D-001', trunc(sysdate) - 40);
  select deuda_acumulada_gs || '/' || costo_desconexion_gs || '/' || costo_reconexion_gs || '/' || plazo_dias || '/' || estado
    into v_texto from intimacion where id_intimacion = v_id_intimacion;
  verificar('M4 intimacion: deuda 60.000, desconexion 30.000, reconexion 40.000, plazo 15 dias, EMITIDA',
            v_texto = '60000/30000/40000/15/EMITIDA', v_texto);

  -- Casos que deben fallar
  begin
    v_id_intimacion_auxiliar := pkg_mora.emitir_intimacion(v_conexion_con_mora_grave, 'NOTA', 'NT-13D-001');
    verificar('M5 segunda intimacion abierta debe fallar', false, 'no fallo');
  exception when others then
    verificar('M5 segunda intimacion abierta falla con ORA-20090', sqlcode = -20090, sqlerrm);
  end;
  begin
    v_id_intimacion_auxiliar := pkg_mora.emitir_intimacion(v_conexion_con_mora_leve, 'TELEGRAMA', 'TG-13D-002');
    verificar('M6 intimar sin la mora minima debe fallar', false, 'no fallo');
  exception when others then
    verificar('M6 intimar una mora de pocos dias falla con ORA-20060', sqlcode = -20060, sqlerrm);
  end;
  begin
    v_id_intimacion_auxiliar := pkg_mora.emitir_intimacion(-1, 'TELEGRAMA', 'TG-13D-003');
    verificar('M7 conexion inexistente debe fallar', false, 'no fallo');
  exception when others then
    verificar('M7 conexion inexistente falla con ORA-20091', sqlcode = -20091, sqlerrm);
  end;

  -- M8 notificacion y plazo
  pkg_mora.registrar_notificacion_intimacion(v_id_intimacion, trunc(sysdate) - 38);
  select estado into v_texto from intimacion where id_intimacion = v_id_intimacion;
  v_fecha_limite := pkg_mora.fecha_limite_intimacion(v_id_intimacion);
  verificar('M8 intimacion NOTIFICADA con plazo ya vencido (15 dias habiles desde la notificacion)',
            v_texto = 'NOTIFICADA' and v_fecha_limite >= trunc(sysdate) - 38 + 15 and v_fecha_limite < trunc(sysdate),
            v_texto || ' limite=' || to_char(v_fecha_limite, 'YYYY-MM-DD'));
  begin
    pkg_mora.registrar_notificacion_intimacion(v_id_intimacion, trunc(sysdate) - 30);
    verificar('M8b notificar dos veces debe fallar', false, 'no fallo');
  exception when others then
    verificar('M8b notificar dos veces falla con ORA-20092', sqlcode = -20092, sqlerrm);
  end;

  -- M9 la conexion grave paga todo: se cierra la intimacion y vuelve a ACTIVO; la leve sigue en mora
  v_id_pago := pkg_pagos.registrar_pago(v_conexion_con_mora_grave, 60000);
  pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);
  pkg_mora.regularizar_conexiones(v_id_empresa, v_conexiones_normalizadas, v_intimaciones_cerradas);
  select estado into v_texto from intimacion where id_intimacion = v_id_intimacion;
  verificar('M9 al pagar: 1 conexion normalizada, 1 intimacion REGULARIZADA, conexion ACTIVO',
            v_conexiones_normalizadas = 1 and v_intimaciones_cerradas = 1 and v_texto = 'REGULARIZADA'
            and estado_servicio_de(v_conexion_con_mora_grave) = 'ACTIVO',
            v_conexiones_normalizadas || '/' || v_intimaciones_cerradas || '/' || v_texto || '/' || estado_servicio_de(v_conexion_con_mora_grave));
  verificar('M9b la conexion leve sigue EN_MORA', estado_servicio_de(v_conexion_con_mora_leve) = 'EN_MORA',
            estado_servicio_de(v_conexion_con_mora_leve));

  pkg_mora.regularizar_conexiones(v_id_empresa, v_conexiones_normalizadas, v_intimaciones_cerradas);
  verificar('M10 repetir la regularizacion no cambia nada', v_conexiones_normalizadas = 0 and v_intimaciones_cerradas = 0,
            v_conexiones_normalizadas || '/' || v_intimaciones_cerradas);

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_pruebas_correctas || ' de ' || v_pruebas_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de la prueba.');
exception
  when others then
    dbms_output.put_line('ERROR INESPERADO: ' || sqlerrm);
    dbms_output.put_line(dbms_utility.format_error_backtrace);
    rollback;
end;
/

select count(*) as conexiones_de_prueba_restantes from conexion where codigo like 'CON-13D%';
