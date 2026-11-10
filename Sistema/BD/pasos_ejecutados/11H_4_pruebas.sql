-- =====================================================================
-- AGUATERA - Paso 11H: tarifa, tasa retributiva y limites legales
-- Consumo base de la tarifa (15 m3 para permisionarios); tasa retributiva por tramos de
-- conexiones (art. 22 de la Ley 1614 y art. 30 del Decreto 18880); limites de plazos segun la ley.
-- Orden: 11H_1 (limites y columnas), 11H_2 (tabla de tasa), 11H_3 (funcion y triggers),
--        11H_4 (pruebas y limpieza), 11H_5 (carga de la tasa del 2 % para mas de 200 conexiones).
-- RF propuestos: RF-41 (consumo base), RF-42 (tasa retributiva), RF-43 (tasa discriminada en el comprobante).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

-- Las pruebas marcadas ORA-xxxxx deben FALLAR con ese codigo; las demas deben funcionar.

insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba H', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '7654321' from empresa where nombre = 'Empresa Prueba H';

insert into usuario (id_empresa, id_persona, nombre_usuario, clave_hash)
select p.id_empresa, p.id_persona, 'usr_prueba_h', 'HASH_DE_PRUEBA' from persona p where p.cedula = '7654321';

insert into conexion (id_empresa, id_persona, codigo, direccion, estado)
select p.id_empresa, p.id_persona, 'CON-H' || lpad(n.nro, 3, '0'), 'Domicilio de prueba', 'ACTIVA'
from persona p cross join (select level as nro from dual connect by level <= 201) n
where p.cedula = '7654321';

insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde)
select e.id_empresa, u.id_usuario, 15, trunc(sysdate)
from empresa e, usuario u where e.nombre = 'Empresa Prueba H' and u.nombre_usuario = 'proceso_sistema';
commit;

select codigo, valor_defecto, valor_minimo, valor_maximo from parametro
where codigo in ('DIAS_VENCIMIENTO', 'DIAS_MORA_CORTE', 'DIAS_GRACIA_CORTE') order by codigo;

select codigo, sujeto_tasa from tipo_cargo order by codigo;

select e.nombre, t.consumo_base_m3 from tarifa t join empresa e on e.id_empresa = t.id_empresa order by e.nombre;

-- 1. ORA-20008: gracia de 10 dias (la ley exige 15)
insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario)
select e.id_empresa, p.id_parametro, 10, u.id_usuario
from empresa e, parametro p, usuario u
where e.nombre = 'Empresa Prueba H' and p.codigo = 'DIAS_GRACIA_CORTE' and u.nombre_usuario = 'usr_prueba_h';

-- 2. ORA-20008: corte a los 60 dias de mora (la ley exige mas de tres meses)
insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario)
select e.id_empresa, p.id_parametro, 60, u.id_usuario
from empresa e, parametro p, usuario u
where e.nombre = 'Empresa Prueba H' and p.codigo = 'DIAS_MORA_CORTE' and u.nombre_usuario = 'usr_prueba_h';

-- 3. ORA-20008: vencimiento a los 5 dias (la ley exige 10)
insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario)
select e.id_empresa, p.id_parametro, 5, u.id_usuario
from empresa e, parametro p, usuario u
where e.nombre = 'Empresa Prueba H' and p.codigo = 'DIAS_VENCIMIENTO' and u.nombre_usuario = 'usr_prueba_h';

-- 4. ORA-01400: tarifa sin consumo base
insert into tarifa (id_empresa, id_usuario, fecha_vigencia_desde)
select e.id_empresa, u.id_usuario, trunc(sysdate) + 1
from empresa e, usuario u where e.nombre = 'Empresa Prueba H' and u.nombre_usuario = 'proceso_sistema';

-- 5. ORA-02290: consumo base negativo
insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde)
select e.id_empresa, u.id_usuario, -1, trunc(sysdate) + 1
from empresa e, usuario u where e.nombre = 'Empresa Prueba H' and u.nombre_usuario = 'proceso_sistema';

-- 6. ORA-02290: porcentaje de tasa por encima del 2 % legal
insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan, fecha_vigencia_desde, id_usuario)
select r.id_regimen, t.id_tipo_prestadora, 200, 2.5, 'RES-PRUEBA-1', date '2026-01-01', u.id_usuario
from regimen_prestacion r, tipo_prestadora t, usuario u
where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS' and u.nombre_usuario = 'proceso_sistema';

