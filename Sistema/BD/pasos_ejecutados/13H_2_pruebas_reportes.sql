-- 13H-2: pruebas de las vistas de reportes. Compara contra una linea base, asi no depende de datos reales.
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa           number;
  v_id_usuario_sistema   number;
  v_id_regimen           number;
  v_id_tipo_prestadora   number;
  v_id_persona           number;
  v_id_tarifa            number;
  v_id_conexion          number;
  v_id_comprobante       number;
  v_id_pago              number;
  v_id_beneficiario      number;
  v_id_egreso_tasa       number;
  v_id_egreso_energia    number;
  v_id_categoria         number;
  v_aplicado_gs          number;
  v_anio_actual          number := to_number(to_char(sysdate, 'YYYY'));
  v_mes_actual           number := to_number(to_char(sysdate, 'MM'));
  v_ultimo_mes           date;
  v_meses_repetidos      number;
  v_saldo_a_favor_gs     number;
  v_pruebas_total        number := 0;
  v_pruebas_correctas    number := 0;

  type t_xvi is record (con_micro number, sin_micro number, trancado number, cortadas number,
                        total number, vol_fact number, vol_micro number);
  type t_xvii is record (ventas number, otros number, facturado number, cobrado number,
                         por_cobrar number, energia number, conservacion number, generales number, gastos number);
  type t_tasa is record (facturada number, cobrada number, depositada number, saldo number);
  v_xvi_antes  t_xvi;  v_xvi_despues  t_xvi;
  v_xvii_antes t_xvii; v_xvii_despues t_xvii;
  v_tasa_antes t_tasa; v_tasa_despues t_tasa;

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

  procedure leer_xvi(p_anio number, p_mes number, r out t_xvi) is
  begin
    select nvl(max(conexiones_con_micromedicion),0), nvl(max(conexiones_directas_sin_micromedicion),0),
           nvl(max(conexiones_medidor_trancado),0), nvl(max(conexiones_cortadas),0), nvl(max(total_conexiones),0),
           nvl(max(volumen_total_facturado_m3),0), nvl(max(volumen_total_micromedido_m3),0)
      into r.con_micro, r.sin_micro, r.trancado, r.cortadas, r.total, r.vol_fact, r.vol_micro
      from v_erssan_anexo_xvi where id_empresa = v_id_empresa and anio = p_anio and mes = p_mes;
  end;

  procedure leer_xvii(p_anio number, p_mes number, r out t_xvii) is
  begin
    select nvl(max(ventas_de_agua_gs),0), nvl(max(otros_ingresos_explotacion_gs),0), nvl(max(cuentas_facturadas_gs),0),
           nvl(max(cuentas_cobradas_gs),0), nvl(max(cuentas_por_cobrar_acumuladas_gs),0),
           nvl(max(energia_electrica_gs),0), nvl(max(gastos_conservacion_reparacion_gs),0),
           nvl(max(gastos_generales_gs),0), nvl(max(total_gastos_operaciones_gs),0)
      into r.ventas, r.otros, r.facturado, r.cobrado, r.por_cobrar, r.energia, r.conservacion, r.generales, r.gastos
      from v_erssan_anexo_xvii where id_empresa = v_id_empresa and anio = p_anio and mes = p_mes;
  end;

  procedure leer_tasa(p_anio number, p_mes number, r out t_tasa) is
  begin
    select nvl(max(tasa_facturada_gs),0), nvl(max(tasa_cobrada_gs),0), nvl(max(tasa_depositada_gs),0),
           nvl(max(saldo_por_depositar_gs),0)
      into r.facturada, r.cobrada, r.depositada, r.saldo
      from v_tasa_retributiva where id_empresa = v_id_empresa and anio = p_anio and mes = p_mes;
  end;
