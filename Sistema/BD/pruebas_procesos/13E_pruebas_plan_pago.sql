-- 13E-2: pruebas funcionales de PKG_PLAN_PAGO. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa               number;
  v_id_usuario_sistema       number;
  v_id_regimen               number;
  v_id_tipo_prestadora       number;
  v_id_persona_a             number;
  v_id_persona_b             number;
  v_id_tarifa                number;
  v_id_conexion_a            number;
  v_id_conexion_b            number;
  v_id_comprobante           number;
  v_id_plan_a                number;
  v_id_plan_b                number;
  v_id_plan_b_entrega_vencida number;
  v_id_plan_b_manual         number;
  v_id_pago                  number;
  v_id_pago_pasarela         number;
  v_id_pago_otra_conexion    number;
  v_tipo_cuota               varchar2(10);
  v_numero_cuota             number;
  v_incumplidos              number;
  v_anulados                 number;
  v_codigo_error             number;
  v_cantidad                 number;
  v_suma                     number;
  v_texto                    varchar2(300);
  v_pruebas_total            number := 0;
  v_pruebas_correctas        number := 0;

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

  function estado_plan(p_id_plan_pago number) return varchar2 is
    v_estado plan_pago.estado%type;
  begin
    select estado into v_estado from plan_pago where id_plan_pago = p_id_plan_pago;
    return v_estado;
  end;
