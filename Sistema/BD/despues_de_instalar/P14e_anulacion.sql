-- Pruebas del paso 23A (extraidas de 23A_1_anulaciones_vista_paquete_y_pruebas.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


-- ---------------------------------------------------------------------
-- Pruebas (se deshacen al final)
-- ---------------------------------------------------------------------
declare
  v_id_empresa  number;
  v_actor       number;
  v_actor_ajeno number;
  v_conexion    number;   -- PYT-034
  v_plan_cx     number;   -- PYT-001
  v_pago        number;
  v_pago2       number;
  v_plan        number;
  v_aplicado    number;
  v_saldo_fav   number;
  v_deuda_antes number;
  v_deuda_desp  number;
  v_estado      varchar2(12);
  v_cantidad    number;
  v_base_pagos  number;
  v_base_planes number;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_actor from usuario where nombre_usuario = 'admin_pytyvora';
  select id_conexion into v_conexion from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select id_conexion into v_plan_cx  from conexion where id_empresa = v_id_empresa and codigo = 'PYT-001';
  select count(*) into v_base_pagos  from pago      where id_empresa = v_id_empresa;
  select count(*) into v_base_planes from plan_pago where id_empresa = v_id_empresa;
  begin
    select id_usuario into v_actor_ajeno from usuario
     where id_empresa <> v_id_empresa and estado = 'ACTIVO' and rownum = 1;
  exception when no_data_found then v_actor_ajeno := null;
  end;

  -- N1: pago en efectivo aplicado a la deuda y despues anulado
  v_deuda_antes := pkg_pagos.deuda_conexion(v_conexion);
  v_pago := pkg_pagos.registrar_pago(v_conexion, 5000, 'EFECTIVO', null, 'Prueba de anulacion');
  pkg_pagos.imputar_pago(v_pago, v_aplicado, v_saldo_fav);
  verificar('N1 el pago baja la deuda', pkg_pagos.deuda_conexion(v_conexion) < v_deuda_antes,
            'deuda ' || v_deuda_antes || ' -> ' || pkg_pagos.deuda_conexion(v_conexion));
  pkg_anulacion.anular_pago(v_pago, 'Prueba de anulacion desde la aplicacion', v_actor);
  select estado into v_estado from pago where id_pago = v_pago;
  select count(*) into v_cantidad from pago_aplicacion where id_pago = v_pago and estado = 'VIGENTE';
  v_deuda_desp := pkg_pagos.deuda_conexion(v_conexion);
  verificar('N1 el pago queda ANULADO', v_estado = 'ANULADO', v_estado);
  verificar('N1 sus aplicaciones se revierten', v_cantidad = 0, v_cantidad || ' vigentes');
  verificar('N1 la deuda vuelve a lo que era', v_deuda_desp = v_deuda_antes, v_deuda_antes || ' = ' || v_deuda_desp);

  -- N2: anular otra vez el mismo pago
  savepoint sp;
  begin
    pkg_anulacion.anular_pago(v_pago, 'Segundo intento', v_actor);
    verificar('N2 anular dos veces rechazado', false, 'anulo');
  exception when others then
    rollback to savepoint sp;
    verificar('N2 anular dos veces rechazado (20081)', sqlcode = -20081, substr(sqlerrm, 1, 110));
  end;

  -- N3: sin motivo
  v_pago2 := pkg_pagos.registrar_pago(v_conexion, 5000, 'EFECTIVO', null, 'Prueba sin motivo');
  savepoint sp3;
  begin
    pkg_anulacion.anular_pago(v_pago2, '   ', v_actor);
    verificar('N3 anular sin motivo rechazado', false, 'anulo');
  exception when others then
    rollback to savepoint sp3;
    verificar('N3 anular sin motivo rechazado (20080)', sqlcode = -20080, substr(sqlerrm, 1, 110));
  end;

  -- N4: pago inexistente
  begin
    pkg_anulacion.anular_pago(-1, 'Motivo', v_actor);
    verificar('N4 pago inexistente rechazado', false, 'anulo');
  exception when others then
    rollback to savepoint sp3;
    verificar('N4 pago inexistente rechazado (20221)', sqlcode = -20221, substr(sqlerrm, 1, 110));
  end;

  -- N5: actor de otra prestadora
  if v_actor_ajeno is null then
    dbms_output.put_line('OMITIDA N5 no hay usuarios de otra prestadora');
  else
    begin
      pkg_anulacion.anular_pago(v_pago2, 'Motivo', v_actor_ajeno);
      verificar('N5 actor de otra prestadora rechazado', false, 'anulo');
    exception when others then
      rollback to savepoint sp3;
      verificar('N5 actor de otra prestadora rechazado (20222)', sqlcode = -20222, substr(sqlerrm, 1, 110));
    end;
  end if;

  -- N6: actor inexistente
  begin
    pkg_anulacion.anular_pago(v_pago2, 'Motivo', -1);
    verificar('N6 actor inexistente rechazado', false, 'anulo');
  exception when others then
    rollback to savepoint sp3;
    verificar('N6 actor inexistente rechazado (20220)', sqlcode = -20220, substr(sqlerrm, 1, 110));
  end;

  -- N7: plan de pago pendiente anulado
  v_plan := pkg_plan_pago.crear_plan(v_plan_cx, 30, 6);
  select estado into v_estado from plan_pago where id_plan_pago = v_plan;
  verificar('N7 el plan nuevo queda PENDIENTE', v_estado = 'PENDIENTE', v_estado);
  savepoint sp7;
  begin
    pkg_anulacion.anular_plan(v_plan, '  ', v_actor);
    verificar('N7 anular el plan sin motivo rechazado', false, 'anulo');
  exception when others then
    rollback to savepoint sp7;
    verificar('N7 anular el plan sin motivo rechazado (20113)', sqlcode = -20113, substr(sqlerrm, 1, 110));
  end;
  if v_actor_ajeno is not null then
    begin
      pkg_anulacion.anular_plan(v_plan, 'Motivo', v_actor_ajeno);
      verificar('N7 actor de otra prestadora rechazado en el plan', false, 'anulo');
    exception when others then
      rollback to savepoint sp7;
      verificar('N7 actor de otra prestadora rechazado en el plan (20224)', sqlcode = -20224, substr(sqlerrm, 1, 110));
    end;
  end if;
  begin
    pkg_anulacion.anular_plan(-1, 'Motivo', v_actor);
    verificar('N7 plan inexistente rechazado', false, 'anulo');
  exception when others then
    rollback to savepoint sp7;
    verificar('N7 plan inexistente rechazado (20223)', sqlcode = -20223, substr(sqlerrm, 1, 110));
  end;
  pkg_anulacion.anular_plan(v_plan, 'Prueba de anulacion de plan desde la aplicacion', v_actor);
  select estado into v_estado from plan_pago where id_plan_pago = v_plan;
  select count(*) into v_cantidad from comprobante where id_conexion = v_plan_cx and estado <> 'ANULADO'
     and id_comprobante in (select id_comprobante from plan_pago_cuota where id_plan_pago = v_plan);
  verificar('N7 el plan pendiente se anula', v_estado = 'ANULADO', v_estado);

  rollback;
  select count(*) into v_cantidad from pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pagos = ' || v_base_pagos, v_cantidad = v_base_pagos, v_cantidad || ' pagos');
  select count(*) into v_cantidad from plan_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: planes = ' || v_base_planes, v_cantidad = v_base_planes, v_cantidad || ' planes');
exception when others then
  rollback;
  dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

prompt === Vista V_APP_PAGO: pagos de Pytyvora por estado y medio ===
select estado, medio_pago, count(*) as pagos, sum(monto_gs) as monto_gs
  from v_app_pago
 where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora')
 group by estado, medio_pago
 order by estado, medio_pago;

prompt === Morosos: debe seguir en 65 / 19780000 / 989 ===
select count(*) as morosos, sum(deuda_gs) as deuda_gs, sum(meses_adeudados) as meses
  from v_app_moroso where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora');

