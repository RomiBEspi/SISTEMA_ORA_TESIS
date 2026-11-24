-- 13C-2: pruebas funcionales de PKG_PAGOS. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa              number;
  v_id_usuario_sistema      number;
  v_id_regimen              number;
  v_id_tipo_prestadora      number;
  v_id_persona              number;
  v_id_tarifa               number;
  v_id_conexion             number;
  v_id_comprobante_julio    number;
  v_id_comprobante_agosto   number;
  v_id_comprobante_setiembre number;
  v_id_comprobante_octubre  number;
  v_id_pago_a               number;
  v_id_pago_b               number;
  v_id_pago_c               number;
  v_id_pago_auxiliar        number;
  v_aplicado_gs             number;
  v_saldo_a_favor_gs        number;
  v_cantidad                number;
  v_texto                   varchar2(200);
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

  function estado_de(p_id_comprobante number) return varchar2 is
    v_estado comprobante.estado%type;
  begin
    select estado into v_estado from comprobante where id_comprobante = p_id_comprobante;
    return v_estado;
  end;
begin
  select id_empresa, id_regimen, id_tipo_prestadora
    into v_id_empresa, v_id_regimen, v_id_tipo_prestadora from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';

  -- Tarifa de prueba (solo cargo fijo de 20.000) y tasa retributiva de 1,5 %: cada comprobante lleva 300 de tasa
  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Prueba 13C');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Prueba 13C';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13C', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;
  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_id_regimen, v_id_tipo_prestadora, 0, 1.5, 'RES-PRUEBA-13C', date '2026-01-01', v_id_usuario_sistema, 'Prueba 13C');

  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13C', '9999915');
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and cedula = '9999915';
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona, 'CON-13C', 'Prueba 13C');
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'CON-13C';
  update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = v_id_conexion;

  -- Tres comprobantes de 20.000 (tasa 300 cada uno): julio, agosto y setiembre
  v_id_comprobante_julio     := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-07-01', timestamp '2026-08-02 09:00:00');
  v_id_comprobante_agosto    := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-08-01', timestamp '2026-09-02 09:00:00');
  v_id_comprobante_setiembre := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-09-01', timestamp '2026-10-02 09:00:00');
  verificar('P0 la conexion debe 60.000 Gs antes de pagar', pkg_pagos.deuda_conexion(v_id_conexion) = 60000,
            'deuda=' || pkg_pagos.deuda_conexion(v_id_conexion));

  -- P1 pago en efectivo de 30.000: cancela julio y paga 10.000 de agosto (el mas antiguo primero)
  v_id_pago_a := pkg_pagos.registrar_pago(v_id_conexion, 30000);
  select estado || '/' || referencia_externa into v_texto from pago where id_pago = v_id_pago_a;
  verificar('P1 el pago en efectivo nace confirmado y recibe numero de recibo', v_texto like 'CONFIRMADO/REC%', v_texto);
  pkg_pagos.imputar_pago(v_id_pago_a, v_aplicado_gs, v_saldo_a_favor_gs);
  verificar('P1b se aplicaron 30.000 y no queda saldo a favor', v_aplicado_gs = 30000 and v_saldo_a_favor_gs = 0,
            'aplicado=' || v_aplicado_gs || ' saldo=' || v_saldo_a_favor_gs);
  verificar('P1c julio queda PAGADO y agosto no', estado_de(v_id_comprobante_julio) = 'PAGADO'
            and estado_de(v_id_comprobante_agosto) <> 'PAGADO',
            estado_de(v_id_comprobante_julio) || '/' || estado_de(v_id_comprobante_agosto));
  select monto_aplicado_gs || '/' || monto_tasa_gs into v_texto
    from pago_aplicacion where id_pago = v_id_pago_a and id_comprobante = v_id_comprobante_agosto;
  verificar('P1d en agosto se aplicaron 10.000 y la tasa de 300 se cobro primero', v_texto = '10000/300', v_texto);

  -- P2 segundo pago de 40.000: cubre el resto de agosto y setiembre; sobran 10.000
  v_id_pago_b := pkg_pagos.registrar_pago(v_id_conexion, 40000);
  pkg_pagos.imputar_pago(v_id_pago_b, v_aplicado_gs, v_saldo_a_favor_gs);
  verificar('P2 se aplicaron 30.000 y sobran 10.000 a favor', v_aplicado_gs = 30000 and v_saldo_a_favor_gs = 10000,
            'aplicado=' || v_aplicado_gs || ' saldo=' || v_saldo_a_favor_gs);
  verificar('P2b la conexion queda sin deuda y con 10.000 de saldo a favor',
            pkg_pagos.deuda_conexion(v_id_conexion) = 0 and fn_saldo_a_favor(v_id_conexion) = 10000,
            'deuda=' || pkg_pagos.deuda_conexion(v_id_conexion) || ' favor=' || fn_saldo_a_favor(v_id_conexion));

  -- P3 sale el comprobante de octubre y el saldo a favor se aplica
  v_id_comprobante_octubre := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-10-01', timestamp '2026-11-02 09:00:00');
  pkg_pagos.aplicar_saldo_a_favor(v_id_conexion, v_aplicado_gs);
  select origen into v_texto from pago_aplicacion
   where id_pago = v_id_pago_b and id_comprobante = v_id_comprobante_octubre;
  verificar('P3 el saldo a favor de 10.000 se aplico a octubre con origen SALDO_FAVOR',
            v_aplicado_gs = 10000 and v_texto = 'SALDO_FAVOR' and fn_saldo_a_favor(v_id_conexion) = 0
            and pkg_pagos.deuda_conexion(v_id_conexion) = 10000,
            'aplicado=' || v_aplicado_gs || ' origen=' || v_texto || ' deuda=' || pkg_pagos.deuda_conexion(v_id_conexion));

  -- P4 pago por pasarela: nace pendiente, no se aplica hasta confirmarse
  v_id_pago_c := pkg_pagos.registrar_pago(v_id_conexion, 10000, 'PASARELA', 'PSR-13C-1');
  select estado into v_texto from pago where id_pago = v_id_pago_c;
  verificar('P4 el pago por pasarela nace pendiente', v_texto = 'PENDIENTE', v_texto);
  begin
    pkg_pagos.imputar_pago(v_id_pago_c, v_aplicado_gs, v_saldo_a_favor_gs);
    verificar('P4b aplicar un pago pendiente debe fallar', false, 'no fallo');
  exception when others then
    verificar('P4b aplicar un pago pendiente falla con ORA-20081', sqlcode = -20081, sqlerrm);
  end;
  pkg_pagos.confirmar_pago(v_id_pago_c);
  pkg_pagos.imputar_pago(v_id_pago_c, v_aplicado_gs, v_saldo_a_favor_gs);
  verificar('P4c confirmado el pago, paga octubre y la conexion queda sin deuda',
            v_aplicado_gs = 10000 and pkg_pagos.deuda_conexion(v_id_conexion) = 0 and estado_de(v_id_comprobante_octubre) = 'PAGADO',
            'aplicado=' || v_aplicado_gs || ' deuda=' || pkg_pagos.deuda_conexion(v_id_conexion));

  -- P5 casos que deben fallar
  begin
    v_id_pago_auxiliar := pkg_pagos.registrar_pago(v_id_conexion, 5000, 'PASARELA');
    verificar('P5 pasarela sin referencia debe fallar', false, 'no fallo');
  exception when others then
    verificar('P5 pasarela sin referencia falla con ORA-20083', sqlcode = -20083, sqlerrm);
  end;
  begin
    v_id_pago_auxiliar := pkg_pagos.registrar_pago(v_id_conexion, 5000, 'PASARELA', 'PSR-13C-1');
    verificar('P6 referencia repetida debe fallar', false, 'no fallo');
  exception when others then
    verificar('P6 referencia repetida falla con ORA-20082', sqlcode = -20082, sqlerrm);
  end;
  begin
    v_id_pago_auxiliar := pkg_pagos.registrar_pago(v_id_conexion, 0);
    verificar('P7 monto cero debe fallar', false, 'no fallo');
  exception when others then
    verificar('P7 monto cero falla con ORA-20080', sqlcode = -20080, sqlerrm);
  end;
  begin
    v_id_pago_auxiliar := pkg_pagos.registrar_pago(v_id_conexion, 5000, 'TARJETA', 'X-1');
    verificar('P8 medio de pago inexistente debe fallar', false, 'no fallo');
  exception when others then
    verificar('P8 medio de pago inexistente falla con ORA-20080', sqlcode = -20080, sqlerrm);
  end;
  begin
    pkg_pagos.anular_pago(v_id_pago_b, null);
    verificar('P9 anular sin motivo debe fallar', false, 'no fallo');
  exception when others then
    verificar('P9 anular sin motivo falla con ORA-20080', sqlcode = -20080, sqlerrm);
  end;

  -- P10 anulacion del pago B (40.000, aplicado a agosto, setiembre y octubre)
  pkg_pagos.anular_pago(v_id_pago_b, 'Prueba de anulacion 13C');
  select count(*) into v_cantidad from pago_aplicacion where id_pago = v_id_pago_b and estado = 'VIGENTE';
  select estado into v_texto from pago where id_pago = v_id_pago_b;
  verificar('P10 el pago anulado queda ANULADO y sin aplicaciones vigentes', v_texto = 'ANULADO' and v_cantidad = 0,
            v_texto || '/vigentes=' || v_cantidad);
  verificar('P10b la deuda vuelve a 40.000 (agosto 10.000 + setiembre 20.000 + octubre 10.000)',
            pkg_pagos.deuda_conexion(v_id_conexion) = 40000, 'deuda=' || pkg_pagos.deuda_conexion(v_id_conexion));
  verificar('P10c julio sigue pagado; agosto, setiembre y octubre vuelven a deber',
            estado_de(v_id_comprobante_julio) = 'PAGADO'
            and estado_de(v_id_comprobante_agosto) <> 'PAGADO'
            and estado_de(v_id_comprobante_setiembre) <> 'PAGADO'
            and estado_de(v_id_comprobante_octubre) <> 'PAGADO',
            estado_de(v_id_comprobante_julio) || '/' || estado_de(v_id_comprobante_agosto) || '/'
            || estado_de(v_id_comprobante_setiembre) || '/' || estado_de(v_id_comprobante_octubre));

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

select count(*) as conexiones_de_prueba_restantes from conexion where codigo = 'CON-13C';
