-- =====================================================================
-- AGUATERA - Paso 11E-0: planes Basico y Estandar
-- El plan Premium desaparece; el dashboard es beneficio del plan Estandar.
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

update plan_servicio
   set codigo = 'ESTANDAR', nombre = 'Estandar',
       descripcion = 'Todo lo del plan Basico mas nodos, lecturas, alertas, corte automatico y dashboard basico.',
       incluye_dashboards = 'S'
 where codigo = 'MEDICION';
commit;

delete from plan_servicio where codigo = 'PREMIUM';
commit;

comment on table plan_servicio is 'Planes de servicio de la plataforma (Basico y Estandar) definidos por banderas de funciones.';

-- Verificacion: BASICO N N y ESTANDAR S S; Pytyvora (plan Basico) da N y N
select codigo, nombre, incluye_medicion, incluye_dashboards, estado from plan_servicio order by id_plan;
select fn_plan_incluye(1, 'MEDICION') as medicion, fn_plan_incluye(1, 'DASHBOARDS') as dashboards from dual;

-- Prueba 1. ORA-01400: el plan Premium ya no existe
insert into suscripcion (id_empresa, id_plan, id_usuario)
select 1, (select id_plan from plan_servicio where codigo = 'PREMIUM'), u.id_usuario
from usuario u where u.nombre_usuario = 'proceso_sistema';

rollback;

-- Una empresa de prueba en plan Estandar tiene medicion y dashboard (esto si debe funcionar)
insert into empresa (nombre, id_tipo_prestadora, id_regimen)
select 'Empresa Prueba E', t.id_tipo_prestadora, r.id_regimen
from tipo_prestadora t, regimen_prestacion r where t.codigo = 'OTROS' and r.codigo = 'PERMISIONARIO';

insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
select e.id_empresa, p.id_plan, u.id_usuario, 'Alta de prueba'
from empresa e, plan_servicio p, usuario u
where e.nombre = 'Empresa Prueba E' and p.codigo = 'ESTANDAR' and u.nombre_usuario = 'proceso_sistema';
commit;

select fn_plan_incluye(e.id_empresa, 'MEDICION') as medicion,
       fn_plan_incluye(e.id_empresa, 'DASHBOARDS') as dashboards
from empresa e where e.nombre = 'Empresa Prueba E';

-- Limpieza
delete from suscripcion where id_empresa = (select id_empresa from empresa where nombre = 'Empresa Prueba E');
commit;
delete from empresa where nombre = 'Empresa Prueba E';
commit;

-- Debe dar 2, 1, 2
select (select count(*) from empresa) empresas, (select count(*) from suscripcion) suscripciones,
       (select count(*) from plan_servicio) planes from dual;