-- 7. ORA-20039: tasa cargada por una prestadora
insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan, fecha_vigencia_desde, id_usuario)
select r.id_regimen, t.id_tipo_prestadora, 200, 1.5, 'RES-PRUEBA-1', date '2026-01-01', u.id_usuario
from regimen_prestacion r, tipo_prestadora t, usuario u
where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS' and u.nombre_usuario = 'usr_prueba_h';

-- 8. ORA-02290: umbral de conexiones negativo
insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan, fecha_vigencia_desde, id_usuario)
select r.id_regimen, t.id_tipo_prestadora, -1, 1.5, 'RES-PRUEBA-1', date '2026-01-01', u.id_usuario
from regimen_prestacion r, tipo_prestadora t, usuario u
where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS' and u.nombre_usuario = 'proceso_sistema';

-- 9. ORA-02290: vigencia hasta anterior a la vigencia desde
insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan,
                              fecha_vigencia_desde, fecha_vigencia_hasta, id_usuario)
select r.id_regimen, t.id_tipo_prestadora, 200, 1.5, 'RES-PRUEBA-1', date '2026-01-01', date '2025-12-31', u.id_usuario
from regimen_prestacion r, tipo_prestadora t, usuario u
where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- La plataforma carga el 1,5 % para prestadoras con mas de 200 conexiones (esto sí debe funcionar)
insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan, fecha_vigencia_desde, id_usuario)
select r.id_regimen, t.id_tipo_prestadora, 200, 1.5, 'RES-PRUEBA-1', date '2026-01-01', u.id_usuario
from regimen_prestacion r, tipo_prestadora t, usuario u
where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS' and u.nombre_usuario = 'proceso_sistema';
commit;

-- 10. ORA-00001: otra tasa vigente para la misma combinacion y el mismo umbral
insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan, fecha_vigencia_desde, id_usuario)
select r.id_regimen, t.id_tipo_prestadora, 200, 1.0, 'RES-PRUEBA-2', date '2026-06-01', u.id_usuario
from regimen_prestacion r, tipo_prestadora t, usuario u
where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS' and u.nombre_usuario = 'proceso_sistema';

-- 11. ORA-20040: modificar el porcentaje de una tasa cargada
update tasa_retributiva set porcentaje = 1 where resolucion_erssan = 'RES-PRUEBA-1';

rollback;

-- Con 201 conexiones activas la tasa aplica; con 200 no (la norma habla de "mayor a 200")
select fn_tasa_retributiva((select id_empresa from empresa where nombre = 'Empresa Prueba H'), date '2026-06-01') as con_201,
       fn_tasa_retributiva((select id_empresa from empresa where nombre = 'Pytyvora'), date '2026-06-01') as pytyvora_sin_conexiones
from dual;

update conexion set estado = 'INACTIVA' where codigo = 'CON-H201';
commit;

select fn_tasa_retributiva((select id_empresa from empresa where nombre = 'Empresa Prueba H'), date '2026-06-01') as con_200
from dual;

update conexion set estado = 'ACTIVA' where codigo = 'CON-H201';
commit;

-- Reemplazar la tasa desde 2027 (esto sí debe funcionar)
update tasa_retributiva set estado = 'REEMPLAZADA', fecha_vigencia_hasta = date '2026-12-31'
 where resolucion_erssan = 'RES-PRUEBA-1';

insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan, fecha_vigencia_desde, id_usuario)
select r.id_regimen, t.id_tipo_prestadora, 200, 2.0, 'RES-PRUEBA-2', date '2027-01-01', u.id_usuario
from regimen_prestacion r, tipo_prestadora t, usuario u
where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS' and u.nombre_usuario = 'proceso_sistema';
commit;

select fn_tasa_retributiva((select id_empresa from empresa where nombre = 'Empresa Prueba H'), date '2026-06-01') as en_2026,
       fn_tasa_retributiva((select id_empresa from empresa where nombre = 'Empresa Prueba H'), date '2027-02-01') as en_2027,
       fn_tasa_retributiva((select id_empresa from empresa where nombre = 'Empresa Prueba H'), date '2025-01-01') as antes
from dual;

-- 12. ORA-02290: tasa del comprobante por encima del 2 %
insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, tasa_retributiva_pct, tasa_retributiva_gs,
                         fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, 'H-0001', 'MENSUAL', date '2026-07-01',
       0, 20600, 3, 600, timestamp '2026-08-01 00:00:00', date '2026-08-10'
from conexion k join tarifa t on t.id_empresa = k.id_empresa cross join usuario u
where k.codigo = 'CON-H001' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H')
  and u.nombre_usuario = 'proceso_sistema';

