select 'antes' as momento,
       (select count(*) from auditoria_aplicativo) auditoria_app, (select count(*) from empresa) empresas,
       (select count(*) from usuario) usuarios, (select count(*) from persona) personas,
       (select count(*) from pago) pagos, (select count(*) from feriado) feriados,
       (select count(*) from permiso) permisos
from dual;

-- Datos de apoyo: cada alta genera su fila de auditoria
insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba M', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '3210987' from empresa where nombre = 'Empresa Prueba M';

insert into usuario (id_empresa, id_persona, nombre_usuario, clave_hash)
select p.id_empresa, p.id_persona, 'usr_prueba_m', 'HASH_DE_PRUEBA' from persona p where p.cedula = '3210987';

insert into conexion (id_empresa, id_persona, codigo, direccion)
select p.id_empresa, p.id_persona, 'CON-M1', 'Domicilio de prueba' from persona p where p.cedula = '3210987';
commit;

select a.entidad, a.accion, a.detalle, u.nombre_usuario as actor
from auditoria_aplicativo a join usuario u on u.id_usuario = a.id_usuario
where a.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M')
order by a.id_auditoria;

-- A. Un cambio hecho sin sesion de la aplicacion: lo atribuye al usuario del sistema
update persona set telefono = '0981123456' where cedula = '3210987';
commit;

-- B. El mismo tipo de cambio hecho por un usuario de la aplicacion (la aplicacion informa su nombre)
begin
  dbms_session.set_identifier('usr_prueba_m:101');
end;
/
update persona set direccion = 'Calle Prueba 123' where cedula = '3210987';
commit;
begin
  dbms_session.clear_identifier;
end;
/

-- C. Cambio de clave, de correo y del ultimo acceso: la clave no se muestra y el ultimo acceso no se audita
update usuario set clave_hash = 'OTRO_HASH_DE_PRUEBA', email = 'prueba.m@example.invalid', ultimo_acceso = sysdate
 where nombre_usuario = 'usr_prueba_m';
commit;

-- D. Un pago en efectivo y su anulacion con motivo
insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa, estado, fecha_confirmacion)
select k.id_empresa, k.id_conexion, u.id_usuario, 20000, 'EFECTIVO', 'AUD-M-1', 'CONFIRMADO', systimestamp
from conexion k, usuario u where k.codigo = 'CON-M1' and u.nombre_usuario = 'proceso_sistema';

update pago set estado = 'ANULADO', motivo_anulacion = 'Anulacion de prueba',
       id_usuario_anulacion = (select id_usuario from usuario where nombre_usuario = 'proceso_sistema'),
       fecha_anulacion = systimestamp
 where referencia_externa = 'AUD-M-1';
commit;

-- E. Un dato de la plataforma (un feriado): queda a nombre de la empresa del sistema
insert into feriado (fecha, descripcion, id_usuario, fuente)
select date '2028-12-25', 'Navidad (prueba)', u.id_usuario, 'Prueba'
from usuario u where u.nombre_usuario = 'proceso_sistema';
commit;

select a.entidad, a.accion, a.detalle as columna, a.valor_anterior, a.valor_nuevo, a.motivo, u.nombre_usuario as actor
from auditoria_aplicativo a join usuario u on u.id_usuario = a.id_usuario
where a.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M')
  and a.accion = 'UPDATE'
order by a.id_auditoria;

select e.nombre as empresa, a.entidad, a.accion, a.id_registro
from auditoria_aplicativo a join empresa e on e.id_empresa = a.id_empresa
where a.entidad = 'FERIADO' and a.id_registro like '2028-12-25%';

select count(*) as filas_con_la_clave_real
from auditoria_aplicativo
where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M')
  and (valor_anterior like '%HASH_DE_PRUEBA%' or valor_nuevo like '%HASH_DE_PRUEBA%');

select entidad, accion, count(*) as filas
from auditoria_aplicativo
where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M')
group by entidad, accion order by entidad, accion;

-- 1. ORA-20010: modificar un registro de la auditoria
update auditoria_aplicativo set motivo = 'Intento de modificar'
 where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M');

-- 2. ORA-20010: borrar un registro de la auditoria
delete from auditoria_aplicativo
 where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M');

rollback;

-- Limpieza: la auditoria de prueba referencia a la empresa y al usuario de prueba, y no se puede borrar
-- mientras su trigger este habilitado. Se lo deshabilita solo durante la limpieza.
alter trigger trg_audapp_inmutable disable;

delete from feriado where fecha = date '2028-12-25';
delete from pago where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M');
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M');
commit;

delete from auditoria_aplicativo
 where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M')
    or (entidad = 'FERIADO' and id_registro like '2028-12-25%');
commit;

delete from usuario where nombre_usuario = 'usr_prueba_m';
delete from persona where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M');
commit;

delete from auditoria_aplicativo
 where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba M');
commit;

alter trigger trg_audapp_inmutable enable;

delete from empresa where nombre = 'Empresa Prueba M';
commit;

select 'despues' as momento,
       (select count(*) from auditoria_aplicativo) auditoria_app, (select count(*) from empresa) empresas,
       (select count(*) from usuario) usuarios, (select count(*) from persona) personas,
       (select count(*) from pago) pagos, (select count(*) from feriado) feriados,
       (select count(*) from permiso) permisos
from dual;

select trigger_name, status from user_triggers where trigger_name = 'TRG_AUDAPP_INMUTABLE';
