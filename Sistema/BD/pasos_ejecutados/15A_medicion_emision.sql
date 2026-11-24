-- =====================================================================
-- AGUATERA - Paso 15A: medicion de rendimiento (indicadores del capitulo 5)
-- Ejecutar como AGUATERA en SQLcl. Crea 100 conexiones ACTIVAS de prueba en
-- Pytyvora (con nodo y 2 lecturas cada una), mide cuanto tarda:
--   M1  PKG_FACTURACION.EMITIR_PERIODO  (septiembre 2026, 100 comprobantes)
--   M2  PKG_PROCESO_DIARIO.EJECUTAR_EMPRESA (corrida diaria completa)
--   M3  M2 repetida (segunda corrida: no debe duplicar y debe ser mas rapida)
-- y al final hace ROLLBACK: no queda nada. No usa ni muestra credenciales.
-- =====================================================================
set serveroutput on size unlimited
set verify off

declare
  c_cantidad_conexiones constant number := 100;

  v_id_empresa          number;
  v_id_regimen          number;
  v_id_tipo_prestadora  number;
  v_id_usuario_sistema  number;
  v_id_tarifa           number;
  v_id_persona          number;
  v_id_pasarela         number;
  v_id_conexion         number;
  v_id_nodo             number;
  v_id_caudalimetro     number;
  v_id_tipo_caudalimetro number;
  v_emitidos            number;
  v_omitidos            number;
  v_errores             number;
  v_detalle_errores     varchar2(4000);
  v_resumen             varchar2(4000);
  v_errores_diario      varchar2(4000);
  v_cantidad            number;
  v_total_gs            number;
  v_inicio              number;
  v_segundos            number;
begin
  select id_empresa, id_regimen, id_tipo_prestadora
    into v_id_empresa, v_id_regimen, v_id_tipo_prestadora
    from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';
  select id_tipo_dispositivo into v_id_tipo_caudalimetro from tipo_dispositivo where codigo = 'CAUDALIMETRO';

  -- Plan, tarifa y tasa de prueba (igual que en las pruebas 13B)
  update suscripcion set fecha_fin = systimestamp, motivo = 'Medicion 15A'
   where id_empresa = v_id_empresa and fecha_fin is null;
  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
    select v_id_empresa, id_plan, v_id_usuario_sistema, 'Medicion 15A' from plan_servicio where codigo = 'ESTANDAR';

  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Medicion 15A');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Medicion 15A';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 1500 from tipo_cargo where codigo = 'CV_AGUA_POTABLE';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 150000 from tipo_cargo where codigo = 'CARGO_CONEXION';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-MEDICION-15A', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;

  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_id_regimen, v_id_tipo_prestadora, 0, 1.5, 'RES-MEDICION-15A', date '2026-01-01', v_id_usuario_sistema, 'Medicion 15A');

  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Medicion15A', '9999915');
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and cedula = '9999915';
  insert into pasarela (id_empresa, nombre) values (v_id_empresa, 'Pasarela medicion 15A');
  select id_pasarela into v_id_pasarela from pasarela where id_empresa = v_id_empresa and nombre = 'Pasarela medicion 15A';

  -- 100 conexiones activas, cada una con su nodo y dos lecturas de septiembre (18 m3)
  for v_numero in 1 .. c_cantidad_conexiones loop
    insert into conexion (id_empresa, id_persona, codigo, direccion)
      values (v_id_empresa, v_id_persona, 'CON-15A' || lpad(v_numero, 3, '0'), 'Medicion 15A');
    select id_conexion into v_id_conexion from conexion
     where id_empresa = v_id_empresa and codigo = 'CON-15A' || lpad(v_numero, 3, '0');
    update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = v_id_conexion;

    insert into nodo (id_empresa, id_conexion, id_pasarela, codigo, estado)
      values (v_id_empresa, v_id_conexion, v_id_pasarela, 'NODO-15A' || lpad(v_numero, 3, '0'), 'ACTIVO');
    select id_nodo into v_id_nodo from nodo
     where id_empresa = v_id_empresa and codigo = 'NODO-15A' || lpad(v_numero, 3, '0');
    -- Un dispositivo solo puede estar activo en un nodo: cada nodo lleva su propio caudalimetro
    insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie)
      values (v_id_empresa, v_id_tipo_caudalimetro, 'YF-S201', 'SN-15A-' || lpad(v_numero, 3, '0'));
    select id_dispositivo into v_id_caudalimetro from dispositivo
     where id_empresa = v_id_empresa and id_tipo_dispositivo = v_id_tipo_caudalimetro
       and numero_serie = 'SN-15A-' || lpad(v_numero, 3, '0');
    insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario)
      values (v_id_empresa, v_id_nodo, v_id_caudalimetro, v_id_tipo_caudalimetro, v_id_usuario_sistema);

    insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l, fecha_medicion)
      values (v_id_empresa, v_id_nodo, v_id_caudalimetro, 1, 1000, null, timestamp '2026-09-10 10:00:00');
    insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l, fecha_medicion)
      values (v_id_empresa, v_id_nodo, v_id_caudalimetro, 2, 19000, 18000, timestamp '2026-09-25 10:00:00');
  end loop;

  select count(*) into v_cantidad from conexion where id_empresa = v_id_empresa and codigo like 'CON-15A%';
  dbms_output.put_line('Conexiones de prueba creadas: ' || v_cantidad);

  -- M1: emision mensual de septiembre
  v_inicio := dbms_utility.get_time;
  pkg_facturacion.emitir_periodo(v_id_empresa, date '2026-09-01', timestamp '2026-10-02 09:00:00',
                                 v_emitidos, v_omitidos, v_errores, v_detalle_errores);
  v_segundos := (dbms_utility.get_time - v_inicio) / 100;
  select count(*), nvl(sum(monto_total_gs), 0) into v_cantidad, v_total_gs
    from comprobante where id_empresa = v_id_empresa and periodo = date '2026-09-01' and tipo = 'MENSUAL'
     and id_conexion in (select id_conexion from conexion where codigo like 'CON-15A%');
  dbms_output.put_line('M1 emitir_periodo: ' || v_segundos || ' s | emitidos=' || v_emitidos
      || ' omitidos=' || v_omitidos || ' errores=' || v_errores
      || ' | comprobantes de prueba=' || v_cantidad || ' | total Gs=' || v_total_gs);

  -- M2: primera corrida diaria
  v_inicio := dbms_utility.get_time;
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores_diario);
  v_segundos := (dbms_utility.get_time - v_inicio) / 100;
  dbms_output.put_line('M2 corrida diaria 1: ' || v_segundos || ' s | ' || v_resumen
      || ' | errores=' || nvl(v_errores_diario, 'ninguno'));

  -- M3: segunda corrida (idempotencia + tiempo)
  v_inicio := dbms_utility.get_time;
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores_diario);
  v_segundos := (dbms_utility.get_time - v_inicio) / 100;
  dbms_output.put_line('M3 corrida diaria 2: ' || v_segundos || ' s | ' || v_resumen
      || ' | errores=' || nvl(v_errores_diario, 'ninguno'));

  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de la medicion.');
exception
  when others then
    dbms_output.put_line('ERROR INESPERADO: ' || sqlerrm);
    dbms_output.put_line(dbms_utility.format_error_backtrace);
    rollback;
end;
/

select count(*) as conexiones_de_prueba_restantes from conexion where codigo like 'CON-15A%';
select count(*) as dispositivos_de_prueba_restantes from dispositivo where numero_serie like 'SN-15A-%';
