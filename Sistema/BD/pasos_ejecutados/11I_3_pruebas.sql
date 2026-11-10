-- =====================================================================
-- AGUATERA - Paso 11I: seguimiento del nodo y ordenes de cierre y apertura
-- Estado que reporta el nodo en cada lectura; ORDEN_NODO con contador anti-repeticion asignado por la base;
-- un corte o reactivacion por nodo solo se ejecuta con la orden confirmada; vista V_NODO_SEGUIMIENTO.
-- Orden: 11I_1 (estructura y permisos), 11I_2 (triggers, vista y recompilacion), 11I_3 (pruebas y limpieza).
-- RF propuestos: RF-44 (estado del nodo), RF-45 (ordenes al nodo), RF-46 (seguimiento actual de cada nodo).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

-- Las pruebas marcadas ORA-xxxxx deben FALLAR con ese codigo; las demas deben funcionar.

select 'antes' as momento,
       (select count(*) from orden_nodo) ordenes, (select count(*) from evento_servicio) eventos,
       (select count(*) from lectura) lecturas, (select count(*) from nodo) nodos,
       (select count(*) from dispositivo) dispositivos, (select count(*) from pasarela) pasarelas,
       (select count(*) from empresa) empresas, (select count(*) from suscripcion) suscripciones,
       (select count(*) from permiso) permisos
from dual;

insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba I', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
select e.id_empresa, p.id_plan, u.id_usuario, 'Alta de prueba'
from empresa e, plan_servicio p, usuario u
where e.nombre = 'Empresa Prueba I' and p.codigo = 'ESTANDAR' and u.nombre_usuario = 'proceso_sistema';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '8765432' from empresa where nombre = 'Empresa Prueba I';

insert into conexion (id_empresa, id_persona, codigo, direccion)
select p.id_empresa, p.id_persona, 'CON-I1', 'Domicilio de prueba' from persona p where p.cedula = '8765432';

insert into pasarela (id_empresa, nombre)
select id_empresa, 'Pasarela Prueba I' from empresa where nombre = 'Empresa Prueba I';

insert into nodo (id_empresa, id_conexion, id_pasarela, codigo)
select c.id_empresa, c.id_conexion, p.id_pasarela, 'NODO-I1'
from conexion c join pasarela p on p.id_empresa = c.id_empresa
where c.codigo = 'CON-I1' and p.nombre = 'Pasarela Prueba I';

insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie)
select e.id_empresa, t.id_tipo_dispositivo, 'YF-S201', 'SN-I-CAUD'
from empresa e, tipo_dispositivo t where e.nombre = 'Empresa Prueba I' and t.codigo = 'CAUDALIMETRO';

insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde)
select e.id_empresa, u.id_usuario, 15, trunc(sysdate)
from empresa e, usuario u where e.nombre = 'Empresa Prueba I' and u.nombre_usuario = 'proceso_sistema';

insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, 'I-0001', 'MENSUAL', date '2026-07-01',
       0, 20000, timestamp '2026-08-01 00:00:00', date '2026-08-10'
from conexion k join tarifa t on t.id_empresa = k.id_empresa cross join usuario u
where k.codigo = 'CON-I1' and k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I')
  and u.nombre_usuario = 'proceso_sistema';

insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_nodo, id_usuario, tipo, dias_mora, fecha_programada)
select c.id_empresa, c.id_conexion, c.id_comprobante, n.id_nodo, c.id_usuario, 'CORTE', 93, systimestamp
from comprobante c join nodo n on n.id_conexion = c.id_conexion
where c.numero = 'I-0001' and n.codigo = 'NODO-I1';
commit;

select n.codigo, n.estado, n.ultimo_contador_orden from nodo n where n.codigo = 'NODO-I1';

-- 1. ORA-20042: orden a un nodo que todavia no esta activo
insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen)
select n.id_empresa, n.id_nodo, u.id_usuario, 'CERRAR', 'MANUAL'
from nodo n, usuario u where n.codigo = 'NODO-I1' and u.nombre_usuario = 'proceso_sistema';

rollback;

