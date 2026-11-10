select 'antes' as momento,
       (select count(*) from plan_pago) planes, (select count(*) from plan_pago_comprobante) plan_comprobantes,
       (select count(*) from plan_pago_cuota) plan_cuotas, (select count(*) from comprobante) comprobantes,
       (select count(*) from pago) pagos, (select count(*) from pago_aplicacion) aplicaciones,
       (select count(*) from evento_servicio) eventos, (select count(*) from conexion) conexiones,
       (select count(*) from empresa) empresas, (select count(*) from permiso) permisos
from dual;

insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba J', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '9876543' from empresa where nombre = 'Empresa Prueba J';

insert into conexion (id_empresa, id_persona, codigo, direccion)
select p.id_empresa, p.id_persona, c.codigo, 'Domicilio de prueba'
from persona p,
     (select 'CON-J1' as codigo from dual union all select 'CON-J2' from dual) c
where p.cedula = '9876543' and p.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');

insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde)
select e.id_empresa, u.id_usuario, 15, trunc(sysdate)
from empresa e, usuario u where e.nombre = 'Empresa Prueba J' and u.nombre_usuario = 'proceso_sistema';
commit;

insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, v.numero, 'MENSUAL', v.periodo,
       0, v.monto, add_months(v.periodo, 1), add_months(v.periodo, 1) + 9
from conexion k
join (select 'J-0001' as numero, date '2026-03-01' as periodo, 50000 as monto, 'CON-J1' as conexion from dual
      union all select 'J-0002', date '2026-04-01', 50000, 'CON-J1' from dual
      union all select 'J-0003', date '2026-05-01', 20000, 'CON-J1' from dual
      union all select 'J2-0001', date '2026-03-01', 10000, 'CON-J2' from dual) v on v.conexion = k.codigo
join tarifa t on t.id_empresa = k.id_empresa
cross join usuario u
where k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J')
  and u.nombre_usuario = 'proceso_sistema';
commit;

select codigo, valor_defecto, valor_minimo, valor_maximo from parametro where codigo like 'PLAN_PAGO%' order by codigo;

-- 1. ORA-20052: un plan que nace ya confirmado
insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs,
                       saldo_financiado_gs, cantidad_cuotas, estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 100000, 30, 30000, 70000, 12, 'PENDIENTE', systimestamp
from conexion k, usuario u where k.codigo = 'CON-J1' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Plan de la conexion CON-J1: deuda de 100.000 Gs, entrega del 30 % y 70.000 Gs en 12 cuotas (esto sí debe funcionar)
insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs,
                       saldo_financiado_gs, cantidad_cuotas)
select k.id_empresa, k.id_conexion, u.id_usuario, 100000, 30, 30000, 70000, 12
from conexion k, usuario u where k.codigo = 'CON-J1' and u.nombre_usuario = 'proceso_sistema';
commit;

-- 2. ORA-20054: incluir 60.000 Gs de un comprobante que solo debe 50.000
insert into plan_pago_comprobante (id_plan_pago, id_comprobante, id_empresa, id_conexion, saldo_incluido_gs)
select p.id_plan_pago, c.id_comprobante, p.id_empresa, p.id_conexion, 60000
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J1'
join comprobante c on c.id_conexion = p.id_conexion and c.numero = 'J-0001';

rollback;

-- Incluir los dos comprobantes vencidos (esto sí debe funcionar)
insert into plan_pago_comprobante (id_plan_pago, id_comprobante, id_empresa, id_conexion, saldo_incluido_gs)
select p.id_plan_pago, c.id_comprobante, p.id_empresa, p.id_conexion, 50000
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J1'
join comprobante c on c.id_conexion = p.id_conexion and c.numero in ('J-0001', 'J-0002');

-- La entrega y las cuotas 1 a 11 (5.833 Gs cada una)
insert into plan_pago_cuota (id_empresa, id_conexion, id_plan_pago, nro_cuota, tipo, fecha_vencimiento, monto_gs)
select p.id_empresa, p.id_conexion, p.id_plan_pago, n.nro,
       case when n.nro = 0 then 'ENTREGA' else 'CUOTA' end,
       trunc(sysdate) + 30 * n.nro + 7,
       case when n.nro = 0 then 30000 else 5833 end
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J1'
cross join (select level - 1 as nro from dual connect by level <= 12) n;
commit;

