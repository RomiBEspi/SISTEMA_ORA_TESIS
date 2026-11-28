-- =====================================================================
-- AGUATERA - Paso 22A_1: modulo Conexiones, permiso y vista de la lista
-- Ejecutar como AGUATERA. Crea el permiso CONEXION_GESTIONAR (rol ADMINISTRADOR) y la vista V_APP_CONEXION
-- que alimenta la pantalla "Conexiones". Es repetible: el permiso solo se inserta si no existe.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set linesize 200

insert into permiso (codigo, nombre, descripcion)
select 'CONEXION_GESTIONAR', 'Gestionar conexiones',
       'Registra conexiones domiciliarias, modifica su direccion, las activa y las da de baja'
  from dual
 where not exists (select 1 from permiso where codigo = 'CONEXION_GESTIONAR');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
  from rol r join permiso p on p.codigo = 'CONEXION_GESTIONAR'
 where r.nombre = 'ADMINISTRADOR'
   and not exists (select 1 from rol_permiso rp where rp.id_rol = r.id_rol and rp.id_permiso = p.id_permiso);
commit;

create or replace view v_app_conexion as
select cx.id_empresa,
       cx.id_conexion,
       cx.codigo,
       cx.id_persona,
       p.nombre || ' ' || p.apellido as titular,
       p.cedula,
       cx.direccion,
       cx.calle,
       cx.nro_casa,
       cx.manzana,
       cx.lote,
       cx.estado,
       cx.estado_servicio,
       (select count(*) from comprobante c
         where c.id_conexion = cx.id_conexion and c.estado = 'VENCIDO')                     as comprobantes_vencidos,
       (select nvl(sum(c.monto_total_gs), 0) from comprobante c
         where c.id_conexion = cx.id_conexion and c.estado = 'VENCIDO')                     as deuda_vencida_gs,
       cx.fecha_creacion,
       cx.fecha_modificacion
  from conexion cx
  join persona p on p.id_persona = cx.id_persona and p.id_empresa = cx.id_empresa;

prompt === Permiso y rol (esperado: 1 fila) ===
select p.codigo, r.nombre as rol
  from permiso p join rol_permiso rp on rp.id_permiso = p.id_permiso join rol r on r.id_rol = rp.id_rol
 where p.codigo = 'CONEXION_GESTIONAR';

prompt === Vista: conexiones de Pytyvora por estado ===
select estado, estado_servicio, count(*) as conexiones
  from v_app_conexion
 where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora')
 group by estado, estado_servicio
 order by estado, estado_servicio;

prompt === Vista: ejemplo PYT-001 ===
select codigo, titular, estado, estado_servicio, comprobantes_vencidos, deuda_vencida_gs
  from v_app_conexion
 where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora') and codigo = 'PYT-001';