update nodo set estado = 'ACTIVO' where codigo = 'NODO-I1';
commit;

-- 2. ORA-02290: orden automatica sin evento de servicio
insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen)
select n.id_empresa, n.id_nodo, u.id_usuario, 'CERRAR', 'AUTOMATICA'
from nodo n, usuario u where n.codigo = 'NODO-I1' and u.nombre_usuario = 'proceso_sistema';

-- 3. ORA-02290: orden manual con evento de servicio
insert into orden_nodo (id_empresa, id_nodo, id_evento, id_usuario, tipo, origen)
select e.id_empresa, e.id_nodo, e.id_evento, u.id_usuario, 'CERRAR', 'MANUAL'
from evento_servicio e, usuario u
where e.tipo = 'CORTE' and e.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I')
  and u.nombre_usuario = 'proceso_sistema';

-- 4. ORA-20043: orden de apertura para un evento de corte
insert into orden_nodo (id_empresa, id_nodo, id_evento, id_usuario, tipo, origen)
select e.id_empresa, e.id_nodo, e.id_evento, u.id_usuario, 'ABRIR', 'AUTOMATICA'
from evento_servicio e, usuario u
where e.tipo = 'CORTE' and e.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I')
  and u.nombre_usuario = 'proceso_sistema';

-- 5. ORA-20044: una orden que nace ya enviada
insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen, estado, fecha_envio)
select n.id_empresa, n.id_nodo, u.id_usuario, 'CERRAR', 'MANUAL', 'ENVIADA', systimestamp
from nodo n, usuario u where n.codigo = 'NODO-I1' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Orden automatica de cierre para el evento de corte (esto sí debe funcionar)
insert into orden_nodo (id_empresa, id_nodo, id_evento, id_usuario, tipo, origen)
select e.id_empresa, e.id_nodo, e.id_evento, u.id_usuario, 'CERRAR', 'AUTOMATICA'
from evento_servicio e, usuario u
where e.tipo = 'CORTE' and e.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I')
  and u.nombre_usuario = 'proceso_sistema';
commit;

select o.contador_orden, o.tipo, o.origen, o.estado, o.intentos,
       (select n.ultimo_contador_orden from nodo n where n.id_nodo = o.id_nodo) as ultimo_contador_del_nodo
from orden_nodo o;

-- 6. ORA-00001: una segunda orden abierta para el mismo nodo
insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen)
select n.id_empresa, n.id_nodo, u.id_usuario, 'ABRIR', 'MANUAL'
from nodo n, usuario u where n.codigo = 'NODO-I1' and u.nombre_usuario = 'proceso_sistema';

-- 7. ORA-20044: confirmar una orden que nunca se envio
update orden_nodo
   set estado = 'CONFIRMADA', fecha_confirmacion = systimestamp, estado_valvula_confirmado = 'CERRADA'
 where contador_orden = 1;

-- 8. ORA-20045: cambiar el tipo de una orden
update orden_nodo set tipo = 'ABRIR' where contador_orden = 1;

rollback;

-- Enviar la orden (esto sí debe funcionar)
update orden_nodo set estado = 'ENVIADA', fecha_envio = systimestamp, intentos = 1 where contador_orden = 1;
commit;

-- 9. ORA-02290: confirmar con la valvula abierta una orden de cierre
update orden_nodo
   set estado = 'CONFIRMADA', fecha_confirmacion = systimestamp, estado_valvula_confirmado = 'ABIERTA'
 where contador_orden = 1;

-- 10. ORA-20046: ejecutar el corte sin que el nodo haya confirmado la orden
update evento_servicio set estado = 'EJECUTADO', fecha_ejecucion = systimestamp
 where tipo = 'CORTE' and id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');

rollback;

-- El nodo confirma el cierre y recien entonces se ejecuta el corte (esto sí debe funcionar)
update orden_nodo
   set estado = 'CONFIRMADA', fecha_confirmacion = systimestamp, estado_valvula_confirmado = 'CERRADA'
 where contador_orden = 1;

