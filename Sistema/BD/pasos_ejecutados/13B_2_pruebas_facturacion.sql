-- 13B-2: pruebas funcionales de PKG_FACTURACION. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_emp   number;
  v_usr   number;
  v_per   number;
  v_pas   number;
  v_con   number;   -- conexion activa con nodo
  v_con2  number;   -- conexion pendiente (sin activar)
  v_nodo  number;
  v_caud  number;
  v_tar   number;
  v_reg   number;
  v_tipo  number;
  v_id    number;
  v_n     number;
  v_m     number;
  v_txt   varchar2(200);
  v_emi   number;
  v_omi   number;
  v_err   number;
  v_det   varchar2(4000);
  v_total number := 0;
  v_ok    number := 0;

  procedure chk(p_nombre varchar2, p_cond boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_cond then
      v_ok := v_ok + 1;
      dbms_output.put_line('OK     ' || p_nombre);
    else
      dbms_output.put_line('FALLO  ' || p_nombre || ' -> ' || p_detalle);
    end if;
  end;

  procedure lect(p_cont number, p_acum number, p_consumo number, p_fecha timestamp) is
  begin
    insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados,
                         consumo_intervalo_l, fecha_medicion)
    values (v_emp, v_nodo, v_caud, p_cont, p_acum, p_consumo, p_fecha);
  end;
