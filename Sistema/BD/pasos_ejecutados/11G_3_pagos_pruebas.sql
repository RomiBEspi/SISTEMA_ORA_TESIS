-- =====================================================================
-- AGUATERA - Paso 11G: pagos y aplicacion a comprobantes
-- PAGO pasa a ser la transaccion de una conexion; PAGO_APLICACION dice a que comprobante se aplico cuanto.
-- El excedente queda como saldo a favor (FN_SALDO_A_FAVOR) y se aplica al siguiente comprobante.
-- (Actualizado despues del 11H: la tarifa de prueba lleva consumo_base_m3.)
-- Requisito: PAGO y PAGO_CONCILIACION vacias (la estructura de PAGO cambia).
-- Orden: 11G_1 (estructura), 11G_2 (funciones y triggers), 11G_3 (pruebas y limpieza).
-- RF propuestos: RF-38 (pago a varios comprobantes), RF-39 (saldo a favor), RF-40 (reversion de pagos).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

-- Las pruebas marcadas ORA-xxxxx deben FALLAR con ese codigo; las demas deben funcionar.

insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba G', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '1234567' from empresa where nombre = 'Empresa Prueba G';

insert into conexion (id_empresa, id_persona, codigo, direccion)
select p.id_empresa, p.id_persona, c.codigo, 'Domicilio de prueba'
from persona p,
     (select 'CON-G1' as codigo from dual union all select 'CON-G2' from dual) c
where p.cedula = '1234567' and p.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');

insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde)
select e.id_empresa, u.id_usuario, 15, trunc(sysdate) from empresa e, usuario u
where e.nombre = 'Empresa Prueba G' and u.nombre_usuario = 'proceso_sistema';
commit;

insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, v.numero, 'MENSUAL', v.periodo,
       0, 20000, add_months(v.periodo, 1), add_months(v.periodo, 1) + 9
from conexion k
join (select 'G-0001' as numero, date '2026-07-01' as periodo, 'CON-G1' as conexion from dual
      union all select 'G-0002', date '2026-08-01', 'CON-G1' from dual
      union all select 'G-0003', date '2026-09-01', 'CON-G1' from dual
      union all select 'G-0004', date '2026-10-01', 'CON-G1' from dual
      union all select 'G2-0001', date '2026-09-01', 'CON-G2' from dual) v on v.conexion = k.codigo
join tarifa t on t.id_empresa = k.id_empresa
cross join usuario u
where k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G')
  and u.nombre_usuario = 'proceso_sistema';

update comprobante
   set estado = 'ANULADO', motivo_anulacion = 'Prueba', fecha_anulacion = systimestamp,
       id_usuario_anulacion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where numero = 'G-0004';

insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa,
                  estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 70000, 'EFECTIVO', 'REC-G-1', 'CONFIRMADO', systimestamp
from conexion k, usuario u
where k.codigo = 'CON-G1' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G')
  and u.nombre_usuario = 'proceso_sistema';

insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa)
select k.id_empresa, k.id_conexion, u.id_usuario, 20000, 'PASARELA', 'TX-G-1'
from conexion k, usuario u
where k.codigo = 'CON-G1' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G')
  and u.nombre_usuario = 'proceso_sistema';
commit;

select c.numero, c.estado, c.monto_total_gs from comprobante c
where c.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G') order by c.numero;

select p.referencia_externa, p.estado, p.monto_gs from pago p
where p.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G') order by p.referencia_externa;

-- 1. ORA-20031: las aplicaciones (75.000) superan el pago (70.000)
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 25000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero in ('G-0001','G-0002','G-0003')
  and u.nombre_usuario = 'proceso_sistema';

-- 2. ORA-20032: 30.000 sobre un comprobante de 20.000
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 30000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero = 'G-0001' and u.nombre_usuario = 'proceso_sistema';

-- 3. ORA-20033: aplicar un pago que sigue pendiente
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 10000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'TX-G-1' and c.numero = 'G-0001' and u.nombre_usuario = 'proceso_sistema';

-- 4. ORA-20034: aplicar a un comprobante anulado
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 5000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero = 'G-0004' and u.nombre_usuario = 'proceso_sistema';

-- 5. ORA-02291: un comprobante de otra conexion
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 5000, u.id_usuario
from pago p cross join comprobante c cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero = 'G2-0001' and u.nombre_usuario = 'proceso_sistema';

-- 6. ORA-02290: monto aplicado en cero
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 0, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero = 'G-0001' and u.nombre_usuario = 'proceso_sistema';

-- 7. ORA-02290: origen invalido
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, origen, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 5000, 'OTRO', u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero = 'G-0001' and u.nombre_usuario = 'proceso_sistema';

-- 8. ORA-20035: marcar pagado un comprobante sin pagos aplicados
update comprobante set estado = 'PAGADO' where numero = 'G-0001';

rollback;

-- Aplicar el pago de 70.000 a los tres comprobantes y marcarlos pagados (esto sí debe funcionar)
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 20000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero in ('G-0001','G-0002','G-0003')
  and u.nombre_usuario = 'proceso_sistema';

update comprobante set estado = 'PAGADO' where numero in ('G-0001','G-0002','G-0003');
commit;

select c.numero, c.estado, c.monto_total_gs,
       fn_aplicado_comprobante(c.id_comprobante) as aplicado,
       fn_saldo_comprobante(c.id_comprobante) as saldo