update evento_servicio set estado = 'EJECUTADO', fecha_ejecucion = systimestamp
 where tipo = 'CORTE' and id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;

-- 11. ORA-20044: reabrir una orden ya confirmada
update orden_nodo set estado = 'PENDIENTE' where contador_orden = 1;

rollback;

-- Orden manual de apertura: ahora que no hay ordenes abiertas, esto sí debe funcionar
insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen)
select n.id_empresa, n.id_nodo, u.id_usuario, 'ABRIR', 'MANUAL'
from nodo n, usuario u where n.codigo = 'NODO-I1' and u.nombre_usuario = 'proceso_sistema';
commit;

-- 12. ORA-02290: cerrar una orden como fallida sin indicar el motivo
update orden_nodo set estado = 'FALLIDA' where contador_orden = 2;

rollback;

update orden_nodo set estado = 'FALLIDA', motivo_falla = 'El nodo no respondio en el plazo' where contador_orden = 2;
commit;

-- 13. ORA-02290: senal de radio positiva
insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l, fecha_medicion, rssi_dbm)
select n.id_empresa, n.id_nodo, d.id_dispositivo, 1, 100, 0, systimestamp, 50
from nodo n, dispositivo d where n.codigo = 'NODO-I1' and d.numero_serie = 'SN-I-CAUD';

-- 14. ORA-02290: estado de valvula inexistente
insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l, fecha_medicion, estado_valvula)
select n.id_empresa, n.id_nodo, d.id_dispositivo, 1, 100, 0, systimestamp, 'MEDIO'
from nodo n, dispositivo d where n.codigo = 'NODO-I1' and d.numero_serie = 'SN-I-CAUD';

-- 15. ORA-02290: bateria negativa
insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l, fecha_medicion, bateria_mv)
select n.id_empresa, n.id_nodo, d.id_dispositivo, 1, 100, 0, systimestamp, -5
from nodo n, dispositivo d where n.codigo = 'NODO-I1' and d.numero_serie = 'SN-I-CAUD';

rollback;

-- Dos lecturas con el estado del nodo (esto sí debe funcionar)
insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l,
                     fecha_medicion, estado_valvula, rssi_dbm, snr_db, bateria_mv, version_firmware)
select n.id_empresa, n.id_nodo, d.id_dispositivo, 1, 100, 0, systimestamp - interval '1' hour,
       'ABIERTA', -90, 8.5, 3800, '1.0.0'
from nodo n, dispositivo d where n.codigo = 'NODO-I1' and d.numero_serie = 'SN-I-CAUD';

insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l,
                     fecha_medicion, estado_valvula, rssi_dbm, snr_db, bateria_mv, version_firmware)
select n.id_empresa, n.id_nodo, d.id_dispositivo, 2, 100, 0, systimestamp,
       'CERRADA', -95, 7.5, 3700, '1.0.1'
from nodo n, dispositivo d where n.codigo = 'NODO-I1' and d.numero_serie = 'SN-I-CAUD';
commit;

select o.contador_orden, o.tipo, o.origen, o.estado, o.intentos
from orden_nodo o order by o.contador_orden;

select codigo, estado_nodo, estado_valvula, rssi_dbm, snr_db, bateria_mv, version_firmware,
       alertas_abiertas, ultima_orden_tipo, ultima_orden_estado, minutos_sin_datos
from v_nodo_seguimiento where codigo = 'NODO-I1';

delete from orden_nodo where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from evento_servicio where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from comprobante where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from tarifa where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from lectura where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from nodo where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from dispositivo where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from pasarela where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from suscripcion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from persona where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba I');
commit;
delete from empresa where nombre = 'Empresa Prueba I';
commit;

select 'despues' as momento,
       (select count(*) from orden_nodo) ordenes, (select count(*) from evento_servicio) eventos,
       (select count(*) from lectura) lecturas, (select count(*) from nodo) nodos,
       (select count(*) from dispositivo) dispositivos, (select count(*) from pasarela) pasarelas,
       (select count(*) from empresa) empresas, (select count(*) from suscripcion) suscripciones,
       (select count(*) from permiso) permisos
from dual;
