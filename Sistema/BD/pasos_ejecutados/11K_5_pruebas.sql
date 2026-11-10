select 'antes' as momento,
       (select count(*) from intimacion) intimaciones, (select count(*) from feriado) feriados,
       (select count(*) from evento_servicio) eventos, (select count(*) from comprobante) comprobantes,
       (select count(*) from conexion) conexiones, (select count(*) from empresa) empresas,
       (select count(*) from permiso) permisos
from dual;

select extract(year from fecha) as anio, count(*) as feriados,
       sum(case when confirmado = 'N' then 1 else 0 end) as provisorios
from feriado group by extract(year from fecha) order by 1;

select fn_fecha_limite(date '2026-11-02', 5, 'HABILES') as lunes_2_nov,
       fn_fecha_limite(date '2026-12-04', 5, 'HABILES') as salta_el_8_dic,
       fn_fecha_limite(date '2026-12-23', 5, 'HABILES') as hasta_31_dic,
       fn_fecha_limite(date '2026-12-23', 6, 'HABILES') as cruza_a_2027
from dual;

-- 1. ORA-20062: el calendario de 2030 no esta cargado, el sistema no calcula plazos
select fn_fecha_limite(date '2030-01-04', 5, 'HABILES') as sin_calendario from dual;

insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba K', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into persona (id_empresa, nombre, apellido, cedula)
select id_empresa, 'Persona', 'Prueba', '5432109' from empresa where nombre = 'Empresa Prueba K';

insert into conexion (id_empresa, id_persona, codigo, direccion)
select p.id_empresa, p.id_persona, c.codigo, 'Domicilio de prueba'
from persona p,
     (select 'CON-K1' as codigo from dual union all select 'CON-K2' from dual) c
where p.cedula = '5432109';

insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde)
select e.id_empresa, u.id_usuario, 15, trunc(sysdate)
from empresa e, usuario u where e.nombre = 'Empresa Prueba K' and u.nombre_usuario = 'proceso_sistema';
commit;

insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo,
                         consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
select k.id_empresa, k.id_conexion, k.id_persona, t.id_tarifa, u.id_usuario, v.numero, 'MENSUAL', date '2026-03-01',
       0, v.monto, date '2026-04-01', date '2026-04-10'
from conexion k
join (select 'K-0001' as numero, 50000 as monto, 'CON-K1' as conexion from dual
      union all select 'K2-0001', 20000, 'CON-K2' from dual) v on v.conexion = k.codigo
join tarifa t on t.id_empresa = k.id_empresa
cross join usuario u
where k.id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K')
  and u.nombre_usuario = 'proceso_sistema';
commit;

-- 2. ORA-02290: el plazo de una intimacion solo puede contarse en dias habiles
insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, plazo_tipo, fecha_emision)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-X', 50000, 15, 'CORRIDOS', trunc(sysdate)
from conexion k, usuario u where k.codigo = 'CON-K1' and u.nombre_usuario = 'proceso_sistema';

rollback;

-- K1: telegrama emitido hace 40 dias y notificado hace 30; K2: notificado en una fecha de 2030
insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, fecha_emision)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-0001', 50000, 15, trunc(sysdate) - 40
from conexion k, usuario u where k.codigo = 'CON-K1' and u.nombre_usuario = 'proceso_sistema';

insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                        plazo_dias, fecha_emision)
select k.id_empresa, k.id_conexion, u.id_usuario, 'TELEGRAMA', 'TEL-K-0002', 20000, 15, trunc(sysdate)
from conexion k, usuario u where k.codigo = 'CON-K2' and u.nombre_usuario = 'proceso_sistema';

update intimacion set estado = 'NOTIFICADA', fecha_notificacion = trunc(sysdate) - 30
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-K1');

update intimacion set estado = 'NOTIFICADA', fecha_notificacion = date '2030-01-02'
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-K2');
commit;

-- 3. ORA-20061: cortar a K1 mientras rige una prorroga de 5 dias
update intimacion set fecha_prorroga = trunc(sysdate) + 5
 where id_conexion = (select id_conexion from conexion where codigo = 'CON-K1');

insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_programada, fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 'EJECUTADO', 93,
       systimestamp, systimestamp, 'MANUAL'
from comprobante c where c.numero = 'K-0001';

rollback;

-- 4. ORA-20062: cortar a K2 cuando el plazo cae en un ano sin calendario cargado
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_programada, fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 'EJECUTADO', 93,
       systimestamp, systimestamp, 'MANUAL'
from comprobante c where c.numero = 'K2-0001';

-- Cortar a K1: su telegrama se notifico hace 30 dias y el plazo ya vencio (esto sí debe funcionar)
insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora,
                             fecha_programada, fecha_ejecucion, medio)
select c.id_empresa, c.id_conexion, c.id_comprobante, c.id_usuario, 'CORTE', 'EJECUTADO', 93,
       systimestamp, systimestamp, 'MANUAL'
from comprobante c where c.numero = 'K-0001';
commit;

-- 5. ORA-02290: fecha de aviso al ERSSAN sin el numero de constancia
update evento_servicio set fecha_notif_erssan = trunc(sysdate)
 where id_comprobante = (select id_comprobante from comprobante where numero = 'K-0001') and tipo = 'CORTE';

rollback;

-- Avisar el corte al ERSSAN con su constancia (esto sí debe funcionar)
update evento_servicio set fecha_notif_erssan = trunc(sysdate), constancia_erssan = 'NOTA-ERSSAN-K-1'
 where id_comprobante = (select id_comprobante from comprobante where numero = 'K-0001') and tipo = 'CORTE';
commit;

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
delete from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K');
commit;
delete from persona where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba K');
commit;
delete from empresa where nombre = 'Empresa Prueba K';
commit;

select 'despues' as momento,
       (select count(*) from intimacion) intimaciones, (select count(*) from feriado) feriados,
       (select count(*) from evento_servicio) eventos, (select count(*) from comprobante) comprobantes,
       (select count(*) from conexion) conexiones, (select count(*) from empresa) empresas,
       (select count(*) from permiso) permisos
from dual;