-- 3. ORA-20049: confirmar con 11 cuotas cuando el plan dice 12
update plan_pago set estado = 'PENDIENTE', fecha_confirmacion = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

-- La cuota 12 absorbe el resto: 11 x 5.833 + 5.837 = 70.000 (esto sí debe funcionar)
insert into plan_pago_cuota (id_empresa, id_conexion, id_plan_pago, nro_cuota, tipo, fecha_vencimiento, monto_gs)
select p.id_empresa, p.id_conexion, p.id_plan_pago, 12, 'CUOTA', trunc(sysdate) + 367, 5837
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J1';
commit;

-- 4. ORA-20048: entrega del 20 % cuando la prestadora exige 30 %
update plan_pago set entrega_pct = 20, entrega_gs = 20000, saldo_financiado_gs = 80000,
                     estado = 'PENDIENTE', fecha_confirmacion = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

-- 5. ORA-20050: 13 cuotas cuando el maximo es 12
update plan_pago set cantidad_cuotas = 13, estado = 'PENDIENTE', fecha_confirmacion = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

-- 6. ORA-20051: interes del 5 % cuando la prestadora no puede cobrar interes
update plan_pago set interes_anual_pct = 5, estado = 'PENDIENTE', fecha_confirmacion = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

rollback;

-- Confirmar el plan (esto sí debe funcionar)
update plan_pago set estado = 'PENDIENTE', fecha_confirmacion = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');
commit;

-- 7. ORA-20055: agregar una cuota a un plan ya confirmado
insert into plan_pago_cuota (id_empresa, id_conexion, id_plan_pago, nro_cuota, tipo, fecha_vencimiento, monto_gs)
select p.id_empresa, p.id_conexion, p.id_plan_pago, 13, 'CUOTA', trunc(sysdate) + 400, 1000
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J1';

-- 8. ORA-20052: pasar a vigente sin haber pagado la entrega
update plan_pago set estado = 'VIGENTE', fecha_inicio = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

rollback;

-- Dos pagos: la entrega ya confirmada y una cuota por pasarela que sigue pendiente
insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa,
                  estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 30000, 'EFECTIVO', 'REC-J-1', 'CONFIRMADO', systimestamp
from conexion k, usuario u where k.codigo = 'CON-J1' and u.nombre_usuario = 'proceso_sistema';

insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa)
select k.id_empresa, k.id_conexion, u.id_usuario, 25833, 'PASARELA', 'TX-J-1'
from conexion k, usuario u where k.codigo = 'CON-J1' and u.nombre_usuario = 'proceso_sistema';
commit;

-- Pagar la entrega y pasar el plan a vigente (esto sí debe funcionar)
update plan_pago_cuota
   set estado = 'PAGADA', fecha_pago = trunc(sysdate),
       id_pago = (select id_pago from pago where referencia_externa = 'REC-J-1')
 where tipo = 'ENTREGA'
   and id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

update plan_pago set estado = 'VIGENTE', fecha_inicio = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');
commit;

-- 9. ORA-20056: modificar una cuota ya pagada
update plan_pago_cuota set monto_gs = 1
 where tipo = 'ENTREGA' and id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

-- 10. ORA-20056: pagar la cuota 1 con un pago que sigue pendiente
update plan_pago_cuota
   set estado = 'PAGADA', fecha_pago = trunc(sysdate),
       id_pago = (select id_pago from pago where referencia_externa = 'TX-J-1')
 where nro_cuota = 1 and id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

-- 11. ORA-20052: dar por cumplido un plan con cuotas pendientes
update plan_pago set estado = 'CUMPLIDO', fecha_cierre = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

-- 12. ORA-20052: declarar incumplido un plan sin cuotas vencidas
update plan_pago
   set estado = 'INCUMPLIDO', fecha_cierre = systimestamp, motivo_cierre = 'Prueba',
       id_usuario_cierre = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J1');

