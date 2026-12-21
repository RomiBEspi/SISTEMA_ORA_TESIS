-- =====================================================================
-- AGUATERA - 20B: elimina una solicitud de registro de PRUEBA (hecha desde la pagina publica "Crear cuenta nueva")
-- Ejecutar como AGUATERA. Pide el nombre de usuario. Solo borra solicitudes en estado PENDIENTE.
-- Borra: envios y notificaciones de su persona, documentos, roles, usuario y, si no tiene conexiones, la persona.
-- Repetible: si el usuario no existe, no cambia nada.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set linesize 200
accept p_usuario char prompt 'Nombre de usuario de la solicitud de prueba a eliminar: '

declare
  v_id_usuario number;
  v_id_persona number;
  v_estado     varchar2(12);
  v_notif      number;
  v_envios     number;
  v_docs       number;
  v_roles      number;
  v_conex      number;
begin
  select id_usuario, id_persona, estado into v_id_usuario, v_id_persona, v_estado
    from usuario where upper(nombre_usuario) = upper(trim('&p_usuario'));
  if v_estado <> 'PENDIENTE' then
    dbms_output.put_line('El usuario esta ' || v_estado || ': este script solo elimina solicitudes PENDIENTES. No se cambio nada');
    return;
  end if;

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

  select count(*) into v_conex from conexion where id_persona = v_id_persona;
  if v_conex = 0 then
    delete from persona where id_persona = v_id_persona;
  end if;
  commit;
  dbms_output.put_line('Eliminada la solicitud: ' || v_envios || ' envios, ' || v_notif || ' notificaciones, ' || v_docs
                       || ' documentos, ' || v_roles || ' roles, 1 usuario y '
                       || case when v_conex = 0 then '1 persona' else '0 personas (tiene ' || v_conex || ' conexion(es): se conserva)' end);
exception
  when no_data_found then
    dbms_output.put_line('El usuario no existe: no se cambio nada');
  when others then
    rollback;
    dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

prompt === Verificacion: no debe quedar el usuario (esperado 0) ===
select count(*) as usuarios_restantes from usuario where upper(nombre_usuario) = upper(trim('&p_usuario'));
