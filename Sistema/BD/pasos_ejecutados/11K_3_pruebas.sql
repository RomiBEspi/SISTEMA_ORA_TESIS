select 'antes' as momento,
       (select count(*) from intimacion) intimaciones, (select count(*) from feriado) feriados,
       (select count(*) from evento_servicio) eventos, (select count(*) from comprobante) comprobantes,
       (select count(*) from conexion) conexiones, (select count(*) from usuario) usuarios,
       (select count(*) from empresa) empresas, (select count(*) from tipo_cargo) tipos_cargo,
       (select count(*) from permiso) permisos
from dual;

insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba K', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '5432109' from empresa where nombre = 'Empresa Prueba K';

insert into usuario (id_empresa, id_persona, nombre_usuario, clave_hash)
select p.id_empresa, p.id_persona, 'usr_prueba_k', 'HASH_DE_PRUEBA' from persona p where p.cedula = '5432109';

insert into conexion (id_empresa, id_persona, codigo, direccion)
select p.id_empresa, p.id_persona, c.codigo, 'Domicilio de prueba'
from persona p,
     (select 'CON-K1' as codigo from dual union all select 'CON-K2' from dual
      union all select 'CON-K3' from dual) c
where p.cedula = '5432109';

insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde)
select e.id_empresa, u.id_usuario, 15, trunc(sysdate)
from empresa e, usuario u where e.nombre = 'Empresa Prueba K' and u.nombre_usuario = 'proceso_sistema';
commit;

-- K1 y K3 tienen una deuda de marzo (muy vencida); K2 tiene una deuda de hace dos meses (poco vencida)
insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, v.numero, 'MENSUAL', v.periodo,
       0, v.monto, add_months(v.periodo, 1), add_months(v.periodo, 1) + 9
from conexion k
join (select 'K-0001' as numero, date '2026-03-01' as periodo, 50000 as monto, 'CON-K1' as conexion from dual
      union all select 'K2-0001', trunc(add_months(sysdate, -2), 'MM'), 20000, 'CON-K2' from dual
      union all select 'K3-0001', date '2026-03-01', 30000, 'CON-K3' from dual) v on v.conexion = k.codigo
join tarifa t on t.id_empresa = k.id_empresa
cross join usuario u
where k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K')
  and u.nombre_usuario = 'proceso_sistema';
commit;

select codigo, unidad, sujeto_tasa from tipo_cargo
where codigo in ('CARGO_CONEXION', 'CARGO_DESCONEXION', 'CARGO_RECONEXION') order by codigo;

-- 1. ORA-20057: un usuario de una prestadora intenta cargar un feriado
insert into feriado (fecha, descripcion, id_usuario)
select date '2026-11-05', 'Feriado de prueba', u.id_usuario from usuario u where u.nombre_usuario = 'usr_prueba_k';

rollback;

-- Cinco dias despues del lunes 2 de noviembre de 2026: corridos 7 de noviembre; habiles 9 de noviembre
select fn_fecha_limite(date '2026-11-02', 5, 'CORRIDOS') as corridos,
       fn_fecha_limite(date '2026-11-02', 5, 'HABILES') as habiles
from dual;

-- La plataforma carga un feriado el jueves 5 de noviembre (esto sí debe funcionar)
insert into feriado (fecha, descripcion, id_usuario)
select date '2026-11-05', 'Feriado de prueba', u.id_usuario from usuario u where u.nombre_usuario = 'proceso_sistema';
commit;

select fn_fecha_limite(date '2026-11-02', 5, 'HABILES') as habiles_con_feriado from dual;

-- 2. ORA-20058: plazo de 10 dias cuando la prestadora debe dar 15
insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, fecha_emision)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-X', 50000, 10, trunc(sysdate)
from conexion k, usuario u where k.codigo = 'CON-K1' and u.nombre_usuario = 'proceso_sistema';

-- 3. ORA-20059: una intimacion que nace ya notificada
insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, fecha_emision, estado, fecha_notificacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-X', 50000, 15, trunc(sysdate), 'NOTIFICADA', trunc(sysdate)
from conexion k, usuario u where k.codigo = 'CON-K1' and u.nombre_usuario = 'proceso_sistema';

-- 4. ORA-20060: intimar una deuda con solo un mes de mora
insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, fecha_emision)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-X', 20000, 15, trunc(sysdate)
from conexion k, usuario u where k.codigo = 'CON-K2' and u.nombre_usuario = 'proceso_sistema';