-- 13. ORA-00001: un segundo plan activo para la misma conexion
insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs,
                       saldo_financiado_gs, cantidad_cuotas)
select k.id_empresa, k.id_conexion, u.id_usuario, 20000, 30, 6000, 14000, 2
from conexion k, usuario u where k.codigo = 'CON-J1' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- El comprobante mensual J-0003 (consumo de mayo) se paga normalmente
insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa,
                  estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 20000, 'EFECTIVO', 'REC-J-3', 'CONFIRMADO', systimestamp
from conexion k, usuario u where k.codigo = 'CON-J1' and u.nombre_usuario = 'proceso_sistema';

insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 20000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-J-3' and c.numero = 'J-0003' and u.nombre_usuario = 'proceso_sistema';

update comprobante set estado = 'PAGADO' where numero = 'J-0003';
commit;

select c.numero, c.estado, fn_saldo_comprobante(c.id_comprobante) as saldo, fn_plan_cubre(c.id_comprobante) as cubierto_por_plan
from comprobante c where c.numero like 'J-%' order by c.numero;

-- 14. ORA-20053: programar un corte cuando todo lo vencido esta cubierto por un plan al dia
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, dias_mora, fecha_programada)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 93, systimestamp
from comprobante c where c.numero = 'J-0001';

-- Reactivar: la deuda vieja esta cubierta por el plan, asi que se permite (esto sí debe funcionar)
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'REACTIVACION', 'EJECUTADO', 0,
       systimestamp, 'MANUAL'
from comprobante c where c.numero = 'J-0001';
commit;

-- Un consumo nuevo sin pagar (junio): el plan no lo cubre
insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, 'J-0004', 'MENSUAL', date '2026-06-01',
       0, 20000, timestamp '2026-07-01 00:00:00', date '2026-07-10'
from conexion k join tarifa t on t.id_empresa = k.id_empresa cross join usuario u
where k.codigo = 'CON-J1' and u.nombre_usuario = 'proceso_sistema';
commit;

-- 15. ORA-20017: reactivar cuando hay un consumo nuevo sin pagar
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'REACTIVACION', 'EJECUTADO', 0,
       systimestamp, 'MANUAL'
from comprobante c where c.numero = 'J-0004';

-- Programar el corte por el consumo nuevo vencido: el plan no lo protege (esto sí debe funcionar)
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, dias_mora, fecha_programada)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 93, systimestamp
from comprobante c where c.numero = 'J-0004';
commit;

select c.numero, fn_plan_cubre(c.id_comprobante) as cubierto_por_plan
from comprobante c where c.numero in ('J-0001', 'J-0002', 'J-0004') order by c.numero;

-- Segunda conexion: plan de 10.000 Gs (entrega 3.000 y dos cuotas de 3.500) con la cuota 1 ya vencida
insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs,
                       saldo_financiado_gs, cantidad_cuotas)
select k.id_empresa, k.id_conexion, u.id_usuario, 10000, 30, 3000, 7000, 2
from conexion k, usuario u where k.codigo = 'CON-J2' and u.nombre_usuario = 'proceso_sistema';

insert into plan_pago_comprobante (id_plan_pago, id_comprobante, id_empresa, id_conexion, saldo_incluido_gs)
select p.id_plan_pago, c.id_comprobante, p.id_empresa, p.id_conexion, 10000
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J2'
join comprobante c on c.id_conexion = p.id_conexion and c.numero = 'J2-0001';

insert into plan_pago_cuota (id_empresa, id_conexion, id_plan_pago, nro_cuota, tipo, fecha_vencimiento, monto_gs)
select p.id_empresa, p.id_conexion, p.id_plan_pago, v.nro, v.tipo, trunc(sysdate) + v.dias, v.monto
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J2'
cross join (select 0 as nro, 'ENTREGA' as tipo, -20 as dias, 3000 as monto from dual
            union all select 1, 'CUOTA', -10, 3500 from dual
            union all select 2, 'CUOTA', 30, 3500 from dual) v;

update plan_pago set estado = 'PENDIENTE', fecha_confirmacion = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J2');

insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa,
                  estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 3000, 'EFECTIVO', 'REC-J-2', 'CONFIRMADO', systimestamp
