-- 13B-2: pruebas funcionales de PKG_FACTURACION. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa   number;
  v_id_usuario_sistema   number;
  v_id_persona   number;
  v_id_pasarela   number;
  v_conexion_activa   number;   -- conexion activa con nodo
  v_conexion_pendiente  number;   -- conexion pendiente (sin activar)
  v_id_nodo  number;
  v_id_caudalimetro  number;
  v_id_tarifa   number;
  v_id_regimen   number;
  v_id_tipo_prestadora  number;
  v_id_comprobante    number;
  v_cantidad     number;
  v_suma_detalle_gs     number;
  v_resultado_texto   varchar2(200);
  v_emitidos   number;
  v_omitidos   number;
  v_errores   number;
  v_detalle_errores   varchar2(4000);
  v_pruebas_total number := 0;
  v_pruebas_correctas    number := 0;

  procedure verificar(p_nombre varchar2, p_cond boolean, p_detalle varchar2 default null) is
  begin
    v_pruebas_total := v_pruebas_total + 1;
    if p_cond then
      v_pruebas_correctas := v_pruebas_correctas + 1;
      dbms_output.put_line('OK     ' || p_nombre);
    else
      dbms_output.put_line('FALLO  ' || p_nombre || ' -> ' || p_detalle);
    end if;
  end;

  procedure registrar_lectura(p_contador number, p_litros_acumulados number, p_consumo_intervalo_l number, p_fecha_medicion timestamp) is
  begin
    insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados,
                         consumo_intervalo_l, fecha_medicion)
    values (v_id_empresa, v_id_nodo, v_id_caudalimetro, p_contador, p_litros_acumulados, p_consumo_intervalo_l, p_fecha_medicion);
  end;
