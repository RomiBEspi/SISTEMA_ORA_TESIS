select 'antes' as momento,
       (select count(*) from proveedor_pago) proveedores, (select count(*) from config_pago_empresa) configs,
       (select count(*) from pedido_pago) pedidos, (select count(*) from evento_pago) eventos,
       (select count(*) from pago) pagos, (select count(*) from conexion) conexiones,
       (select count(*) from empresa) empresas, (select count(*) from permiso) permisos
from dual;

select codigo, nombre, estado from proveedor_pago order by codigo;

insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba L', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '4321098' from empresa where nombre = 'Empresa Prueba L';

insert into conexion (id_empresa, id_persona, codigo, direccion)
select p.id_empresa, p.id_persona, c.codigo, 'Domicilio de prueba'
from persona p,
     (select 'CON-L1' as codigo from dual union all select 'CON-L2' from dual) c
where p.cedula = '4321098';
commit;

-- 1. ORA-20063: el simulador no puede configurarse en produccion
insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada, url_base, id_usuario)
select e.id_empresa, p.id_proveedor, 'PRODUCCION', '0123456789abcdef0123456789ABCDEF',
       utl_raw.cast_to_raw('cifrado-de-prueba'), 'https://ejemplo.invalid', u.id_usuario
from empresa e, proveedor_pago p, usuario u
where e.nombre = 'Empresa Prueba L' and p.codigo = 'SIMULADOR' and u.nombre_usuario = 'proceso_sistema';

-- 2. ORA-02290: una configuracion activa sin clave publica
insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, url_base, id_usuario)
select e.id_empresa, p.id_proveedor, 'PRUEBA', 'https://ejemplo.invalid', u.id_usuario
from empresa e, proveedor_pago p, usuario u
where e.nombre = 'Empresa Prueba L' and p.codigo = 'SIMULADOR' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Configuracion del simulador en pruebas, como principal (esto sí debe funcionar)
insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada,
                                 url_base, es_principal, id_usuario)
select e.id_empresa, p.id_proveedor, 'PRUEBA', '0123456789abcdef0123456789ABCDEF',
       utl_raw.cast_to_raw('cifrado-de-prueba'), 'https://ejemplo.invalid/vpos', 'S', u.id_usuario
from empresa e, proveedor_pago p, usuario u
where e.nombre = 'Empresa Prueba L' and p.codigo = 'SIMULADOR' and u.nombre_usuario = 'proceso_sistema';
commit;

-- 3. ORA-00001: una segunda configuracion principal para la misma prestadora
insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada,
                                 url_base, es_principal, id_usuario)
select e.id_empresa, p.id_proveedor, 'PRUEBA', 'ABCDEF0123456789abcdef0123456789',
       utl_raw.cast_to_raw('cifrado-de-prueba'), 'https://ejemplo.invalid/bancard', 'S', u.id_usuario
from empresa e, proveedor_pago p, usuario u
where e.nombre = 'Empresa Prueba L' and p.codigo = 'BANCARD_VPOS' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Configuracion de Bancard en pruebas, no principal, y luego desactivada (esto sí debe funcionar)
insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada,
                                 url_base, id_usuario)
select e.id_empresa, p.id_proveedor, 'PRUEBA', 'ABCDEF0123456789abcdef0123456789',
       utl_raw.cast_to_raw('cifrado-de-prueba'), 'https://ejemplo.invalid/bancard', u.id_usuario
from empresa e, proveedor_pago p, usuario u
where e.nombre = 'Empresa Prueba L' and p.codigo = 'BANCARD_VPOS' and u.nombre_usuario = 'proceso_sistema';

update config_pago_empresa set estado = 'INACTIVA'
 where id_proveedor = (select id_proveedor from proveedor_pago where codigo = 'BANCARD_VPOS')
   and id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba L');
commit;