-- 5. ORA-02290: notificacion anterior a la emision
insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, fecha_emision, fecha_notificacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-X', 50000, 15, trunc(sysdate) - 40, trunc(sysdate) - 41
from conexion k, usuario u where k.codigo = 'CON-K1' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- Telegrama emitido hace 40 dias para la deuda de 50.000 Gs de K1 (esto sí debe funcionar)
insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, fecha_emision)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-0001', 50000, 15, trunc(sysdate) - 40
from conexion k, usuario u where k.codigo = 'CON-K1' and u.nombre_usuario = 'proceso_sistema';
commit;

-- 6. ORA-20059: pasar de emitida a regularizada sin haber sido notificada
update intimacion set estado = 'REGULARIZADA', motivo_cierre = 'Prueba'
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-K1');

-- 7. ORA-20059: cambiar el plazo de una intimacion ya emitida
update intimacion set plazo_dias = 20
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-K1');

rollback;

-- Registrar que el telegrama de K1 se notifico hace 30 dias (esto sí debe funcionar)
update intimacion set estado = 'NOTIFICADA', fecha_notificacion = trunc(sysdate) - 30
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-K1');

-- Telegrama para K3, emitido y notificado hoy (esto sí debe funcionar)
insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, fecha_emision)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-0003', 30000, 15, trunc(sysdate)
from conexion k, usuario u where k.codigo = 'CON-K3' and u.nombre_usuario = 'proceso_sistema';

update intimacion set estado = 'NOTIFICADA', fecha_notificacion = trunc(sysdate)
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-K3');
commit;

-- 8. ORA-20061: cortar a K2, que no recibio ninguna intimacion
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 'EJECUTADO', 93, systimestamp, 'MANUAL'
from comprobante c where c.numero = 'K2-0001';

-- 9. ORA-20061: cortar a K3, cuya intimacion se notifico hoy y tiene el plazo vigente
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 'EJECUTADO', 93, systimestamp, 'MANUAL'
from comprobante c where c.numero = 'K3-0001';

rollback;

-- Cortar a K1: su telegrama se notifico hace 30 dias y el plazo ya vencio (esto sí debe funcionar)
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 'EJECUTADO', 93, systimestamp, 'MANUAL'
from comprobante c where c.numero = 'K-0001';
commit;

-- 10. ORA-02290: fecha de aviso al ERSSAN sin el numero de constancia
update evento_servicio set fecha_notif_erssan = trunc(sysdate)
 where id_comprobante = (select id_comprobante from comprobante where numero = 'K-0001') and tipo = 'CORTE';

-- 11. ORA-02290: fecha de solicitud en un evento que no es una reactivacion
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, dias_mora,
                             fecha_programada, fecha_solicitud)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 93, systimestamp, systimestamp
from comprobante c where c.numero = 'K2-0001';

rollback;

-- Avisar el corte al ERSSAN con su constancia (esto sí debe funcionar)
update evento_servicio set fecha_notif_erssan = trunc(sysdate), constancia_erssan = 'NOTA-ERSSAN-K-1'
 where id_comprobante = (select id_comprobante from comprobante where numero = 'K-0001') and tipo = 'CORTE';
commit;

select k.codigo as conexion, i.estado, i.medio, i.plazo_dias, i.plazo_tipo, i.fecha_notificacion,
       fn_fecha_limite(nvl(i.fecha_recepcion, i.fecha_notificacion), i.plazo_dias, i.plazo_tipo) as plazo_vence
from intimacion i join conexion k on k.id_conexion = i.id_conexion order by k.codigo;

select c.numero, e.tipo, e.estado, e.fecha_notif_erssan, e.constancia_erssan
from evento_servicio e join comprobante c on c.id_comprobante = e.id_comprobante order by c.numero;

delete from evento_servicio where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K');
commit;
delete from intimacion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K');
commit;
delete from comprobante where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K');
commit;
delete from tarifa where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K');
commit;
delete from usuario where nombre_usuario = 'usr_prueba_k';
commit;
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K');
commit;
delete from persona where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K');
commit;
delete from feriado where fecha = date '2026-11-05';
commit;
delete from empresa where nombre = 'Empresa Prueba K';
commit;

select 'despues' as momento,
       (select count(*) from intimacion) intimaciones, (select count(*) from feriado) feriados,
       (select count(*) from evento_servicio) eventos, (select count(*) from comprobante) comprobantes,
       (select count(*) from conexion) conexiones, (select count(*) from usuario) usuarios,
       (select count(*) from empresa) empresas, (select count(*) from tipo_cargo) tipos_cargo,
       (select count(*) from permiso) permisos
from dual;