begin
  select id_empresa, id_regimen, id_tipo_prestadora into v_id_empresa, v_id_regimen, v_id_tipo_prestadora from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';

  -- Plan Estandar (con medicion)
  update suscripcion set fecha_fin = systimestamp, motivo = 'Prueba 13B' where id_empresa = v_id_empresa and fecha_fin is null;
  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
    select v_id_empresa, id_plan, v_id_usuario_sistema, 'Prueba 13B' from plan_servicio where codigo = 'ESTANDAR';

  -- Tarifa de prueba: base 15 m3, fijo 20.000, variable 1.500 por m3, conexion 150.000
  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Prueba 13B');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Prueba 13B';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 1500 from tipo_cargo where codigo = 'CV_AGUA_POTABLE';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 150000 from tipo_cargo where codigo = 'CARGO_CONEXION';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13B', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;

  -- Tasa retributiva de prueba: 1,5 % desde la primera conexion activa
  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_id_regimen, v_id_tipo_prestadora, 0, 1.5, 'RES-PRUEBA-13B', date '2026-01-01', v_id_usuario_sistema, 'Prueba 13B');

  -- Persona, pasarela, dos conexiones, nodo con caudalimetro
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13B', '9999914');
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and cedula = '9999914';
  insert into pasarela (id_empresa, nombre) values (v_id_empresa, 'Pasarela prueba 13B');
  select id_pasarela into v_id_pasarela from pasarela where id_empresa = v_id_empresa and nombre = 'Pasarela prueba 13B';
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona, 'CON-13B1', 'Prueba 13B');
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona, 'CON-13B2', 'Prueba 13B');
  select id_conexion into v_conexion_activa  from conexion where id_empresa = v_id_empresa and codigo = 'CON-13B1';
  select id_conexion into v_conexion_pendiente from conexion where id_empresa = v_id_empresa and codigo = 'CON-13B2';
  -- Las conexiones de prueba existen desde enero (el paquete no factura periodos anteriores a su alta)
  update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = v_conexion_activa;
  update conexion set fecha_creacion = date '2026-01-01' where id_conexion = v_conexion_pendiente;
  insert into nodo (id_empresa, id_conexion, id_pasarela, codigo, estado) values (v_id_empresa, v_conexion_activa, v_id_pasarela, 'NODO-13B', 'ACTIVO');
  select id_nodo into v_id_nodo from nodo where id_empresa = v_id_empresa and codigo = 'NODO-13B';
  select id_dispositivo into v_id_caudalimetro from dispositivo where id_empresa = v_id_empresa and numero_serie = 'SN-CAUD-001';
  insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario)
    select v_id_empresa, v_id_nodo, d.id_dispositivo, d.id_tipo_dispositivo, v_id_usuario_sistema from dispositivo d where d.id_dispositivo = v_id_caudalimetro;

  -- Lecturas: septiembre 18 m3 (8 + 10), agosto 12 m3
  registrar_lectura(1,  1000,  null,  timestamp '2026-08-05 10:00:00');
  registrar_lectura(2, 13000, 12000,  timestamp '2026-08-20 10:00:00');
  registrar_lectura(3, 21000,  8000,  timestamp '2026-09-10 10:00:00');
  registrar_lectura(4, 31000, 10000,  timestamp '2026-09-25 10:00:00');

  -- F1 septiembre: 18 m3 = 3 m3 excedentes
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_conexion_activa, date '2026-09-15', timestamp '2026-10-02 09:00:00');
  select monto_total_gs || '/' || consumo_m3 || '/' || consumo_presunto || '/' || tasa_retributiva_gs || '/' || to_char(fecha_vencimiento, 'YYYY-MM-DD') || '/' || numero
    into v_resultado_texto from comprobante where id_comprobante = v_id_comprobante;
  verificar('F1 18 m3: fijo 20.000 + 3 x 1.500 = 24.500; tasa 1,5 % = 368; vence 12/10',
      v_resultado_texto like '24500/18/N/368/2026-10-12/C202609-%', v_resultado_texto);
  select count(*) into v_cantidad from detalle_comprobante where id_comprobante = v_id_comprobante;
  verificar('F1b el detalle tiene 2 lineas (fijo y excedente)', v_cantidad = 2, 'lineas=' || v_cantidad);
  select sum(subtotal_gs) into v_suma_detalle_gs from detalle_comprobante where id_comprobante = v_id_comprobante;
  verificar('F1c la suma del detalle es igual al total', v_suma_detalle_gs = 24500, 'suma=' || v_suma_detalle_gs);

  -- F2 agosto: 12 m3, dentro de la base: solo cargo fijo
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_conexion_activa, date '2026-08-01', timestamp '2026-09-02 09:00:00');
  select monto_total_gs || '/' || consumo_m3 into v_resultado_texto from comprobante where id_comprobante = v_id_comprobante;
  select count(*) into v_cantidad from detalle_comprobante where id_comprobante = v_id_comprobante;
  verificar('F2 12 m3 (menor que la base): solo cargo fijo 20.000, una linea', v_resultado_texto = '20000/12' and v_cantidad = 1, v_resultado_texto || '/lineas=' || v_cantidad);

  -- F3 julio: sin lecturas, consumo presunto
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_conexion_activa, date '2026-07-01', timestamp '2026-08-02 09:00:00');
  select monto_total_gs || '/' || consumo_m3 || '/' || consumo_presunto into v_resultado_texto from comprobante where id_comprobante = v_id_comprobante;
  verificar('F3 sin lecturas: consumo presunto 15 m3, marcado S, monto 20.000', v_resultado_texto = '20000/15/S', v_resultado_texto);

  -- F4 duplicado (debe fallar)
  begin
    v_id_comprobante := pkg_facturacion.emitir_comprobante(v_conexion_activa, date '2026-09-01', timestamp '2026-10-03 09:00:00');
    verificar('F4 emitir dos veces el mismo periodo debe fallar', false, 'no fallo');
  exception when others then
    verificar('F4 emitir dos veces el mismo periodo falla con ORA-20073', sqlcode = -20073, sqlerrm);
  end;

  -- F5 periodo que no cerro (debe fallar)
  begin
    v_id_comprobante := pkg_facturacion.emitir_comprobante(v_conexion_activa, date '2026-10-01', timestamp '2026-10-15 09:00:00');
    verificar('F5 periodo abierto debe fallar', false, 'no fallo');
  exception when others then
    verificar('F5 periodo que no cerro falla con ORA-20071', sqlcode = -20071, sqlerrm);
  end;

  -- F6 periodo sin tarifa (debe fallar)
  begin
    v_id_comprobante := pkg_facturacion.emitir_comprobante(v_conexion_activa, date '2025-06-01', timestamp '2026-10-15 09:00:00');
    verificar('F6 periodo anterior a la tarifa debe fallar', false, 'no fallo');
  exception when others then
    verificar('F6 periodo sin tarifa aprobada falla con ORA-20072 (o 20070 si la conexion no existia)', sqlcode in (-20072, -20070), sqlerrm);
  end;

  -- F7 conexion pendiente (debe fallar el mensual)
  begin
    v_id_comprobante := pkg_facturacion.emitir_comprobante(v_conexion_pendiente, date '2026-09-01', timestamp '2026-10-03 09:00:00');
    verificar('F7 conexion no activa debe fallar', false, 'no fallo');
  exception when others then
    verificar('F7 conexion no activa falla con ORA-20070', sqlcode = -20070, sqlerrm);
  end;

  -- F8 comprobante de cargo de conexion, y su duplicado
  v_id_comprobante := pkg_facturacion.emitir_conexion(v_conexion_pendiente, timestamp '2026-11-02 09:00:00');
  select monto_total_gs || '/' || tipo || '/' || tasa_retributiva_gs || '/' || to_char(fecha_vencimiento, 'YYYY-MM-DD') || '/' || numero
    into v_resultado_texto from comprobante where id_comprobante = v_id_comprobante;
  verificar('F8 cargo de conexion 150.000, sin tasa, vence 12/11', v_resultado_texto like '150000/CONEXION/0/2026-11-12/X202611-%', v_resultado_texto);
  begin
    v_id_comprobante := pkg_facturacion.emitir_conexion(v_conexion_pendiente, timestamp '2026-11-03 09:00:00');
    verificar('F8b segundo cargo de conexion debe fallar', false, 'no fallo');
  exception when others then
    verificar('F8b segundo cargo de conexion falla con ORA-20073', sqlcode = -20073, sqlerrm);
  end;

  -- F9 emision masiva del periodo de octubre y su repeticion
  pkg_facturacion.emitir_periodo(v_id_empresa, date '2026-10-01', timestamp '2026-11-02 09:00:00', v_emitidos, v_omitidos, v_errores, v_detalle_errores);
  select count(*) into v_cantidad from comprobante where id_conexion = v_conexion_activa and periodo = date '2026-10-01' and tipo = 'MENSUAL';
  verificar('F9 emision del periodo: la conexion activa recibe su comprobante y no hay errores', v_emitidos >= 1 and v_errores = 0 and v_cantidad = 1,
      'emitidos=' || v_emitidos || ' errores=' || v_errores || ' ' || v_detalle_errores);
  pkg_facturacion.emitir_periodo(v_id_empresa, date '2026-10-01', timestamp '2026-11-02 09:00:00', v_emitidos, v_omitidos, v_errores, v_detalle_errores);
  verificar('F9b repetir el periodo no duplica: 0 emitidos y las ya emitidas se omiten', v_emitidos = 0 and v_omitidos >= 1 and v_errores = 0,
      'emitidos=' || v_emitidos || ' omitidos=' || v_omitidos || ' errores=' || v_errores);

  -- F10 la conexion pendiente no entra en la emision masiva
  select count(*) into v_cantidad from comprobante where id_conexion = v_conexion_pendiente and tipo = 'MENSUAL';
  verificar('F10 la conexion pendiente no recibe comprobante mensual', v_cantidad = 0, 'comprobantes=' || v_cantidad);

  -- F11 numeros correlativos distintos dentro del periodo
  select count(distinct numero) - count(*) into v_cantidad from comprobante where id_empresa = v_id_empresa and numero like 'C2026%';
  verificar('F11 los numeros de comprobante no se repiten', v_cantidad = 0, 'repetidos=' || (-v_cantidad));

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

select count(*) as conexiones_de_prueba_restantes from conexion where codigo like 'CON-13B%';
