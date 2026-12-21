-- =====================================================================
-- AGUATERA - 23B: limpia los datos de las pruebas de la pagina de personas (CU-006)
-- Ejecutar como AGUATERA. Repetible. Solo toca:
--   1) la persona de prueba con cedula 9000302 o 9000301, si no tiene conexiones ni usuario;
--   2) la cedula de prueba 12345678 puesta a una abonada de la planilla (vuelve a quedar sin cedula).
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off

declare
  v_n number;
begin
  delete from persona p
   where p.cedula in ('9000301', '9000302')
     and p.nombre = 'pruebaa'
     and not exists (select 1 from conexion c where c.id_persona = p.id_persona)
     and not exists (select 1 from usuario u where u.id_persona = p.id_persona);
  v_n := sql%rowcount;
  dbms_output.put_line('Personas de prueba eliminadas: ' || v_n);

  update persona p
     set cedula = null, fecha_modificacion = sysdate
   where p.cedula = '12345678'
     and not exists (select 1 from usuario u where u.id_persona = p.id_persona);
  v_n := sql%rowcount;
  dbms_output.put_line('Cedulas de prueba retiradas: ' || v_n);
  commit;
end;
/

prompt === Verificacion (esperado 0 y 0) ===
select count(*) as cedulas_de_prueba
  from persona where cedula in ('9000301', '9000302', '12345678');
select count(*) as personas_pruebaa from persona where nombre = 'pruebaa';
