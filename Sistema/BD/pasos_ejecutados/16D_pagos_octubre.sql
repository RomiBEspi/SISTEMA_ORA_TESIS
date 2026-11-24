-- =====================================================================
-- AGUATERA - Paso 16D: pagos de octubre de 2026 de los usuarios que lo pagaron (segun la planilla)
-- Ejecutar como AGUATERA, despues de 16C. Son los 35 usuarios que no deben nada hasta octubre
-- (no tienen deuda anterior, asi que el pago se aplica exactamente al comprobante de octubre).
-- Pago en efectivo de 20.000 Gs con PKG_PAGOS. No repetible. Confirma solo si todo sale bien.
-- Fecha del pago: la de la carga (hoy), igual que en 16B_3.
-- =====================================================================
set serveroutput on size unlimited
set define off

declare
  v_id_empresa      number;
  v_id_conexion     number;
  v_id_pago         number;
  v_aplicado_gs     number;
  v_saldo_favor_gs  number;
  v_deuda_gs        number;
  v_pagos           number := 0;
  v_errores         number := 0;
  type t_codigos is table of varchar2(10);
  v_codigos t_codigos := t_codigos(
    'PYT-035', 'PYT-036', 'PYT-037', 'PYT-038', 'PYT-039', 'PYT-040', 'PYT-041',
    'PYT-042', 'PYT-043', 'PYT-044', 'PYT-045', 'PYT-046', 'PYT-047', 'PYT-048',
    'PYT-049', 'PYT-050', 'PYT-051', 'PYT-052', 'PYT-053', 'PYT-054', 'PYT-055',
    'PYT-056', 'PYT-057', 'PYT-058', 'PYT-059', 'PYT-060', 'PYT-061', 'PYT-077',
    'PYT-078', 'PYT-079', 'PYT-080', 'PYT-097', 'PYT-098', 'PYT-099', 'PYT-100');
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';

  for v_i in 1 .. v_codigos.count loop
    begin
      select id_conexion into v_id_conexion from conexion
       where id_empresa = v_id_empresa and codigo = v_codigos(v_i);
      v_deuda_gs := pkg_pagos.deuda_conexion(v_id_conexion);
      if v_deuda_gs <> 20000 then
        raise_application_error(-20999, v_codigos(v_i) || ' debe ' || v_deuda_gs || ' Gs y no 20.000: el pago no se registra');
      end if;
      v_id_pago := pkg_pagos.registrar_pago(v_id_conexion, 20000, 'EFECTIVO', null,
                     'Carga inicial: pago de 2026-10 segun la planilla');
      pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_favor_gs);
      if v_aplicado_gs <> 20000 or v_saldo_favor_gs <> 0 then
        raise_application_error(-20999, v_codigos(v_i) || ': se aplicaron ' || v_aplicado_gs || ' y sobraron ' || v_saldo_favor_gs);
      end if;
      v_pagos := v_pagos + 1;
    exception when others then
      v_errores := v_errores + 1;
      dbms_output.put_line('ERROR en ' || v_codigos(v_i) || ': ' || sqlerrm);
    end;
  end loop;

  if v_errores = 0 then
    commit;
    dbms_output.put_line('Pagos de octubre registrados: ' || v_pagos);
    dbms_output.put_line('Esperado: 35');
  else
    rollback;
    dbms_output.put_line('Con errores: no se confirmo nada (' || v_errores || ')');
  end if;
end;
/

prompt === Verificacion ===
select count(*) as comprobantes, sum(case when estado = 'PAGADO' then 1 else 0 end) as pagados,
       sum(case when estado <> 'PAGADO' then 1 else 0 end) as meses_adeudados
  from comprobante where id_conexion in (select id_conexion from conexion where codigo like 'PYT-%');

select count(*) as usuarios_morosos, sum(saldo) as deuda_gs from (
  select cx.id_conexion, pkg_pagos.deuda_conexion(cx.id_conexion) as saldo
    from conexion cx where cx.codigo like 'PYT-%') where saldo > 0;

select count(*) as usuarios_con_mas_de_3_meses from (
  select id_conexion from comprobante
   where estado <> 'PAGADO' and id_conexion in (select id_conexion from conexion where codigo like 'PYT-%')
   group by id_conexion having count(*) > 3);

select estado_servicio, count(*) as conexiones from conexion where codigo like 'PYT-%' group by estado_servicio order by 2 desc;