begin
  select id_empresa, id_regimen, id_tipo_prestadora into v_emp, v_reg, v_tipo from empresa where nombre = 'Pytyvora';
  select id_usuario into v_usr from usuario where nombre_usuario = 'proceso_sistema';

  -- Plan Estandar (con medicion)
  update suscripcion set fecha_fin = systimestamp, motivo = 'Prueba 13B' where id_empresa = v_emp and fecha_fin is null;
  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
    select v_emp, id_plan, v_usr, 'Prueba 13B' from plan_servicio where codigo = 'ESTANDAR';

  -- Tarifa de prueba: base 15 m3, fijo 20.000, variable 1.500 por m3, conexion 150.000
  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_emp, v_usr, 15, 15, date '2026-01-01', 'Prueba 13B');
  select max(id_tarifa) into v_tar from tarifa where id_empresa = v_emp and observacion = 'Prueba 13B';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_tar, id_tipo_cargo, v_emp, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_tar, id_tipo_cargo, v_emp, 1500 from tipo_cargo where codigo = 'CV_AGUA_POTABLE';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_tar, id_tipo_cargo, v_emp, 150000 from tipo_cargo where codigo = 'CARGO_CONEXION';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13B', fecha_aprobacion = sysdate
   where id_tarifa = v_tar;

  -- Tasa retributiva de prueba: 1,5 % desde la primera conexion activa
  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_reg, v_tipo, 0, 1.5, 'RES-PRUEBA-13B', date '2026-01-01', v_usr, 'Prueba 13B');

  -- Persona, pasarela, dos conexiones, nodo con caudalimetro
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_emp, 'Persona', 'Prueba13B', '9999914');
  select id_persona into v_per from persona where id_empresa = v_emp and cedula = '9999914';
  insert into pasarela (id_empresa, nombre) values (v_emp, 'Pasarela prueba 13B');
  select id_pasarela into v_pas from pasarela where id_empresa = v_emp and nombre = 'Pasarela prueba 13B';
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_emp, v_per, 'CON-13B1', 'Prueba 13B');
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_emp, v_per, 'CON-13B2', 'Prueba 13B');
  select id_conexion into v_con  from conexion where id_empresa = v_emp and codigo = 'CON-13B1';
  select id_conexion into v_con2 from conexion where id_empresa = v_emp and codigo = 'CON-13B2';
  update conexion set estado = 'ACTIVA' where id_conexion = v_con;
  insert into nodo (id_empresa, id_conexion, id_pasarela, codigo, estado) values (v_emp, v_con, v_pas, 'NODO-13B', 'ACTIVO');
  select id_nodo into v_nodo from nodo where id_empresa = v_emp and codigo = 'NODO-13B';
  select id_dispositivo into v_caud from dispositivo where id_empresa = v_emp and numero_serie = 'SN-CAUD-001';
  insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario)
    select v_emp, v_nodo, d.id_dispositivo, d.id_tipo_dispositivo, v_usr from dispositivo d where d.id_dispositivo = v_caud;

  -- Lecturas: septiembre 18 m3 (8 + 10), agosto 12 m3
  lect(1,  1000,  null,  timestamp '2026-08-05 10:00:00');
  lect(2, 13000, 12000,  timestamp '2026-08-20 10:00:00');
  lect(3, 21000,  8000,  timestamp '2026-09-10 10:00:00');
  lect(4, 31000, 10000,  timestamp '2026-09-25 10:00:00');

  -- F1 septiembre: 18 m3 = 3 m3 excedentes
  v_id := pkg_facturacion.emitir_comprobante(v_con, date '2026-09-15', timestamp '2026-10-02 09:00:00');
  select monto_total_gs || '/' || consumo_m3 || '/' || consumo_presunto || '/' || tasa_retributiva_gs || '/' || to_char(fecha_vencimiento, 'YYYY-MM-DD') || '/' || numero
    into v_txt from comprobante where id_comprobante = v_id;
  chk('F1 18 m3: fijo 20.000 + 3 x 1.500 = 24.500; tasa 1,5 % = 368; vence 12/10',
      v_txt like '24500/18/N/368/2026-10-12/C202609-%', v_txt);
  select count(*) into v_n from detalle_comprobante where id_comprobante = v_id;
  chk('F1b el detalle tiene 2 lineas (fijo y excedente)', v_n = 2, 'lineas=' || v_n);
  select sum(subtotal_gs) into v_m from detalle_comprobante where id_comprobante = v_id;
  chk('F1c la suma del detalle es igual al total', v_m = 24500, 'suma=' || v_m);

  -- F2 agosto: 12 m3, dentro de la base: solo cargo fijo
  v_id := pkg_facturacion.emitir_comprobante(v_con, date '2026-08-01', timestamp '2026-09-02 09:00:00');
  select monto_total_gs || '/' || consumo_m3 into v_txt from comprobante where id_comprobante = v_id;
  select count(*) into v_n from detalle_comprobante where id_comprobante = v_id;
  chk('F2 12 m3 (menor que la base): solo cargo fijo 20.000, una linea', v_txt = '20000/12' and v_n = 1, v_txt || '/lineas=' || v_n);

  -- F3 julio: sin lecturas, consumo presunto
  v_id := pkg_facturacion.emitir_comprobante(v_con, date '2026-07-01', timestamp '2026-08-02 09:00:00');
  select monto_total_gs || '/' || consumo_m3 || '/' || consumo_presunto into v_txt from comprobante where id_comprobante = v_id;
  chk('F3 sin lecturas: consumo presunto 15 m3, marcado S, monto 20.000', v_txt = '20000/15/S', v_txt);

  -- F4 duplicado (debe fallar)
  begin
    v_id := pkg_facturacion.emitir_comprobante(v_con, date '2026-09-01', timestamp '2026-10-03 09:00:00');
    chk('F4 emitir dos veces el mismo periodo debe fallar', false, 'no fallo');
  exception when others then
    chk('F4 emitir dos veces el mismo periodo falla con ORA-20073', sqlcode = -20073, sqlerrm);
  end;

  -- F5 periodo que no cerro (debe fallar)
  begin
    v_id := pkg_facturacion.emitir_comprobante(v_con, date '2026-10-01', timestamp '2026-10-15 09:00:00');
    chk('F5 periodo abierto debe fallar', false, 'no fallo');
  exception when others then
    chk('F5 periodo que no cerro falla con ORA-20071', sqlcode = -20071, sqlerrm);
  end;

  -- F6 periodo sin tarifa (debe fallar)
  begin
    v_id := pkg_facturacion.emitir_comprobante(v_con, date '2025-06-01', timestamp '2026-10-15 09:00:00');
    chk('F6 periodo anterior a la tarifa debe fallar', false, 'no fallo');
  exception when others then
    chk('F6 periodo sin tarifa aprobada falla con ORA-20072 (o 20070 si la conexion no existia)', sqlcode in (-20072, -20070), sqlerrm);
  end;

  -- F7 conexion pendiente (debe fallar el mensual)
  begin
    v_id := pkg_facturacion.emitir_comprobante(v_con2, date '2026-09-01', timestamp '2026-10-03 09:00:00');
    chk('F7 conexion no activa debe fallar', false, 'no fallo');
  exception when others then
    chk('F7 conexion no activa falla con ORA-20070', sqlcode = -20070, sqlerrm);
  end;

  -- F8 comprobante de cargo de conexion, y su duplicado
  v_id := pkg_facturacion.emitir_conexion(v_con2, timestamp '2026-11-02 09:00:00');
  select monto_total_gs || '/' || tipo || '/' || tasa_retributiva_gs || '/' || to_char(fecha_vencimiento, 'YYYY-MM-DD') || '/' || numero
    into v_txt from comprobante where id_comprobante = v_id;
  chk('F8 cargo de conexion 150.000, sin tasa, vence 12/11', v_txt like '150000/CONEXION/0/2026-11-12/X202611-%', v_txt);
  begin
    v_id := pkg_facturacion.emitir_conexion(v_con2, timestamp '2026-11-03 09:00:00');
    chk('F8b segundo cargo de conexion debe fallar', false, 'no fallo');
  exception when others then
    chk('F8b segundo cargo de conexion falla con ORA-20073', sqlcode = -20073, sqlerrm);
  end;

  -- F9 emision masiva del periodo de octubre y su repeticion
  pkg_facturacion.emitir_periodo(v_emp, date '2026-10-01', timestamp '2026-11-02 09:00:00', v_emi, v_omi, v_err, v_det);
  select count(*) into v_n from comprobante where id_conexion = v_con and periodo = date '2026-10-01' and tipo = 'MENSUAL';
  chk('F9 emision del periodo: la conexion activa recibe su comprobante y no hay errores', v_emi >= 1 and v_err = 0 and v_n = 1,
      'emitidos=' || v_emi || ' errores=' || v_err || ' ' || v_det);
  pkg_facturacion.emitir_periodo(v_emp, date '2026-10-01', timestamp '2026-11-02 09:00:00', v_emi, v_omi, v_err, v_det);
  chk('F9b repetir el periodo no duplica: 0 emitidos y las ya emitidas se omiten', v_emi = 0 and v_omi >= 1 and v_err = 0,
      'emitidos=' || v_emi || ' omitidos=' || v_omi || ' errores=' || v_err);

  -- F10 la conexion pendiente no entra en la emision masiva
  select count(*) into v_n from comprobante where id_conexion = v_con2 and tipo = 'MENSUAL';
  chk('F10 la conexion pendiente no recibe comprobante mensual', v_n = 0, 'comprobantes=' || v_n);

  -- F11 numeros correlativos distintos dentro del periodo
  select count(distinct numero) - count(*) into v_n from comprobante where id_empresa = v_emp and numero like 'C2026%';
  chk('F11 los numeros de comprobante no se repiten', v_n = 0, 'repetidos=' || (-v_n));

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_ok || ' de ' || v_total || ' pruebas correctas');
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
