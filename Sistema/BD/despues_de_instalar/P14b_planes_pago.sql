-- Pruebas del paso 20A (extraidas de 20A_1_planes_pago_vista_y_pruebas.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


declare
  v_id_empresa  number;
  v_id_conexion number;
  v_id_plan     number;
  v_estado      varchar2(12);
  v_deuda       number;
  v_entrega     number;
  v_saldo       number;
  v_cuotas      number;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'PYT-001';

  -- P1: entrega del 10 % (el minimo es 30 %)
  -- Cada rechazo se deshace con su savepoint: el disparador valida al final de crear_plan,
  -- cuando el plan borrador y sus comprobantes ya se insertaron (en la aplicacion se deshace todo el proceso)
  savepoint antes_p1;
  begin
    v_id_plan := pkg_plan_pago.crear_plan(v_id_conexion, 10, 6);
    verificar('P1 entrega del 10% rechazada', false, 'creo el plan ' || v_id_plan);
  exception when others then
    rollback to savepoint antes_p1;
    verificar('P1 entrega del 10% rechazada', sqlcode = -20048, substr(sqlerrm, 1, 120));
  end;

  -- P2: 13 cuotas (el maximo es 12)
  savepoint antes_p2;
  begin
    v_id_plan := pkg_plan_pago.crear_plan(v_id_conexion, 30, 13);
    verificar('P2 13 cuotas rechazadas', false, 'creo el plan ' || v_id_plan);
  exception when others then
    rollback to savepoint antes_p2;
    verificar('P2 13 cuotas rechazadas', sqlcode = -20050, substr(sqlerrm, 1, 120));
  end;

  -- P3: plan valido, 30 % de entrega y 6 cuotas
  v_id_plan := pkg_plan_pago.crear_plan(v_id_conexion, 30, 6);
  select estado, deuda_total_gs, entrega_gs, saldo_financiado_gs
    into v_estado, v_deuda, v_entrega, v_saldo
    from plan_pago where id_plan_pago = v_id_plan;
  select count(*) into v_cuotas from plan_pago_cuota where id_plan_pago = v_id_plan;
  verificar('P3 plan valido queda PENDIENTE (espera la entrega)', v_estado = 'PENDIENTE', 'estado ' || v_estado);
  verificar('P3 entrega + saldo = deuda', v_entrega + v_saldo = v_deuda,
            'deuda ' || v_deuda || ' = entrega ' || v_entrega || ' + saldo ' || v_saldo);
  dbms_output.put_line('       cuotas generadas: ' || v_cuotas);

  -- P4: un segundo plan activo en la misma conexion
  savepoint antes_p4;
  begin
    v_id_plan := pkg_plan_pago.crear_plan(v_id_conexion, 30, 6);
    verificar('P4 segundo plan activo rechazado', false, 'creo otro plan');
  exception when others then
    rollback to savepoint antes_p4;
    verificar('P4 segundo plan activo rechazado', true, substr(sqlerrm, 1, 120));
  end;

  -- P5: anular el plan pendiente
  select id_plan_pago into v_id_plan from plan_pago
   where id_conexion = v_id_conexion and estado = 'PENDIENTE';
  pkg_plan_pago.anular_plan(v_id_plan, 'Prueba de reglas del plan de pago');
  select estado into v_estado from plan_pago where id_plan_pago = v_id_plan;
  verificar('P5 el plan pendiente se anula', v_estado = 'ANULADO', 'estado ' || v_estado);

  rollback;
  dbms_output.put_line('Pruebas deshechas');
exception when others then
  rollback;
  dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

prompt === Despues de las pruebas: no debe quedar ningun plan (esperado 0) ===
select count(*) as planes from plan_pago where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora');

