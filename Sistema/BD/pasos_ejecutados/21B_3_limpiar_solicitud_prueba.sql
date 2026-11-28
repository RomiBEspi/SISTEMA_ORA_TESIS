-- =====================================================================
-- AGUATERA - Paso 21B_3: elimina la solicitud de prueba SOLICITANTE_PRUEBA y todo lo que genero
-- Ejecutar como AGUATERA. Borra, en este orden: envios y notificaciones de su persona, documentos, roles, usuario y persona.
-- Despues de esto se puede volver a ejecutar 21B_1 para tener otra solicitud pendiente.
-- Es repetible: si el usuario no existe, no cambia nada.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set linesize 200

declare
  v_id_usuario number;
  v_id_persona number;
  v_notif      number;
  v_envios     number;
  v_docs      number;
  v_roles      number;
begin
  select id_usuario, id_persona into v_id_usuario, v_id_persona
    from usuario where nombre_usuario = 'solicitante_prueba';

  -- Las notificaciones tienen envios (notificacion_envio): se borran primero
  delete from notificacion_envio
   where id_notificacion in (select id_notificacion from notificacion where id_persona = v_id_persona);
  v_envios := sql%rowcount;
  delete from notificacion where id_persona = v_id_persona;
  v_notif := sql%rowcount;
  delete from documento_usuario where id_usuario = v_id_usuario;
  v_docs := sql%rowcount;
  delete from usuario_rol where id_usuario = v_id_usuario;
  v_roles := sql%rowcount;
  delete from usuario where id_usuario = v_id_usuario;
  delete from persona where id_persona = v_id_persona;
  commit;
  dbms_output.put_line('Eliminado solicitante_prueba: ' || v_envios || ' envios, ' || v_notif || ' notificaciones, ' || v_docs
                       || ' documentos, ' || v_roles || ' roles, 1 usuario y 1 persona');
exception
  when no_data_found then
    dbms_output.put_line('solicitante_prueba no existe: no se cambio nada');
  when others then
    rollback;
    dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

prompt === Verificacion: no debe quedar nada de la prueba (esperado 0, 0) ===
select (select count(*) from usuario where nombre_usuario = 'solicitante_prueba') as usuarios_prueba,
       (select count(*) from persona where apellido = 'Prueba' and nombre = 'Solicitante') as personas_prueba
  from dual;