begin
  select id_empresa, id_regimen, id_tipo_prestadora
    into v_id_empresa, v_id_regimen, v_id_tipo_prestadora from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';

  -- Linea base antes de crear datos: febrero 2026 (emisiones) y noviembre 2026 (cobros y gastos)
  leer_xvi(2026, 2, v_xvi_antes);
  leer_xvii(2026, 2, v_xvii_antes);
  leer_tasa(2026, 2, v_tasa_antes);

  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Prueba 13H');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Prueba 13H';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13H', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;
  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_id_regimen, v_id_tipo_prestadora, 0, 1.5, 'RES-PRUEBA-13H', date '2026-01-01', v_id_usuario_sistema, 'Prueba 13H');

  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13H', '9999931');
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and cedula = '9999931';
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona, 'CON-13H', 'Prueba 13H');
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'CON-13H';
  update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = v_id_conexion;

  -- Un comprobante de enero emitido en febrero (20.000 con 300 de tasa) y otro de febrero emitido en marzo
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-01-01', timestamp '2026-02-02 09:00:00');
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-02-01', timestamp '2026-03-02 09:00:00');

  -- Anexo XVI de febrero: una conexion mas, sin medidor (consumo presunto de 15 m3)
  leer_xvi(2026, 2, v_xvi_despues);
  verificar('H1 XVI febrero: +1 conexion directa sin micromedicion y +1 en el total',
            v_xvi_despues.sin_micro = v_xvi_antes.sin_micro + 1 and v_xvi_despues.total = v_xvi_antes.total + 1,
            'sin_micro ' || v_xvi_antes.sin_micro || '->' || v_xvi_despues.sin_micro ||
            ' total ' || v_xvi_antes.total || '->' || v_xvi_despues.total);
  verificar('H2 XVI febrero: +15 m3 facturados y +0 micromedidos',
            v_xvi_despues.vol_fact = v_xvi_antes.vol_fact + 15 and v_xvi_despues.vol_micro = v_xvi_antes.vol_micro,
            'fact ' || v_xvi_antes.vol_fact || '->' || v_xvi_despues.vol_fact ||
            ' micro ' || v_xvi_antes.vol_micro || '->' || v_xvi_despues.vol_micro);

  -- Anexo XVII de febrero: 19.700 de ventas de agua, 20.000 facturados
  leer_xvii(2026, 2, v_xvii_despues);
  verificar('H3 XVII febrero: +19.700 de ventas de agua (20.000 menos 300 de tasa) y +20.000 facturados',
            v_xvii_despues.ventas = v_xvii_antes.ventas + 19700 and v_xvii_despues.facturado = v_xvii_antes.facturado + 20000,
            'ventas ' || v_xvii_antes.ventas || '->' || v_xvii_despues.ventas ||
            ' facturado ' || v_xvii_antes.facturado || '->' || v_xvii_despues.facturado);
  verificar('H4 XVII febrero: las cuentas por cobrar acumuladas suben 20.000 (nadie pago)',
            v_xvii_despues.por_cobrar = v_xvii_antes.por_cobrar + 20000,
            'por cobrar ' || v_xvii_antes.por_cobrar || '->' || v_xvii_despues.por_cobrar);

  leer_tasa(2026, 2, v_tasa_despues);
  verificar('H5 tasa febrero: +300 facturada, +0 cobrada',
            v_tasa_despues.facturada = v_tasa_antes.facturada + 300 and v_tasa_despues.cobrada = v_tasa_antes.cobrada,
            'facturada ' || v_tasa_antes.facturada || '->' || v_tasa_despues.facturada);

  -- Pago de 30.000 hoy (noviembre): cancela febrero (20.000, tasa 300) y 10.000 del segundo (tasa 300)
  leer_xvii(v_anio_actual, v_mes_actual, v_xvii_antes);
  leer_tasa(v_anio_actual, v_mes_actual, v_tasa_antes);
  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion, 30000);
  pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_a_favor_gs);

  leer_xvii(v_anio_actual, v_mes_actual, v_xvii_despues);
  verificar('H6 XVII del mes actual: +30.000 cobrados',
            v_xvii_despues.cobrado = v_xvii_antes.cobrado + 30000,
            'cobrado ' || v_xvii_antes.cobrado || '->' || v_xvii_despues.cobrado);
  verificar('H7 XVII del mes actual: las cuentas por cobrar acumuladas bajan 30.000 con el pago',
            v_xvii_despues.por_cobrar = v_xvii_antes.por_cobrar - 30000,
            'por cobrar ' || v_xvii_antes.por_cobrar || '->' || v_xvii_despues.por_cobrar);
  leer_tasa(v_anio_actual, v_mes_actual, v_tasa_despues);
  verificar('H8 tasa del mes actual: +600 cobrada (300 de cada cuenta) y el saldo por depositar sube 600',
            v_tasa_despues.cobrada = v_tasa_antes.cobrada + 600 and v_tasa_despues.saldo = v_tasa_antes.saldo + 600,
            'cobrada ' || v_tasa_antes.cobrada || '->' || v_tasa_despues.cobrada ||
            ' saldo ' || v_tasa_antes.saldo || '->' || v_tasa_despues.saldo);

  -- Deposito de la tasa al ERSSAN: un egreso TASA_ERSSAN de 500 pagado hoy
  leer_xvii(v_anio_actual, v_mes_actual, v_xvii_antes);
  insert into beneficiario (id_empresa, nombre, documento, tipo) values (v_id_empresa, 'ERSSAN prueba', '80000-13H', 'ENTE');
  select id_beneficiario into v_id_beneficiario from beneficiario where id_empresa = v_id_empresa and documento = '80000-13H';

  select id_categoria_egreso into v_id_categoria from categoria_egreso where codigo = 'TASA_ERSSAN';
  insert into egreso (id_empresa, id_categoria_egreso, id_beneficiario, id_usuario, numero_comprobante,
                      fecha_comprobante, descripcion, monto_total_gs)
    values (v_id_empresa, v_id_categoria, v_id_beneficiario, v_id_usuario_sistema, 'EG-13H-1', trunc(sysdate),
            'Deposito de tasa 13H', 500);
  select id_egreso into v_id_egreso_tasa from egreso where id_empresa = v_id_empresa and numero_comprobante = 'EG-13H-1';
  insert into egreso_cuota (id_empresa, id_egreso, nro_cuota, fecha_vencimiento, monto_gs)
    values (v_id_empresa, v_id_egreso_tasa, 1, trunc(sysdate), 500);
  update egreso set estado = 'PENDIENTE' where id_egreso = v_id_egreso_tasa;
  update egreso_cuota set estado = 'PAGADA', fecha_pago = trunc(sysdate), medio_pago = 'EFECTIVO',
                          id_usuario_pago = v_id_usuario_sistema
   where id_egreso = v_id_egreso_tasa;

  leer_tasa(v_anio_actual, v_mes_actual, v_tasa_despues);
  verificar('H9 el deposito de 500 aparece como depositado y baja el saldo por depositar a +100 sobre la base',
            v_tasa_despues.depositada = v_tasa_antes.depositada + 500 and v_tasa_despues.saldo = v_tasa_antes.saldo + 100,
            'depositada ' || v_tasa_antes.depositada || '->' || v_tasa_despues.depositada ||
            ' saldo ' || v_tasa_antes.saldo || '->' || v_tasa_despues.saldo);

  -- Un gasto de energia en el mes actual
  select id_categoria_egreso into v_id_categoria from categoria_egreso where codigo = 'ENERGIA_ANDE';
  insert into egreso (id_empresa, id_categoria_egreso, id_beneficiario, id_usuario, numero_comprobante,
                      fecha_comprobante, descripcion, monto_total_gs)
    values (v_id_empresa, v_id_categoria, v_id_beneficiario, v_id_usuario_sistema, 'EG-13H-2', trunc(sysdate),
            'Energia 13H', 70000);
  select id_egreso into v_id_egreso_energia from egreso where id_empresa = v_id_empresa and numero_comprobante = 'EG-13H-2';
  insert into egreso_cuota (id_empresa, id_egreso, nro_cuota, fecha_vencimiento, monto_gs)
    values (v_id_empresa, v_id_egreso_energia, 1, trunc(sysdate), 70000);
  update egreso set estado = 'PENDIENTE' where id_egreso = v_id_egreso_energia;

  leer_xvii(v_anio_actual, v_mes_actual, v_xvii_despues);
  verificar('H10 XVII: +70.000 de energia electrica y en el total de gastos de operaciones',
            v_xvii_despues.energia = v_xvii_antes.energia + 70000 and v_xvii_despues.gastos = v_xvii_antes.gastos + 70000,
            'energia ' || v_xvii_antes.energia || '->' || v_xvii_despues.energia ||
            ' gastos ' || v_xvii_antes.gastos || '->' || v_xvii_despues.gastos);
  verificar('H11 el deposito de la tasa NO cuenta como gasto de operaciones (+0 conservacion y +0 generales)',
            v_xvii_despues.conservacion = v_xvii_antes.conservacion and v_xvii_despues.generales = v_xvii_antes.generales,
            'cons ' || v_xvii_antes.conservacion || '->' || v_xvii_despues.conservacion);

  -- Calendario: no hay meses futuros y no se repiten
  select max(mes) into v_ultimo_mes from v_mes_empresa where id_empresa = v_id_empresa;
  verificar('H12 el calendario de la prestadora llega hasta el mes actual y no pasa de ahi',
            v_ultimo_mes = trunc(sysdate, 'MM'), 'ultimo=' || to_char(v_ultimo_mes, 'YYYY-MM'));
  select count(*) - count(distinct mes) into v_meses_repetidos from v_mes_empresa where id_empresa = v_id_empresa;
  verificar('H13 cada mes aparece una sola vez por prestadora', v_meses_repetidos = 0, 'repetidos=' || v_meses_repetidos);

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_pruebas_correctas || ' de ' || v_pruebas_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de la prueba.');
end;
/