-- 4. ORA-20064: pedido con una configuracion inactiva
insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, descripcion)
select k.id_empresa, k.id_conexion, c.id_config, u.id_usuario, 20000, 'Pago de prueba'
from conexion k
join config_pago_empresa c on c.id_empresa = k.id_empresa and c.estado = 'INACTIVA'
cross join usuario u where k.codigo = 'CON-L1' and u.nombre_usuario = 'proceso_sistema';

-- 5. ORA-20066: un pedido que nace ya aprobado
insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, estado)
select k.id_empresa, k.id_conexion, c.id_config, u.id_usuario, 20000, 'APROBADO'
from conexion k
join config_pago_empresa c on c.id_empresa = k.id_empresa and c.estado = 'ACTIVA'
cross join usuario u where k.codigo = 'CON-L1' and u.nombre_usuario = 'proceso_sistema';

-- 6. ORA-02290: un pedido por monto cero
insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs)
select k.id_empresa, k.id_conexion, c.id_config, u.id_usuario, 0
from conexion k
join config_pago_empresa c on c.id_empresa = k.id_empresa and c.estado = 'ACTIVA'
cross join usuario u where k.codigo = 'CON-L1' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Pedido de 20.000 Gs para CON-L1 con la configuracion activa (esto sí debe funcionar)
insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, descripcion)
select k.id_empresa, k.id_conexion, c.id_config, u.id_usuario, 20000, 'Pago de prueba'
from conexion k
join config_pago_empresa c on c.id_empresa = k.id_empresa and c.estado = 'ACTIVA'
cross join usuario u where k.codigo = 'CON-L1' and u.nombre_usuario = 'proceso_sistema';
commit;

select p.estado, p.monto_gs, case when p.fecha_limite is not null then 'S' else 'N' end as tiene_fecha_limite,
       round(extract(minute from (p.fecha_limite - p.fecha_creacion))) as minutos_de_espera
from pedido_pago p;

-- 7. ORA-00001: un segundo pedido abierto para la misma conexion
insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs)
select k.id_empresa, k.id_conexion, c.id_config, u.id_usuario, 5000
from conexion k
join config_pago_empresa c on c.id_empresa = k.id_empresa and c.estado = 'ACTIVA'
cross join usuario u where k.codigo = 'CON-L1' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- El proveedor devuelve el identificador del proceso (esto sí debe funcionar)
update pedido_pago set estado = 'EN_PROCESO', id_externo = 'PROC-L-0001'
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');
commit;

-- 8. ORA-20066: volver de en proceso a creado
update pedido_pago set estado = 'CREADO'
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');

-- 9. ORA-20066: cambiar el monto de un pedido existente
update pedido_pago set monto_gs = 25000
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');

rollback;

-- Tres pagos por pasarela: uno pendiente, uno confirmado por otro monto y uno confirmado por 20.000 Gs
insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa, estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, v.monto, 'PASARELA', v.referencia, v.situacion,
       case when v.situacion = 'CONFIRMADO' then systimestamp end
from conexion k cross join usuario u
cross join (select 20000 as monto, 'SIM-L-1' as referencia, 'PENDIENTE' as situacion from dual
            union all select 15000, 'SIM-L-2', 'CONFIRMADO' from dual
            union all select 20000, 'SIM-L-3', 'CONFIRMADO' from dual) v
where k.codigo = 'CON-L1' and u.nombre_usuario = 'proceso_sistema';
commit;

-- 10. ORA-20067: aprobar el pedido con un pago que sigue pendiente
update pedido_pago
   set estado = 'APROBADO', codigo_respuesta = '00', fecha_respuesta = systimestamp,
       id_pago = (select id_pago from pago where referencia_externa = 'SIM-L-1')
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');

-- 11. ORA-20067: aprobar el pedido con un pago por otro monto
update pedido_pago
   set estado = 'APROBADO', codigo_respuesta = '00', fecha_respuesta = systimestamp,
       id_pago = (select id_pago from pago where referencia_externa = 'SIM-L-2')
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');

-- 12. ORA-20067: aprobar el pedido sin ningun pago
update pedido_pago
   set estado = 'APROBADO', codigo_respuesta = '00', fecha_respuesta = systimestamp
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');

