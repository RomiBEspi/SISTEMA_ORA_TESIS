-- =====================================================================
-- AGUATERA - Paso 11F: egresos de la prestadora
-- Tablas: CATEGORIA_EGRESO, BENEFICIARIO, EGRESO, EGRESO_CUOTA, DETALLE_EGRESO.
-- Orden: 11F_1 (estructura), 11F_2 (triggers), 11F_3 (pruebas y limpieza).
-- RF propuestos: RF-35 (registrar egresos), RF-36 (cuotas y su pago), RF-37 (consulta y balance).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

-- Las pruebas marcadas ORA-xxxxx deben FALLAR con ese codigo; las demas deben funcionar.

insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba F', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '1234567' from empresa where nombre = 'Empresa Prueba F';

insert into conexion (id_empresa, id_persona, codigo, direccion)
select p.id_empresa, p.id_persona, 'CON-F1', 'Domicilio de prueba'
from persona p
where p.cedula = '1234567' and p.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F');

insert into beneficiario (id_empresa, nombre, documento, tipo)
select e.id_empresa, b.nombre, b.documento, b.tipo
from empresa e,
     (select 'ANDE' as nombre, '80000000-0' as documento, 'ENTE' as tipo from dual
      union all select 'Plomero de prueba', '1111111', 'PROFESIONAL' from dual
      union all select 'Ferreteria de prueba', '80000001-1', 'COMERCIO' from dual) b
where e.nombre = 'Empresa Prueba F';

insert into beneficiario (id_empresa, nombre, documento, tipo)
select id_empresa, 'Beneficiario de otra empresa', '999', 'OTRO' from empresa where es_sistema = 'S';
commit;

insert into egreso (id_empresa, id_categoria_egreso, id_beneficiario, id_conexion, id_usuario,
                    numero_comprobante, fecha_comprobante, descripcion, monto_total_gs, cantidad_cuotas)
select e.id_empresa, c.id_categoria_egreso, b.id_beneficiario,
       case when v.numero = 'PLOM-0002'
            then (select x.id_conexion from conexion x where x.id_empresa = e.id_empresa and x.codigo = 'CON-F1') end,
       u.id_usuario, v.numero, date '2026-10-05', v.descripcion, v.monto, v.cuotas
from empresa e, usuario u,
     (select 'ANDE-0001' as numero, 'ENERGIA_ANDE' as categoria, 'ANDE' as beneficiario,
             'Factura de energia octubre' as descripcion, 300000 as monto, 3 as cuotas from dual
      union all select 'PLOM-0001', 'MANO_OBRA', 'Plomero de prueba', 'Reparacion de canerias', 150000, 2 from dual
      union all select 'PLOM-0002', 'MANO_OBRA', 'Plomero de prueba', 'Instalacion de una conexion', 200000, 1 from dual
      union all select 'FERR-0001', 'INSUMOS_PLOMERIA', 'Ferreteria de prueba', 'Canos de 1 pulgada', 80000, 1 from dual
      union all select 'FERR-0002', 'INSUMOS_PLOMERIA', 'Ferreteria de prueba', 'Compra en 25 cuotas', 25000, 25 from dual
      union all select 'FERR-0003', 'INSUMOS_PLOMERIA', 'Ferreteria de prueba', 'Compra con detalle', 90000, 1 from dual
      union all select 'FERR-0004', 'INSUMOS_OFICINA', 'Ferreteria de prueba', 'Resmas y toner', 120000, 2 from dual) v,
     categoria_egreso c, beneficiario b
where e.nombre = 'Empresa Prueba F' and u.nombre_usuario = 'proceso_sistema'
  and c.codigo = v.categoria and b.id_empresa = e.id_empresa and b.nombre = v.beneficiario;

insert into egreso_cuota (id_empresa, id_egreso, nro_cuota, fecha_vencimiento, monto_gs)
select g.id_empresa, g.id_egreso, n.nro, add_months(date '2026-10-25', n.nro - 1), v.monto
from egreso g
join (select 'ANDE-0001' as numero, 3 as cuotas, 100000 as monto from dual
      union all select 'PLOM-0001', 1, 150000 from dual
      union all select 'PLOM-0002', 1, 200000 from dual
      union all select 'FERR-0001', 1, 70000 from dual
      union all select 'FERR-0002', 25, 1000 from dual
      union all select 'FERR-0003', 1, 90000 from dual
      union all select 'FERR-0004', 2, 60000 from dual) v on v.numero = g.numero_comprobante
