-- 13D-4: pruebas funcionales de PKG_CORTE. Todo se deshace al final con rollback.
-- Supone que hoy es posterior al 13/11/2026 (el comprobante de octubre vence el 12/11/2026).
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa                number;
  v_id_usuario_sistema        number;
  v_id_persona                number;
  v_id_pasarela               number;
  v_id_tarifa                 number;
  v_id_caudalimetro           number;
  v_id_nodo                   number;
  v_conexion_con_nodo         number;
  v_conexion_manual           number;
  v_id_comprobante            number;
  v_id_pago                   number;
  v_id_intimacion_con_nodo    number;
  v_id_intimacion_manual      number;
  v_id_evento_con_nodo        number;
  v_id_evento_manual          number;
  v_id_evento_manual_nuevo    number;
  v_id_orden                  number;
  v_cortes                    number;
  v_reactivaciones            number;
  v_errores                   number;
  v_completados               number;
  v_expiradas                 number;
  v_comprobantes_vencidos     number;
  v_eventos_mora              number;
  v_conexiones_en_mora        number;
  v_avisos                    number;
  v_conexiones_normalizadas   number;
  v_intimaciones_cerradas     number;
  v_aplicado_gs               number;
  v_saldo_a_favor_gs          number;
  v_resultado_lectura         varchar2(30);
  v_motivo_lectura            varchar2(300);
  v_id_lectura                number;
  v_cantidad                  number;
  v_texto                     varchar2(300);
  v_pruebas_total             number := 0;
  v_pruebas_correctas         number := 0;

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

  function estado_evento(p_id_evento number) return varchar2 is
    v_estado evento_servicio.estado%type;
  begin
    select estado into v_estado from evento_servicio where id_evento = p_id_evento;
    return v_estado;
  end;

  function evento_pendiente_de(p_id_conexion number, p_tipo varchar2) return number is
    v_id_evento number;
  begin
    select id_evento into v_id_evento from evento_servicio
     where id_conexion = p_id_conexion and tipo = p_tipo and estado = 'PENDIENTE';
    return v_id_evento;
  end;

  procedure crear_conexion(p_codigo varchar2, p_id_conexion out number) is
  begin
    insert into conexion (id_empresa, id_persona, codigo, direccion)
      values (v_id_empresa, v_id_persona, p_codigo, 'Prueba 13D');
    select id_conexion into p_id_conexion from conexion where id_empresa = v_id_empresa and codigo = p_codigo;
    update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = p_id_conexion;
  end;

  procedure emitir_tres_comprobantes(p_id_conexion number) is
    v_id number;
  begin
    v_id := pkg_facturacion.emitir_comprobante(p_id_conexion, date '2026-01-01', timestamp '2026-02-01 09:00:00');
    v_id := pkg_facturacion.emitir_comprobante(p_id_conexion, date '2026-03-01', timestamp '2026-04-01 09:00:00');
    v_id := pkg_facturacion.emitir_comprobante(p_id_conexion, date '2026-10-01', timestamp '2026-11-02 09:00:00');
  end;

  procedure enviar_lectura(p_contador number, p_estado_valvula varchar2) is
  begin
    pkg_nodo.recibir_lectura(v_id_empresa, 'NODO-13D', p_contador, 100, cast(systimestamp as timestamp),
                             p_estado_valvula, null, null, null, null,
                             v_resultado_lectura, v_motivo_lectura, v_id_lectura);
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';

  -- Plan Estandar (con medicion) y tarifa de prueba
  update suscripcion set fecha_fin = systimestamp, motivo = 'Prueba 13D' where id_empresa = v_id_empresa and fecha_fin is null;
  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
    select v_id_empresa, id_plan, v_id_usuario_sistema, 'Prueba 13D' from plan_servicio where codigo = 'ESTANDAR';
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

  -- Persona, pasarela, una conexion con nodo y otra sin nodo (corte manual)
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13D4', '9999917');
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and cedula = '9999917';
  insert into pasarela (id_empresa, nombre) values (v_id_empresa, 'Pasarela prueba 13D');
  select id_pasarela into v_id_pasarela from pasarela where id_empresa = v_id_empresa and nombre = 'Pasarela prueba 13D';
  crear_conexion('CON-13D-NODO', v_conexion_con_nodo);
  crear_conexion('CON-13D-MANUAL', v_conexion_manual);
  insert into nodo (id_empresa, id_conexion, id_pasarela, codigo, estado)
    values (v_id_empresa, v_conexion_con_nodo, v_id_pasarela, 'NODO-13D', 'ACTIVO');
  select id_nodo into v_id_nodo from nodo where id_empresa = v_id_empresa and codigo = 'NODO-13D';
  select id_dispositivo into v_id_caudalimetro from dispositivo where id_empresa = v_id_empresa and numero_serie = 'SN-CAUD-001';
  insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario)
    select v_id_empresa, v_id_nodo, d.id_dispositivo, d.id_tipo_dispositivo, v_id_usuario_sistema
      from dispositivo d where d.id_dispositivo = v_id_caudalimetro;

  -- Mora grave en las dos: comprobantes de enero, marzo y octubre; aviso; intimacion enviada hace 40 dias y notificada
  emitir_tres_comprobantes(v_conexion_con_nodo);
  emitir_tres_comprobantes(v_conexion_manual);
  pkg_mora.actualizar_mora(v_id_empresa, v_comprobantes_vencidos, v_eventos_mora, v_conexiones_en_mora);
  pkg_mora.generar_avisos_corte(v_id_empresa, v_avisos);
  v_id_intimacion_con_nodo := pkg_mora.emitir_intimacion(v_conexion_con_nodo, 'TELEGRAMA', 'TG-13D-A', trunc(sysdate) - 40);
  v_id_intimacion_manual   := pkg_mora.emitir_intimacion(v_conexion_manual,   'TELEGRAMA', 'TG-13D-B', trunc(sysdate) - 40);
  pkg_mora.registrar_notificacion_intimacion(v_id_intimacion_con_nodo, trunc(sysdate) - 38);
  pkg_mora.registrar_notificacion_intimacion(v_id_intimacion_manual,   trunc(sysdate) - 38);
  verificar('C0 las dos conexiones estan EN_MORA con intimacion notificada y plazo vencido',
            estado_servicio_de(v_conexion_con_nodo) = 'EN_MORA' and estado_servicio_de(v_conexion_manual) = 'EN_MORA'
            and pkg_mora.fecha_limite_intimacion(v_id_intimacion_con_nodo) < trunc(sysdate)
            and pkg_mora.fecha_limite_intimacion(v_id_intimacion_manual) < trunc(sysdate),
            estado_servicio_de(v_conexion_con_nodo) || '/' || estado_servicio_de(v_conexion_manual));

  -- C1 programar los cortes
  pkg_corte.programar_cortes(v_id_empresa, v_cortes, v_errores);
  verificar('C1 se programan 2 cortes sin errores', v_cortes = 2 and v_errores = 0, v_cortes || '/' || v_errores);
  v_id_evento_con_nodo := evento_pendiente_de(v_conexion_con_nodo, 'CORTE');
  v_id_evento_manual   := evento_pendiente_de(v_conexion_manual, 'CORTE');
  select medio || '/' || nvl(to_char(id_nodo), 'sin nodo') into v_texto from evento_servicio where id_evento = v_id_evento_con_nodo;
  select count(*) into v_cantidad from orden_nodo
   where id_evento = v_id_evento_con_nodo and tipo = 'CERRAR' and origen = 'AUTOMATICA' and estado = 'PENDIENTE';
  verificar('C2 con nodo: corte AUTOMATICO y una orden CERRAR pendiente', v_texto = 'AUTOMATICO/' || v_id_nodo and v_cantidad = 1,
            v_texto || '/ordenes=' || v_cantidad);
  select medio || '/' || nvl(to_char(id_nodo), 'sin nodo') into v_texto from evento_servicio where id_evento = v_id_evento_manual;
  verificar('C2b sin nodo: corte MANUAL, sin orden', v_texto = 'MANUAL/sin nodo', v_texto);

  pkg_corte.programar_cortes(v_id_empresa, v_cortes, v_errores);
  verificar('C3 repetir la programacion no duplica', v_cortes = 0 and v_errores = 0, v_cortes || '/' || v_errores);

  -- Anulacion del corte manual y nueva programacion
  begin
    pkg_corte.anular_corte(v_id_evento_manual, null);
    verificar('C4 anular sin motivo debe fallar', false, 'no fallo');
  exception when others then
    verificar('C4 anular sin motivo falla con ORA-20100', sqlcode = -20100, sqlerrm);
  end;
  pkg_corte.anular_corte(v_id_evento_manual, 'El usuario regularizo por otro medio');
  verificar('C5 el corte anulado queda ANULADO', estado_evento(v_id_evento_manual) = 'ANULADO', estado_evento(v_id_evento_manual));
  pkg_corte.programar_cortes(v_id_empresa, v_cortes, v_errores);
  verificar('C5b sin corte pendiente, la conexion manual se vuelve a programar', v_cortes = 1 and v_errores = 0, v_cortes || '/' || v_errores);
  v_id_evento_manual_nuevo := evento_pendiente_de(v_conexion_manual, 'CORTE');

  -- Ejecucion manual
  begin
    pkg_corte.ejecutar_manual(v_id_evento_con_nodo);
    verificar('C6 ejecutar a mano un corte con nodo debe fallar', false, 'no fallo');
  exception when others then
    verificar('C6 ejecutar a mano un corte con nodo falla con ORA-20101', sqlcode = -20101, sqlerrm);
  end;
  pkg_corte.ejecutar_manual(v_id_evento_manual_nuevo);
  verificar('C7 corte manual ejecutado: evento EJECUTADO y conexion CORTADO',
            estado_evento(v_id_evento_manual_nuevo) = 'EJECUTADO' and estado_servicio_de(v_conexion_manual) = 'CORTADO',
            estado_evento(v_id_evento_manual_nuevo) || '/' || estado_servicio_de(v_conexion_manual));

  -- Corte por nodo
  select id_orden into v_id_orden from orden_nodo where id_evento = v_id_evento_con_nodo and estado = 'PENDIENTE';
  pkg_corte.marcar_orden_enviada(v_id_orden);
  begin
    pkg_corte.marcar_orden_enviada(v_id_orden);
    verificar('C8 enviar dos veces la misma orden debe fallar', false, 'no fallo');
  exception when others then
    verificar('C8 enviar dos veces la misma orden falla con ORA-20101', sqlcode = -20101, sqlerrm);
  end;
  enviar_lectura(1, 'CERRADA');
  select estado into v_texto from orden_nodo where id_orden = v_id_orden;
  verificar('C8b el nodo informa la valvula CERRADA y la orden queda CONFIRMADA',
            v_resultado_lectura = 'ACEPTADA' and v_texto = 'CONFIRMADA', v_resultado_lectura || '/' || v_texto);
  pkg_corte.completar_eventos(v_id_empresa, v_completados);
  verificar('C8c el evento queda EJECUTADO y la conexion CORTADO',
            v_completados = 1 and estado_evento(v_id_evento_con_nodo) = 'EJECUTADO'
            and estado_servicio_de(v_conexion_con_nodo) = 'CORTADO',
            v_completados || '/' || estado_evento(v_id_evento_con_nodo) || '/' || estado_servicio_de(v_conexion_con_nodo));

  -- Aviso al ERSSAN
  pkg_corte.registrar_aviso_erssan(v_id_evento_con_nodo, trunc(sysdate), 'ERSSAN-13D-001');
  select constancia_erssan into v_texto from evento_servicio where id_evento = v_id_evento_con_nodo;
  verificar('C9 el aviso al ERSSAN queda registrado', v_texto = 'ERSSAN-13D-001', v_texto);
  begin
    pkg_corte.registrar_aviso_erssan(v_id_evento_manual, trunc(sysdate), 'ERSSAN-13D-002');
    verificar('C9b avisar sobre un corte no ejecutado debe fallar', false, 'no fallo');
  exception when others then
    verificar('C9b avisar sobre un corte no ejecutado falla con ORA-20101', sqlcode = -20101, sqlerrm);
  end;

  -- Reactivacion: no corresponde mientras hay deuda
  pkg_corte.programar_reactivaciones(v_id_empresa, v_reactivaciones, v_errores);
  verificar('C10 con deuda no se programa ninguna reactivacion', v_reactivaciones = 0 and v_errores = 0, v_reactivaciones || '/' || v_errores);

  -- Las dos pagan todo
  v_id_pago := pkg_pagos.registrar_pago(v_conexion_con_nodo, 60000);
  pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);
  v_id_pago := pkg_pagos.registrar_pago(v_conexion_manual, 60000);
  pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);
  pkg_mora.regularizar_conexiones(v_id_empresa, v_conexiones_normalizadas, v_intimaciones_cerradas);
  verificar('C11 al pagar se cierran las 2 intimaciones (las conexiones siguen CORTADO hasta reactivar)',
            v_intimaciones_cerradas = 2 and estado_servicio_de(v_conexion_con_nodo) = 'CORTADO',
            v_intimaciones_cerradas || '/' || estado_servicio_de(v_conexion_con_nodo));

  pkg_corte.programar_reactivaciones(v_id_empresa, v_reactivaciones, v_errores);
  verificar('C12 se programan 2 reactivaciones sin errores', v_reactivaciones = 2 and v_errores = 0, v_reactivaciones || '/' || v_errores);
  v_id_evento_con_nodo := evento_pendiente_de(v_conexion_con_nodo, 'REACTIVACION');
  v_id_evento_manual   := evento_pendiente_de(v_conexion_manual, 'REACTIVACION');
  select count(*) into v_cantidad from orden_nodo
   where id_evento = v_id_evento_con_nodo and tipo = 'ABRIR' and estado = 'PENDIENTE';
  verificar('C12b la reactivacion con nodo genera una orden ABRIR', v_cantidad = 1, 'ordenes=' || v_cantidad);

  -- El nodo no confirma a tiempo: la orden vence, el evento falla y se levanta la alerta
  update orden_nodo set fecha_creacion = cast(systimestamp as timestamp) - interval '2' hour
   where id_evento = v_id_evento_con_nodo;
  pkg_corte.expirar_ordenes(v_id_empresa, v_expiradas);
  select count(*) into v_cantidad from alerta_nodo a join tipo_alerta t on t.id_tipo_alerta = a.id_tipo_alerta
   where a.id_nodo = v_id_nodo and t.codigo = 'SIN_CONFIRMACION' and a.estado <> 'RESUELTA';
  verificar('C13 la orden vencida: 1 expirada, evento FALLIDO y alerta SIN_CONFIRMACION',
            v_expiradas = 1 and estado_evento(v_id_evento_con_nodo) = 'FALLIDO' and v_cantidad = 1,
            v_expiradas || '/' || estado_evento(v_id_evento_con_nodo) || '/alertas=' || v_cantidad);

  -- Reintento automatico y confirmacion del nodo
  pkg_corte.programar_reactivaciones(v_id_empresa, v_reactivaciones, v_errores);
  verificar('C14 la conexion con nodo se reprograma; la manual ya tiene su evento pendiente',
            v_reactivaciones = 1 and v_errores = 0, v_reactivaciones || '/' || v_errores);
  v_id_evento_con_nodo := evento_pendiente_de(v_conexion_con_nodo, 'REACTIVACION');
  select id_orden into v_id_orden from orden_nodo where id_evento = v_id_evento_con_nodo and estado = 'PENDIENTE';
  pkg_corte.marcar_orden_enviada(v_id_orden);
  enviar_lectura(2, 'ABIERTA');
  pkg_corte.completar_eventos(v_id_empresa, v_completados);
  verificar('C15 el nodo confirma la valvula ABIERTA: evento EJECUTADO y conexion ACTIVO',
            v_resultado_lectura = 'ACEPTADA' and v_completados = 1
            and estado_evento(v_id_evento_con_nodo) = 'EJECUTADO' and estado_servicio_de(v_conexion_con_nodo) = 'ACTIVO',
            v_resultado_lectura || '/' || v_completados || '/' || estado_servicio_de(v_conexion_con_nodo));

  pkg_corte.ejecutar_manual(v_id_evento_manual);
  verificar('C16 reactivacion manual: la conexion vuelve a ACTIVO', estado_servicio_de(v_conexion_manual) = 'ACTIVO',
            estado_servicio_de(v_conexion_manual));
  verificar('C17 ninguna conexion debe nada sin cubrir',
            pkg_corte.deuda_sin_cubrir_gs(v_conexion_con_nodo) = 0 and pkg_corte.deuda_sin_cubrir_gs(v_conexion_manual) = 0,
            pkg_corte.deuda_sin_cubrir_gs(v_conexion_con_nodo) || '/' || pkg_corte.deuda_sin_cubrir_gs(v_conexion_manual));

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
