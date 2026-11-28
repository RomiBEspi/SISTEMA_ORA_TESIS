-- =====================================================================
-- AGUATERA - Paso 22B_3: elimina las conexiones de prueba creadas desde la pantalla de Conexiones
-- Ejecutar como AGUATERA. Borra las conexiones de Pytyvora con codigo '15' y 'PYT-900', y SOLO si no tienen
-- comprobantes, planes de pago, eventos de servicio ni nodos asociados (si tuvieran, no toca nada y lo informa).
-- Es repetible: si no existen, no cambia nada.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set linesize 200

declare
  v_id_empresa number;
  v_borradas   number := 0;
  v_omitidas   number := 0;
  v_hijos      number;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';

  for r in (select id_conexion, codigo from conexion
             where id_empresa = v_id_empresa and codigo in ('15', 'PYT-900')) loop
    select (select count(*) from comprobante    where id_conexion = r.id_conexion)
         + (select count(*) from plan_pago      where id_conexion = r.id_conexion)
         + (select count(*) from evento_servicio where id_conexion = r.id_conexion)
         + (select count(*) from nodo           where id_conexion = r.id_conexion)
      into v_hijos from dual;
    if v_hijos > 0 then
      dbms_output.put_line('OMITIDA ' || r.codigo || ' (id ' || r.id_conexion || '): tiene ' || v_hijos || ' registros asociados');
      v_omitidas := v_omitidas + 1;
    else
      delete from conexion where id_conexion = r.id_conexion;
      dbms_output.put_line('Eliminada ' || r.codigo || ' (id ' || r.id_conexion || ')');
      v_borradas := v_borradas + 1;
    end if;
  end loop;
  commit;
  dbms_output.put_line('Resumen: ' || v_borradas || ' eliminadas, ' || v_omitidas || ' omitidas');
exception when others then
  rollback;
  dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

prompt === Verificacion (esperado: 100 conexiones, 0 de prueba, 1588 comprobantes) ===
select (select count(*) from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora')) as conexiones,
       (select count(*) from conexion where codigo in ('15', 'PYT-900')) as conexiones_prueba,
       (select count(*) from comprobante where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora')) as comprobantes
  from dual;