join (select level as nro from dual connect by level <= 25) n on n.nro <= v.cuotas
where g.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F');

insert into detalle_egreso (id_empresa, id_egreso, descripcion, cantidad, precio_unitario_gs, subtotal_gs)
select g.id_empresa, g.id_egreso, 'Canos de 1 pulgada', 5, 10000, 50000
from egreso g where g.numero_comprobante = 'FERR-0003';
commit;

select g.numero_comprobante, g.estado, g.cantidad_cuotas,
       count(c.id_cuota) as cuotas_cargadas, nvl(sum(c.monto_gs), 0) as suma
from egreso g left join egreso_cuota c on c.id_egreso = g.id_egreso
where g.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F')
group by g.numero_comprobante, g.estado, g.cantidad_cuotas
order by g.numero_comprobante;

-- 1. ORA-20020
update egreso set estado = 'PENDIENTE' where numero_comprobante = 'PLOM-0001';

-- 2. ORA-20021
update egreso set estado = 'PENDIENTE' where numero_comprobante = 'FERR-0001';

-- 3. ORA-20022
update egreso set estado = 'PENDIENTE' where numero_comprobante = 'FERR-0002';

-- 4. ORA-20023
update egreso set estado = 'PENDIENTE' where numero_comprobante = 'FERR-0003';

-- 5. ORA-02290 (anular sin motivo)
update egreso set estado = 'ANULADO' where numero_comprobante = 'PLOM-0001';

-- 6. ORA-20027 (pagar una cuota de un egreso en borrador)
update egreso_cuota
   set estado = 'PAGADA', fecha_pago = sysdate, medio_pago = 'EFECTIVO',
       id_usuario_pago = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where id_egreso = (select id_egreso from egreso where numero_comprobante = 'PLOM-0001');

-- 7. ORA-00001 (mismo comprobante del mismo beneficiario)
insert into egreso (id_empresa, id_categoria_egreso, id_beneficiario, id_usuario, numero_comprobante,
                    fecha_comprobante, descripcion, monto_total_gs)
select g.id_empresa, g.id_categoria_egreso, g.id_beneficiario, g.id_usuario, g.numero_comprobante,
       g.fecha_comprobante, 'Repetido', 1000
from egreso g where g.numero_comprobante = 'ANDE-0001';

-- 8. ORA-02291 (beneficiario de otra empresa)
insert into egreso (id_empresa, id_categoria_egreso, id_beneficiario, id_usuario, numero_comprobante,
                    fecha_comprobante, descripcion, monto_total_gs)
select e.id_empresa, c.id_categoria_egreso, b.id_beneficiario, u.id_usuario, 'CRUZ-0001',
       date '2026-10-05', 'Cruzado', 1000
from empresa e, categoria_egreso c, beneficiario b, usuario u
where e.nombre = 'Empresa Prueba F' and c.codigo = 'OTROS'
  and b.nombre = 'Beneficiario de otra empresa' and u.nombre_usuario = 'proceso_sistema';

-- 9. ORA-02290 (cuota con monto cero)
insert into egreso_cuota (id_empresa, id_egreso, nro_cuota, fecha_vencimiento, monto_gs)
select g.id_empresa, g.id_egreso, 3, date '2026-12-25', 0
from egreso g where g.numero_comprobante = 'FERR-0004';

rollback;

-- Confirmar el egreso de la ANDE (esto sí debe funcionar)
update egreso set estado = 'PENDIENTE' where numero_comprobante = 'ANDE-0001';
commit;

-- 10. ORA-20027 (agregar una cuota despues de confirmar)
insert into egreso_cuota (id_empresa, id_egreso, nro_cuota, fecha_vencimiento, monto_gs)
select g.id_empresa, g.id_egreso, 4, date '2027-01-25', 1000
from egreso g where g.numero_comprobante = 'ANDE-0001';