rollback;

-- Aprobar el pedido con el pago confirmado por 20.000 Gs (esto sí debe funcionar)
update pedido_pago
   set estado = 'APROBADO', codigo_respuesta = '00', descripcion_respuesta = 'Transaccion aprobada.',
       codigo_autorizacion = '123456', numero_ticket = '123456789123456', fecha_respuesta = systimestamp,
       id_pago = (select id_pago from pago where referencia_externa = 'SIM-L-3')
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');
commit;

-- 13. ORA-20066: pasar un pedido aprobado a rechazado
update pedido_pago set estado = 'RECHAZADO'
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');

-- 14. ORA-20067: revertir el pedido mientras su pago sigue confirmado
update pedido_pago set estado = 'REVERTIDO', motivo_cierre = 'Prueba'
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');

rollback;

-- Anular el pago y recien entonces revertir el pedido (esto sí debe funcionar)
update pago set estado = 'ANULADO', motivo_anulacion = 'Reversa del pedido de prueba',
       id_usuario_anulacion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema'),
       fecha_anulacion = systimestamp
 where referencia_externa = 'SIM-L-3';

update pedido_pago set estado = 'REVERTIDO', motivo_cierre = 'Reversa solicitada al proveedor'
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-L1');
commit;

-- La traza: un mensaje saliente y la confirmacion entrante (esto sí debe funcionar)
insert into evento_pago (id_empresa, id_pedido, id_config, direccion, operacion, http_status, cuerpo, respuesta, resultado)
select p.id_empresa, p.id_pedido, p.id_config, 'SALIENTE', 'single_buy', 200,
       '{"public_key":"0123456789abcdef0123456789ABCDEF","operation":{"shop_process_id":' || p.id_pedido || ',"amount":"20000.00","currency":"PYG"}}',
       '{"status":"success","process_id":"PROC-L-0001"}', 'OK'
from pedido_pago p;

insert into evento_pago (id_empresa, id_pedido, id_config, direccion, operacion, http_status, token_valido, cuerpo, respuesta, resultado)
select p.id_empresa, p.id_pedido, p.id_config, 'ENTRANTE', 'confirmacion', 200, 'S',
       '{"operation":{"shop_process_id":"' || p.id_pedido || '","response":"S","response_code":"00"}}',
       '{"status":"success"}', 'OK'
from pedido_pago p;
commit;

-- 15. ORA-20065: modificar un mensaje de la traza
update evento_pago set resultado = 'ERROR';

-- 16. ORA-20065: borrar un mensaje de la traza
delete from evento_pago;

-- 17. ORA-02290: un mensaje con una direccion inexistente
insert into evento_pago (id_empresa, direccion, operacion)
select id_empresa, 'LATERAL', 'prueba' from empresa where nombre = 'Empresa Prueba L';

rollback;

select p.estado, p.monto_gs, p.codigo_respuesta, p.id_externo,
       (select count(*) from evento_pago e where e.id_pedido = p.id_pedido) as mensajes_en_la_traza
from pedido_pago p;

alter trigger trg_evpago_inmutable disable;
delete from evento_pago where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba L');
commit;
alter trigger trg_evpago_inmutable enable;
delete from pedido_pago where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba L');
commit;
delete from pago where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba L');
commit;
delete from config_pago_empresa where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba L');
commit;
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba L');
commit;
delete from persona where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba L');
commit;
delete from empresa where nombre = 'Empresa Prueba L';
commit;

select 'despues' as momento,
       (select count(*) from proveedor_pago) proveedores, (select count(*) from config_pago_empresa) configs,
       (select count(*) from pedido_pago) pedidos, (select count(*) from evento_pago) eventos,
       (select count(*) from pago) pagos, (select count(*) from conexion) conexiones,
       (select count(*) from empresa) empresas, (select count(*) from permiso) permisos
from dual;

select trigger_name, status from user_triggers where trigger_name = 'TRG_EVPAGO_INMUTABLE';
