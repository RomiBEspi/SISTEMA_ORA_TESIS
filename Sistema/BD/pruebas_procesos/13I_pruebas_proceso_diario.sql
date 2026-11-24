-- 13I-3: pruebas funcionales de PKG_PROCESO_DIARIO. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa             number;
  v_id_usuario_sistema     number;
  v_id_regimen             number;
  v_id_tipo_prestadora     number;
  v_id_persona             number;
  v_id_tarifa              number;
  v_id_conexion            number;
  v_id_comprobante         number;
  v_id_comprobante_enero   number;
  v_id_intimacion          number;
  v_id_pago                number;
  v_aplicado_gs            number;
  v_saldo_a_favor_gs       number;
  v_periodo_anterior       date := add_months(trunc(sysdate, 'MM'), -1);
  v_resumen                varchar2(2000);
  v_errores                varchar2(4000);
  v_cantidad               number;
  v_cantidad_antes         number;
  v_texto                  varchar2(500);
  v_pruebas_total          number := 0;
  v_pruebas_correctas      number := 0;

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
begin
  select id_empresa, id_regimen, id_tipo_prestadora
    into v_id_empresa, v_id_regimen, v_id_tipo_prestadora from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';

  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Prueba 13I');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Prueba 13I';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13I', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;
  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_id_regimen, v_id_tipo_prestadora, 0, 1.5, 'RES-PRUEBA-13I', date '2026-01-01', v_id_usuario_sistema, 'Prueba 13I');

  insert into persona (id_empresa, nombre, apellido, cedula, telefono, email)
    values (v_id_empresa, 'Persona', 'Prueba13I', '9999961', '0981999999', 'p13i@example.com');
  insert into conexion (id_empresa, id_persona, codigo, direccion)
    select v_id_empresa, id_persona, 'CON-13I', 'Prueba 13I' from persona where id_empresa = v_id_empresa and cedula = '9999961';
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'CON-13I';
  update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = v_id_conexion;

  -- Dos comprobantes viejos (enero y febrero) que ya estan vencidos
  v_id_comprobante_enero := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-01-01', timestamp '2026-02-02 09:00:00');
  v_id_comprobante       := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-02-01', timestamp '2026-03-02 09:00:00');

  -- P1 primera corrida
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores);
  verificar('D1 la corrida termina sin errores en ningun paso', v_errores is null, v_errores);

  select count(*) into v_cantidad from comprobante
   where id_conexion = v_id_conexion and tipo = 'MENSUAL' and periodo = v_periodo_anterior and estado <> 'ANULADO';
  verificar('D2 emite el comprobante del periodo anterior de la conexion', v_cantidad = 1, 'comprobantes=' || v_cantidad);

  select count(*) into v_cantidad from comprobante where id_conexion = v_id_conexion and estado = 'VENCIDO';
  verificar('D3 los dos comprobantes viejos pasan a VENCIDO', v_cantidad = 2, 'vencidos=' || v_cantidad);

  select estado_servicio into v_texto from conexion where id_conexion = v_id_conexion;
  verificar('D4 la conexion pasa a EN_MORA', v_texto = 'EN_MORA', v_texto);

  select count(*) into v_cantidad from evento_servicio where id_conexion = v_id_conexion and tipo = 'MORA';
  verificar('D5 se registran los eventos de mora', v_cantidad = 2, 'eventos=' || v_cantidad);

  select count(*) into v_cantidad from evento_servicio where id_conexion = v_id_conexion and tipo = 'AVISO_CORTE';
  verificar('D6 con mas de 92 dias de mora se registra el aviso previo de corte', v_cantidad >= 1, 'avisos=' || v_cantidad);

  select count(*) into v_cantidad from notificacion n
   where n.entidad_origen = 'COMPROBANTE' and n.id_origen = v_id_comprobante_enero;
  verificar('D7 el comprobante viejo de enero NO se notifica (la ventana de dias protege el historial)',
            v_cantidad = 0, 'notificaciones=' || v_cantidad);

  select count(*) into v_cantidad from notificacion n
   where n.entidad_origen = 'EVENTO_SERVICIO'
     and n.id_origen in (select id_evento from evento_servicio where id_conexion = v_id_conexion);
  verificar('D8 se notifican los eventos de mora y aviso de corte de hoy', v_cantidad >= 3, 'notificaciones=' || v_cantidad);

  select count(*) into v_cantidad from evento_servicio where id_conexion = v_id_conexion and tipo = 'CORTE';
  verificar('D9 sin intimacion notificada no se programa ningun corte', v_cantidad = 0, 'cortes=' || v_cantidad);

  -- P2 segunda corrida: no debe duplicar nada
  select count(*) into v_cantidad_antes from notificacion where id_empresa = v_id_empresa;
  select count(*) into v_cantidad from comprobante where id_conexion = v_id_conexion;
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores);
  select count(*) - v_cantidad into v_cantidad from comprobante where id_conexion = v_id_conexion;
  verificar('D10 repetir la corrida no emite comprobantes de mas', v_cantidad = 0 and v_errores is null,
            'nuevos=' || v_cantidad || ' errores=' || v_errores);
  select count(*) - v_cantidad_antes into v_cantidad from notificacion where id_empresa = v_id_empresa;
  verificar('D11 repetir la corrida no duplica las notificaciones', v_cantidad = 0, 'nuevas=' || v_cantidad);
  select count(*) into v_cantidad from evento_servicio where id_conexion = v_id_conexion and tipo = 'MORA';
  verificar('D12 repetir la corrida no duplica los eventos de mora', v_cantidad = 2, 'eventos=' || v_cantidad);

  -- P3 el administrador emite y notifica la intimacion hace mas de 15 dias habiles: la corrida programa el corte
  v_id_intimacion := pkg_mora.emitir_intimacion(v_id_conexion, 'TELEGRAMA', 'TG-13I', trunc(sysdate) - 40);
  pkg_mora.registrar_notificacion_intimacion(v_id_intimacion, trunc(sysdate) - 38);
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores);
  select count(*) into v_cantidad from evento_servicio
   where id_conexion = v_id_conexion and tipo = 'CORTE' and estado = 'PENDIENTE';
  verificar('D13 con la intimacion notificada y el plazo vencido, la corrida programa el corte', v_cantidad = 1 and v_errores is null,
            'cortes=' || v_cantidad || ' errores=' || v_errores);

  -- P4 el usuario paga todo: la corrida lo normaliza y cierra la intimacion
  select sum(monto_total_gs - fn_aplicado_comprobante(id_comprobante)) into v_cantidad
    from comprobante where id_conexion = v_id_conexion and estado <> 'ANULADO';
  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion, v_cantidad);
  pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores);
  select estado_servicio into v_texto from conexion where id_conexion = v_id_conexion;
  select estado into v_texto from intimacion where id_intimacion = v_id_intimacion;
  verificar('D14 al pagar todo, la corrida cierra la intimacion', v_texto <> 'NOTIFICADA' and v_errores is null,
            'intimacion=' || v_texto || ' errores=' || v_errores);
  select estado_servicio into v_texto from conexion where id_conexion = v_id_conexion;
  verificar('D15 y la conexion vuelve a ACTIVO', v_texto = 'ACTIVO', v_texto);

  verificar('D16 el resumen informa los contadores de la corrida', v_resumen like 'emitidos=%notificaciones=%', v_resumen);

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_pruebas_correctas || ' de ' || v_pruebas_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de la prueba.');
end;
/