-- 11. ORA-20026 (cambiar el monto despues de confirmar)
update egreso set monto_total_gs = 1 where numero_comprobante = 'ANDE-0001';

-- 12. ORA-20028 (agregar detalle despues de confirmar)
insert into detalle_egreso (id_empresa, id_egreso, descripcion, cantidad, precio_unitario_gs, subtotal_gs)
select g.id_empresa, g.id_egreso, 'Extra', 1, 1000, 1000
from egreso g where g.numero_comprobante = 'ANDE-0001';

-- 13. ORA-20024 (pasar a pagado con cuotas pendientes)
update egreso set estado = 'PAGADO' where numero_comprobante = 'ANDE-0001';

-- 14. ORA-02290 (pagar una cuota sin fecha ni medio)
update egreso_cuota set estado = 'PAGADA'
 where nro_cuota = 2 and id_egreso = (select id_egreso from egreso where numero_comprobante = 'ANDE-0001');

-- 15. ORA-20025 (anular con cuotas pendientes)
update egreso
   set estado = 'ANULADO', motivo_anulacion = 'Prueba', fecha_anulacion = systimestamp,
       id_usuario_anulacion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where numero_comprobante = 'ANDE-0001';

rollback;

-- Pagar la primera cuota de la ANDE (esto sí debe funcionar)
update egreso_cuota
   set estado = 'PAGADA', fecha_pago = date '2026-10-25', medio_pago = 'TRANSFERENCIA',
       numero_recibo = 'REC-ANDE-1',
       id_usuario_pago = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where nro_cuota = 1 and id_egreso = (select id_egreso from egreso where numero_comprobante = 'ANDE-0001');
commit;

-- 16. ORA-20030 (modificar una cuota pagada)
update egreso_cuota set monto_gs = 1
 where nro_cuota = 1 and id_egreso = (select id_egreso from egreso where numero_comprobante = 'ANDE-0001');

rollback;

-- Egreso ligado a una conexion: confirmar, pagar su cuota y marcarlo pagado (esto sí debe funcionar)
update egreso set estado = 'PENDIENTE' where numero_comprobante = 'PLOM-0002';
update egreso_cuota
   set estado = 'PAGADA', fecha_pago = date '2026-10-26', medio_pago = 'EFECTIVO',
       id_usuario_pago = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where id_egreso = (select id_egreso from egreso where numero_comprobante = 'PLOM-0002');
update egreso set estado = 'PAGADO' where numero_comprobante = 'PLOM-0002';
commit;

-- Anular un egreso pendiente: primero sus cuotas y despues el egreso (esto sí debe funcionar)
update egreso set estado = 'PENDIENTE' where numero_comprobante = 'FERR-0004';
update egreso_cuota set estado = 'ANULADA'
 where id_egreso = (select id_egreso from egreso where numero_comprobante = 'FERR-0004');
update egreso
   set estado = 'ANULADO', motivo_anulacion = 'Compra cancelada', fecha_anulacion = systimestamp,
       id_usuario_anulacion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema')
 where numero_comprobante = 'FERR-0004';
commit;

select g.numero_comprobante, g.estado as egreso, c.nro_cuota, c.fecha_vencimiento,
       c.estado as cuota, c.monto_gs,
       (select x.codigo from conexion x where x.id_conexion = g.id_conexion) as conexion
from egreso g join egreso_cuota c on c.id_egreso = g.id_egreso
where g.numero_comprobante in ('ANDE-0001','PLOM-0002','FERR-0004')
order by g.numero_comprobante, c.nro_cuota;

delete from detalle_egreso where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F');
commit;
delete from egreso_cuota where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F');
commit;
delete from egreso where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F');
commit;
delete from beneficiario
 where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F')
    or nombre = 'Beneficiario de otra empresa';
commit;
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F');
commit;
delete from persona where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba F');
commit;
delete from empresa where nombre = 'Empresa Prueba F';
commit;

select (select count(*) from egreso) egresos, (select count(*) from egreso_cuota) cuotas,
       (select count(*) from detalle_egreso) detalles, (select count(*) from beneficiario) beneficiarios,
       (select count(*) from empresa) empresas, (select count(*) from categoria_egreso) categorias,
       (select count(*) from permiso) permisos
from dual;