begin
  select id_empresa, id_regimen, id_tipo_prestadora
    into v_id_empresa, v_id_regimen, v_id_tipo_prestadora from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';

  -- Tarifa de prueba (solo cargo fijo de 20.000) y tasa retributiva de 1,5 %
  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Prueba 13E');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Prueba 13E';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13E', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;
  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_id_regimen, v_id_tipo_prestadora, 0, 1.5, 'RES-PRUEBA-13E', date '2026-01-01', v_id_usuario_sistema, 'Prueba 13E');

  -- Conexion A: 4 comprobantes vencidos (enero a abril) = 80.000 Gs
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13EA', '9999921');
  select id_persona into v_id_persona_a from persona where id_empresa = v_id_empresa and cedula = '9999921';
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona_a, 'CON-13E-A', 'Prueba 13E A');
  select id_conexion into v_id_conexion_a from conexion where id_empresa = v_id_empresa and codigo = 'CON-13E-A';
  update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = v_id_conexion_a;

  -- Conexion B: 2 comprobantes vencidos (enero y febrero) = 40.000 Gs
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13EB', '9999922');
  select id_persona into v_id_persona_b from persona where id_empresa = v_id_empresa and cedula = '9999922';
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona_b, 'CON-13E-B', 'Prueba 13E B');
  select id_conexion into v_id_conexion_b from conexion where id_empresa = v_id_empresa and codigo = 'CON-13E-B';
  update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = v_id_conexion_b;

  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion_a, date '2026-01-01', timestamp '2026-02-02 09:00:00');
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion_a, date '2026-02-01', timestamp '2026-03-02 09:00:00');
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion_a, date '2026-03-01', timestamp '2026-04-02 09:00:00');
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion_a, date '2026-04-01', timestamp '2026-05-02 09:00:00');
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion_b, date '2026-01-01', timestamp '2026-02-02 09:00:00');
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion_b, date '2026-02-01', timestamp '2026-03-02 09:00:00');
  verificar('E0 la conexion A debe 80.000 y la B 40.000 antes de los planes',
            pkg_pagos.deuda_conexion(v_id_conexion_a) = 80000 and pkg_pagos.deuda_conexion(v_id_conexion_b) = 40000,
            'A=' || pkg_pagos.deuda_conexion(v_id_conexion_a) || ' B=' || pkg_pagos.deuda_conexion(v_id_conexion_b));

  savepoint antes_de_planes_invalidos;

  -- E1..E5 planes que deben fallar
  v_codigo_error := 0;
  begin
    v_id_plan_a := pkg_plan_pago.crear_plan(v_id_conexion_a, 20, 4);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E1 una entrega del 20 % (minimo 30 %) se rechaza con ORA-20048', v_codigo_error = -20048, 'codigo=' || v_codigo_error);
  rollback to savepoint antes_de_planes_invalidos;

  v_codigo_error := 0;
  begin
    v_id_plan_a := pkg_plan_pago.crear_plan(v_id_conexion_a, 30, 13);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E2 13 cuotas (maximo 12) se rechaza con ORA-20050', v_codigo_error = -20050, 'codigo=' || v_codigo_error);
  rollback to savepoint antes_de_planes_invalidos;

  v_codigo_error := 0;
  begin
    v_id_plan_a := pkg_plan_pago.crear_plan(v_id_conexion_a, 30, 4, 500);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E3 un interes de 500 % anual supera el tope y se rechaza con ORA-20051', v_codigo_error = -20051, 'codigo=' || v_codigo_error);
  rollback to savepoint antes_de_planes_invalidos;

  v_codigo_error := 0;
  begin
    v_id_plan_a := pkg_plan_pago.crear_plan(v_id_conexion_a, 100, 4);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E4 una entrega del 100 % se rechaza con ORA-20111', v_codigo_error = -20111, 'codigo=' || v_codigo_error);
  rollback to savepoint antes_de_planes_invalidos;

  v_codigo_error := 0;
  begin
    v_id_plan_a := pkg_plan_pago.crear_plan(-1, 30, 4);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E5 una conexion inexistente se rechaza con ORA-20111', v_codigo_error = -20111, 'codigo=' || v_codigo_error);

  -- E6..E9 plan valido de la conexion A: 30 % de entrega y 4 cuotas
  v_id_plan_a := pkg_plan_pago.crear_plan(v_id_conexion_a, 30, 4);
  select estado || '/' || deuda_total_gs || '/' || entrega_gs || '/' || saldo_financiado_gs into v_texto
    from plan_pago where id_plan_pago = v_id_plan_a;
  verificar('E6 el plan nace PENDIENTE con deuda 80.000, entrega 24.000 y saldo 56.000',
            v_texto = 'PENDIENTE/80000/24000/56000', v_texto);
  select count(*), sum(monto_gs) into v_cantidad, v_suma from plan_pago_cuota where id_plan_pago = v_id_plan_a;
  verificar('E7 hay 5 cuotas (entrega + 4) que suman 80.000', v_cantidad = 5 and v_suma = 80000,
            'cuotas=' || v_cantidad || ' suma=' || v_suma);
  select count(*), sum(saldo_incluido_gs) into v_cantidad, v_suma from plan_pago_comprobante where id_plan_pago = v_id_plan_a;
  verificar('E8 el plan incluye los 4 comprobantes vencidos por 80.000', v_cantidad = 4 and v_suma = 80000,
            'comprobantes=' || v_cantidad || ' suma=' || v_suma);

  v_codigo_error := 0;
  begin
    v_id_plan_b := pkg_plan_pago.crear_plan(v_id_conexion_a, 30, 4);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E9 un segundo plan sobre la misma deuda se rechaza con ORA-20111', v_codigo_error = -20111, 'codigo=' || v_codigo_error);

  -- E10..E12 pagos que no sirven para pagar la entrega
  v_id_pago_pasarela := pkg_pagos.registrar_pago(v_id_conexion_a, 24000, 'PASARELA', 'PSR-13E-1');
  v_codigo_error := 0;
  begin
    pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago_pasarela, v_tipo_cuota, v_numero_cuota);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E10 un pago de pasarela todavia pendiente se rechaza con ORA-20112', v_codigo_error = -20112, 'codigo=' || v_codigo_error);

  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion_a, 10000);
  v_codigo_error := 0;
  begin
    pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago, v_tipo_cuota, v_numero_cuota);
  exception when others then v_codigo_error := sqlcode; end;
  select estado into v_texto from plan_pago_cuota where id_plan_pago = v_id_plan_a and nro_cuota = 0;
  verificar('E11 un pago de 10.000 no alcanza la entrega de 24.000: ORA-20112 y la entrega sigue PENDIENTE',
            v_codigo_error = -20112 and v_texto = 'PENDIENTE', 'codigo=' || v_codigo_error || ' estado=' || v_texto);

  v_id_pago_otra_conexion := pkg_pagos.registrar_pago(v_id_conexion_b, 24000);
  v_codigo_error := 0;
  begin
    pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago_otra_conexion, v_tipo_cuota, v_numero_cuota);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E12 el pago de otra conexion se rechaza con ORA-20112', v_codigo_error = -20112, 'codigo=' || v_codigo_error);

  -- E13..E14 se paga la entrega: el plan pasa a VIGENTE
  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion_a, 24000);
  pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago, v_tipo_cuota, v_numero_cuota);
  verificar('E13 se pago la ENTREGA (cuota 0) y el plan quedo VIGENTE',
            v_tipo_cuota = 'ENTREGA' and v_numero_cuota = 0 and estado_plan(v_id_plan_a) = 'VIGENTE',
            v_tipo_cuota || '/' || v_numero_cuota || '/' || estado_plan(v_id_plan_a));
  select nvl(sum(monto_aplicado_gs), 0) into v_suma from pago_aplicacion where id_pago = v_id_pago;
  verificar('E13b el pago de la entrega se aplico: 24.000 aplicados y la conexion debe 56.000',
            v_suma = 24000 and pkg_pagos.deuda_conexion(v_id_conexion_a) = 56000,
            'aplicado=' || v_suma || ' deuda=' || pkg_pagos.deuda_conexion(v_id_conexion_a));

  v_codigo_error := 0;
  begin
    pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago, v_tipo_cuota, v_numero_cuota);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E14 el mismo pago no se puede usar dos veces: ORA-20112', v_codigo_error = -20112, 'codigo=' || v_codigo_error);

  -- E15 primera cuota
  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion_a, 14000);
  pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago, v_tipo_cuota, v_numero_cuota);
  verificar('E15 se pago la cuota 1 y el plan sigue VIGENTE',
            v_tipo_cuota = 'CUOTA' and v_numero_cuota = 1 and estado_plan(v_id_plan_a) = 'VIGENTE',
            v_tipo_cuota || '/' || v_numero_cuota || '/' || estado_plan(v_id_plan_a));

  v_codigo_error := 0;
  begin
    pkg_plan_pago.anular_plan(v_id_plan_a, 'Intento de anular un plan vigente');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E16 un plan VIGENTE no se anula: ORA-20113', v_codigo_error = -20113, 'codigo=' || v_codigo_error);

  pkg_plan_pago.verificar_incumplimientos(v_id_empresa, v_incumplidos, v_anulados);
  verificar('E17 con las cuotas al dia el plan A no se declara incumplido', estado_plan(v_id_plan_a) = 'VIGENTE',
            estado_plan(v_id_plan_a));

  -- E18 se pagan las cuotas 2, 3 y 4: el plan queda CUMPLIDO
  for v_vuelta in 2 .. 3 loop
    v_id_pago := pkg_pagos.registrar_pago(v_id_conexion_a, 14000);
    pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago, v_tipo_cuota, v_numero_cuota);
  end loop;
  verificar('E18 tras la cuota 3 el plan sigue VIGENTE', estado_plan(v_id_plan_a) = 'VIGENTE', estado_plan(v_id_plan_a));
  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion_a, 14000);
  pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago, v_tipo_cuota, v_numero_cuota);
  verificar('E19 tras la cuota 4 el plan queda CUMPLIDO y la conexion sin deuda',
            v_numero_cuota = 4 and estado_plan(v_id_plan_a) = 'CUMPLIDO' and pkg_pagos.deuda_conexion(v_id_conexion_a) = 0,
            v_numero_cuota || '/' || estado_plan(v_id_plan_a) || '/deuda=' || pkg_pagos.deuda_conexion(v_id_conexion_a));
  select count(*) into v_cantidad from plan_pago_comprobante where id_plan_pago = v_id_plan_a and plan_activo = 'S';
  verificar('E20 al cumplirse, ningun comprobante queda atado al plan', v_cantidad = 0, 'activos=' || v_cantidad);

  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion_a, 14000);
  v_codigo_error := 0;
  begin
    pkg_plan_pago.pagar_cuota(v_id_plan_a, v_id_pago, v_tipo_cuota, v_numero_cuota);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E21 un plan CUMPLIDO no admite mas pagos: ORA-20113', v_codigo_error = -20113, 'codigo=' || v_codigo_error);

  -- E22..E23 plan B con la primera cuota ya vencida: se paga la entrega y despues se incumple
  v_id_plan_b := pkg_plan_pago.crear_plan(v_id_conexion_b, 30, 2, 0, trunc(sysdate) - 5);
  v_id_pago := pkg_pagos.registrar_pago(v_id_conexion_b, 12000);
  pkg_plan_pago.pagar_cuota(v_id_plan_b, v_id_pago, v_tipo_cuota, v_numero_cuota);
  verificar('E22 el plan B (40.000, entrega 12.000, 2 cuotas de 14.000) queda VIGENTE tras la entrega',
            estado_plan(v_id_plan_b) = 'VIGENTE', estado_plan(v_id_plan_b));

  pkg_plan_pago.verificar_incumplimientos(v_id_empresa, v_incumplidos, v_anulados);
  select estado || '/' || nvl(motivo_cierre, 'sin motivo') into v_texto from plan_pago where id_plan_pago = v_id_plan_b;
  verificar('E23 la cuota 1 vencida sin pagar deja el plan B INCUMPLIDO con motivo',
            v_incumplidos >= 1 and v_texto = 'INCUMPLIDO/Cuota vencida sin pagar', 'incumplidos=' || v_incumplidos || ' ' || v_texto);
  select count(*) into v_cantidad from plan_pago_cuota where id_plan_pago = v_id_plan_b and estado = 'PENDIENTE';
  verificar('E24 las cuotas sin pagar del plan incumplido quedaron ANULADAS', v_cantidad = 0, 'pendientes=' || v_cantidad);
  verificar('E25 la conexion B vuelve a deber 28.000 sin plan que la cubra',
            pkg_pagos.deuda_conexion(v_id_conexion_b) = 28000, 'deuda=' || pkg_pagos.deuda_conexion(v_id_conexion_b));

  -- E26 plan nuevo con la entrega vencida: se anula solo
  v_id_plan_b_entrega_vencida := pkg_plan_pago.crear_plan(v_id_conexion_b, 30, 2, 0, null, -1);
  pkg_plan_pago.verificar_incumplimientos(v_id_empresa, v_incumplidos, v_anulados);
  select estado || '/' || nvl(motivo_cierre, 'sin motivo') into v_texto
    from plan_pago where id_plan_pago = v_id_plan_b_entrega_vencida;
  verificar('E26 una entrega no pagada a tiempo anula el plan pendiente',
            v_anulados >= 1 and v_texto = 'ANULADO/Entrega no pagada a tiempo', 'anulados=' || v_anulados || ' ' || v_texto);

  -- E27..E30 anulacion manual
  v_id_plan_b_manual := pkg_plan_pago.crear_plan(v_id_conexion_b, 30, 2);
  v_codigo_error := 0;
  begin
    pkg_plan_pago.anular_plan(v_id_plan_b_manual, '   ');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E27 anular sin motivo se rechaza con ORA-20113', v_codigo_error = -20113, 'codigo=' || v_codigo_error);

  pkg_plan_pago.anular_plan(v_id_plan_b_manual, 'El usuario pidio rehacer el plan');
  select count(*) into v_cantidad from plan_pago_cuota where id_plan_pago = v_id_plan_b_manual and estado = 'PENDIENTE';
  verificar('E28 el plan pendiente se anula con motivo y sin cuotas pendientes',
            estado_plan(v_id_plan_b_manual) = 'ANULADO' and v_cantidad = 0,
            estado_plan(v_id_plan_b_manual) || ' pendientes=' || v_cantidad);
  verificar('E29 al anular el plan la deuda vuelve a quedar libre (28.000)',
            pkg_pagos.deuda_conexion(v_id_conexion_b) = 28000, 'deuda=' || pkg_pagos.deuda_conexion(v_id_conexion_b));

  v_codigo_error := 0;
  begin
    pkg_plan_pago.anular_plan(-1, 'No existe');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('E30 anular un plan inexistente se rechaza con ORA-20113', v_codigo_error = -20113, 'codigo=' || v_codigo_error);

  dbms_output.put_line('-----------------------------------------------');
  dbms_output.put_line('Resultado: ' || v_pruebas_correctas || ' de ' || v_pruebas_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Datos de prueba deshechos (rollback).');
end;
/
