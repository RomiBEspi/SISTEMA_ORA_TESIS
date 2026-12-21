-- =====================================================================
-- AGUATERA - M06: vista V_APP_PERSONA para la pagina de personas (CU-006)
-- Ejecutar como AGUATERA. Repetible. No cambia tablas.
-- =====================================================================
set define off

create or replace view v_app_persona (
  id_empresa, id_persona, nombre, apellido, nombre_completo, cedula, telefono, email, direccion,
  estado, conexiones, nombre_usuario, estado_usuario, fecha_creacion, fecha_modificacion
) as
select p.id_empresa,
       p.id_persona,
       p.nombre,
       p.apellido,
       p.apellido || ', ' || p.nombre,
       p.cedula,
       p.telefono,
       p.email,
       p.direccion,
       p.estado,
       (select count(*) from conexion c
         where c.id_persona = p.id_persona and c.id_empresa = p.id_empresa),
       u.nombre_usuario,
       u.estado,
       p.fecha_creacion,
       p.fecha_modificacion
  from persona p
  left join usuario u on u.id_persona = p.id_persona and u.id_empresa = p.id_empresa;

prompt === Verificacion ===
select count(*) as personas_en_la_vista from v_app_persona;
select count(*) as personas_en_la_tabla from persona;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