from comprobante c
where c.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G')
  and c.estado <> 'ANULADO' and c.numero like 'G-%'
order by c.numero;

select fn_saldo_a_favor(k.id_conexion) as saldo_a_favor
from conexion k
where k.codigo = 'CON-G1' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');

-- 9. ORA-00001: la misma aplicacion dos veces
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 1000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero = 'G-0001' and u.nombre_usuario = 'proceso_sistema';

-- 10. ORA-20037: modificar una aplicacion
update pago_aplicacion set monto_aplicado_gs = 1
 where id_pago = (select id_pago from pago where referencia_externa = 'REC-G-1');

-- 11. ORA-20038: modificar el monto de un pago confirmado
update pago set monto_gs = 1 where referencia_externa = 'REC-G-1';

-- 12. ORA-20036: anular un pago con aplicaciones vigentes
update pago
   set estado = 'ANULADO', motivo_anulacion = 'Prueba', fecha_anulacion = systimestamp,
       id_usuario_anulacion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where referencia_externa = 'REC-G-1';

rollback;

-- Siguiente comprobante: el saldo a favor de 10.000 se aplica solo (esto sí debe funcionar)
insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, 'G-0005', 'MENSUAL',
       date '2026-11-01', 0, 20000, timestamp '2026-12-01 00:00:00', date '2026-12-10'
from conexion k join tarifa t on t.id_empresa = k.id_empresa cross join usuario u
where k.codigo = 'CON-G1' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G')
  and u.nombre_usuario = 'proceso_sistema';

insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, origen, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 10000, 'SALDO_FAVOR', u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-1' and c.numero = 'G-0005' and u.nombre_usuario = 'proceso_sistema';
commit;

select fn_saldo_a_favor(k.id_conexion) as saldo_a_favor,
       (select fn_saldo_comprobante(c.id_comprobante) from comprobante c where c.numero = 'G-0005') as saldo_g0005
from conexion k
where k.codigo = 'CON-G1' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');

-- 13. ORA-20017: reactivar con el comprobante G-0005 todavia con saldo
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'REACTIVACION', 'EJECUTADO', 0,
       systimestamp, 'MANUAL'
from comprobante c where c.numero = 'G-0005';

-- Pagar el resto, marcar pagado y reactivar (esto sí debe funcionar)
insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa,
                  estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 10000, 'EFECTIVO', 'REC-G-2', 'CONFIRMADO', systimestamp
from conexion k, usuario u
where k.codigo = 'CON-G1' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G')
  and u.nombre_usuario = 'proceso_sistema';

insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 10000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-G-2' and c.numero = 'G-0005' and u.nombre_usuario = 'proceso_sistema';

update comprobante set estado = 'PAGADO' where numero = 'G-0005';

insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'REACTIVACION', 'EJECUTADO', 0,
       systimestamp, 'MANUAL'
from comprobante c where c.numero = 'G-0005';
commit;

-- 14. ORA-20036: anular REC-G-2 sin revertir antes su aplicacion
update pago
   set estado = 'ANULADO', motivo_anulacion = 'Prueba', fecha_anulacion = systimestamp,
       id_usuario_anulacion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where referencia_externa = 'REC-G-2';

rollback;

-- Reversar el pago REC-G-2: revertir la aplicacion, anular el pago y reabrir el comprobante (esto sí debe funcionar)
update pago_aplicacion
   set estado = 'REVERTIDA', fecha_reversion = systimestamp, motivo_reversion = 'Pago reversado en la prueba',
       id_usuario_reversion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where id_pago = (select id_pago from pago where referencia_externa = 'REC-G-2');

update pago
   set estado = 'ANULADO', motivo_anulacion = 'Pago reversado en la prueba', fecha_anulacion = systimestamp,
       id_usuario_anulacion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where referencia_externa = 'REC-G-2';

update comprobante set estado = 'EMITIDO' where numero = 'G-0005';
commit;

select c.numero, c.estado, c.monto_total_gs,
       fn_aplicado_comprobante(c.id_comprobante) as aplicado,
       fn_saldo_comprobante(c.id_comprobante) as saldo
from comprobante c
where c.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G')
  and c.estado <> 'ANULADO' and c.numero like 'G-%'
order by c.numero;

select p.referencia_externa, p.estado as pago, p.monto_gs, c.numero as comprobante,
       a.monto_aplicado_gs, a.origen, a.estado as aplicacion
from pago p
left join pago_aplicacion a on a.id_pago = p.id_pago
left join comprobante c on c.id_comprobante = a.id_comprobante
where p.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G')
order by p.referencia_externa, c.numero;

delete from evento_servicio where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');
commit;
delete from pago_aplicacion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');
commit;
delete from pago where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');
commit;
delete from comprobante where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');
commit;
delete from tarifa where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');
commit;
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');
commit;
delete from persona where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba G');
commit;
delete from empresa where nombre = 'Empresa Prueba G';
commit;

select (select count(*) from pago) pagos, (select count(*) from pago_aplicacion) aplicaciones,
       (select count(*) from comprobante) comprobantes, (select count(*) from evento_servicio) eventos,
       (select count(*) from pago_conciliacion) conciliaciones,
       (select count(*) from empresa) empresas, (select count(*) from permiso) permisos
from dual;