-- 13. ORA-02290: monto de tasa sin porcentaje
insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, tasa_retributiva_pct, tasa_retributiva_gs,
                         fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, 'H-0001', 'MENSUAL', date '2026-07-01',
       0, 20400, 0, 400, timestamp '2026-08-01 00:00:00', date '2026-08-10'
from conexion k join tarifa t on t.id_empresa = k.id_empresa cross join usuario u
where k.codigo = 'CON-H001' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H')
  and u.nombre_usuario = 'proceso_sistema';

-- 14. ORA-02290: tasa mayor que el total del comprobante
insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, tasa_retributiva_pct, tasa_retributiva_gs,
                         fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, 'H-0001', 'MENSUAL', date '2026-07-01',
       0, 20400, 2, 30000, timestamp '2026-08-01 00:00:00', date '2026-08-10'
from conexion k join tarifa t on t.id_empresa = k.id_empresa cross join usuario u
where k.codigo = 'CON-H001' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H')
  and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Comprobante con tarifa de 20.000 Gs mas 2 % de tasa = 20.400 (esto sí debe funcionar)
insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, tasa_retributiva_pct, tasa_retributiva_gs,
                         fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, 'H-0001', 'MENSUAL', date '2026-07-01',
       0, 20400, 2, 400, timestamp '2026-08-01 00:00:00', date '2026-08-10'
from conexion k join tarifa t on t.id_empresa = k.id_empresa cross join usuario u
where k.codigo = 'CON-H001' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H')
  and u.nombre_usuario = 'proceso_sistema';

insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa,
                  estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, v.monto, 'EFECTIVO', v.referencia, 'CONFIRMADO', systimestamp
from conexion k cross join usuario u
cross join (select 20400 as monto, 'REC-H-1' as referencia from dual
            union all select 10200, 'REC-H-2' from dual) v
where k.codigo = 'CON-H001' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H')
  and u.nombre_usuario = 'proceso_sistema';
commit;

-- 15. ORA-02290: la parte de tasa de una aplicacion supera la aplicacion
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, monto_tasa_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 10200, 11000, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-H-1' and c.numero = 'H-0001' and u.nombre_usuario = 'proceso_sistema';

-- 16. ORA-20041: la tasa percibida (500) supera la facturada (400)
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, monto_tasa_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 10200, 500, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-H-1' and c.numero = 'H-0001' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Pago parcial: 10.200 Gs aplican 200 Gs de tasa (esto sí debe funcionar)
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, monto_tasa_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 10200, 200, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-H-1' and c.numero = 'H-0001' and u.nombre_usuario = 'proceso_sistema';
commit;

-- 17. ORA-20041: el segundo pago intenta aplicar 201 Gs de tasa (200 + 201 = 401 > 400)
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, monto_tasa_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 10200, 201, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-H-2' and c.numero = 'H-0001' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Segundo pago con los 200 Gs restantes de tasa; el comprobante queda pagado (esto sí debe funcionar)
insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, monto_tasa_gs, id_usuario)
select p.id_empresa, p.id_conexion, p.id_pago, c.id_comprobante, 10200, 200, u.id_usuario
from pago p join comprobante c on c.id_conexion = p.id_conexion cross join usuario u
where p.referencia_externa = 'REC-H-2' and c.numero = 'H-0001' and u.nombre_usuario = 'proceso_sistema';

update comprobante set estado = 'PAGADO' where numero = 'H-0001';
commit;

select c.numero, c.estado, c.monto_total_gs, c.tasa_retributiva_pct, c.tasa_retributiva_gs,
       (select sum(a.monto_tasa_gs) from pago_aplicacion a
         where a.id_comprobante = c.id_comprobante and a.estado = 'VIGENTE') as tasa_percibida
from comprobante c where c.numero = 'H-0001';

delete from pago_aplicacion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H');
commit;
delete from pago where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H');
commit;
delete from comprobante where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H');
commit;
delete from tasa_retributiva where resolucion_erssan in ('RES-PRUEBA-1', 'RES-PRUEBA-2');
commit;
delete from tarifa where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H');
commit;
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba H');
commit;
delete from usuario where nombre_usuario = 'usr_prueba_h';
commit;
delete from persona where cedula = '7654321';
commit;
delete from empresa where nombre = 'Empresa Prueba H';
commit;

select (select count(*) from tasa_retributiva) tasas, (select count(*) from empresa) empresas,
       (select count(*) from usuario) usuarios, (select count(*) from persona) personas,
       (select count(*) from tarifa) tarifas, (select count(*) from conexion) conexiones,
       (select count(*) from comprobante) comprobantes, (select count(*) from pago) pagos,
       (select count(*) from permiso) permisos
from dual;