from conexion k, usuario u where k.codigo = 'CON-J2' and u.nombre_usuario = 'proceso_sistema';

update plan_pago_cuota
   set estado = 'PAGADA', fecha_pago = trunc(sysdate),
       id_pago = (select id_pago from pago where referencia_externa = 'REC-J-2')
 where tipo = 'ENTREGA' and id_conexion = (select id_conexion from conexion where codigo = 'CON-J2');

update plan_pago set estado = 'VIGENTE', fecha_inicio = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J2');
commit;

-- 16. ORA-20052: dar por cumplido el segundo plan con cuotas pendientes
update plan_pago set estado = 'CUMPLIDO', fecha_cierre = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J2') and estado = 'VIGENTE';

rollback;

-- Declarar incumplido el segundo plan: tiene una cuota vencida sin pagar (esto sí debe funcionar)
update plan_pago
   set estado = 'INCUMPLIDO', fecha_cierre = systimestamp, motivo_cierre = 'Cuota 1 vencida sin pagar',
       id_usuario_cierre = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-J2') and estado = 'VIGENTE';
commit;

select c.numero, fn_plan_cubre(c.id_comprobante) as cubierto_por_plan,
       (select pc.plan_activo from plan_pago_comprobante pc where pc.id_comprobante = c.id_comprobante) as plan_activo
from comprobante c where c.numero = 'J2-0001';

-- Un tercer plan para la segunda conexion, ya que el anterior se cerro (esto sí debe funcionar)
insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs,
                       saldo_financiado_gs, cantidad_cuotas)
select k.id_empresa, k.id_conexion, u.id_usuario, 10000, 30, 3000, 7000, 2
from conexion k, usuario u where k.codigo = 'CON-J2' and u.nombre_usuario = 'proceso_sistema';

insert into plan_pago_comprobante (id_plan_pago, id_comprobante, id_empresa, id_conexion, saldo_incluido_gs)
select p.id_plan_pago, c.id_comprobante, p.id_empresa, p.id_conexion, 10000
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J2' and p.estado = 'BORRADOR'
join comprobante c on c.id_conexion = p.id_conexion and c.numero = 'J2-0001';
commit;

-- 17. ORA-00001: incluir dos veces el mismo comprobante en el mismo plan
insert into plan_pago_comprobante (id_plan_pago, id_comprobante, id_empresa, id_conexion, saldo_incluido_gs)
select p.id_plan_pago, c.id_comprobante, p.id_empresa, p.id_conexion, 5000
from plan_pago p join conexion k on k.id_conexion = p.id_conexion and k.codigo = 'CON-J2' and p.estado = 'BORRADOR'
join comprobante c on c.id_conexion = p.id_conexion and c.numero = 'J2-0001';

rollback;

select k.codigo as conexion, p.estado, p.deuda_total_gs, p.entrega_gs, p.saldo_financiado_gs, p.cantidad_cuotas,
       (select count(*) from plan_pago_cuota q where q.id_plan_pago = p.id_plan_pago and q.estado = 'PAGADA') as pagadas,
       (select count(*) from plan_pago_cuota q where q.id_plan_pago = p.id_plan_pago) as items
from plan_pago p join conexion k on k.id_conexion = p.id_conexion
order by k.codigo, p.id_plan_pago;

delete from evento_servicio where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from plan_pago_cuota where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from plan_pago_comprobante where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from plan_pago where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from pago_aplicacion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from pago where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from comprobante where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from tarifa where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from persona where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba J');
commit;
delete from empresa where nombre = 'Empresa Prueba J';
commit;

select 'despues' as momento,
       (select count(*) from plan_pago) planes, (select count(*) from plan_pago_comprobante) plan_comprobantes,
       (select count(*) from plan_pago_cuota) plan_cuotas, (select count(*) from comprobante) comprobantes,
       (select count(*) from pago) pagos, (select count(*) from pago_aplicacion) aplicaciones,
       (select count(*) from evento_servicio) eventos, (select count(*) from conexion) conexiones,
       (select count(*) from empresa) empresas, (select count(*) from permiso) permisos
from dual;
