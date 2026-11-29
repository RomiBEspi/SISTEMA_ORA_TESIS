-- =====================================================================
-- AGUATERA - Paso 21B_1: solicitud de usuario PENDIENTE de prueba (para probar la pantalla "Usuarios pendientes")
-- Ejecutar como AGUATERA. Crea la persona "Solicitante Prueba", el usuario SOLICITANTE_PRUEBA en estado PENDIENTE
-- y un documento PENDIENTE por cada tipo de documento obligatorio de Pytyvora (cedula, contrato, pago de ANDE).
-- Los cambios se CONFIRMAN (la aplicacion los lee desde otra sesion). Al terminar las pruebas se eliminan (script 21B_3).
-- No repetible: si el usuario ya existe, se detiene sin cambiar nada.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set linesize 200

declare
  c_nombre_usuario constant varchar2(60) := 'solicitante_prueba';
  v_id_empresa number;
  v_id_persona number;
  v_id_usuario number;
  v_cantidad   number;
  v_docs       number := 0;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select count(*) into v_cantidad from usuario where upper(nombre_usuario) = upper(c_nombre_usuario);
  if v_cantidad > 0 then
    dbms_output.put_line('El usuario ' || c_nombre_usuario || ' ya existe: no se cambio nada');
    return;
  end if;

  insert into persona (id_empresa, nombre, apellido, email)
    values (v_id_empresa, 'Solicitante', 'Prueba', 'solicitante.prueba@example.com')
    returning id_persona into v_id_persona;
  insert into usuario (id_empresa, id_persona, nombre_usuario, email, clave_hash, estado)
    values (v_id_empresa, v_id_persona, c_nombre_usuario, 'solicitante.prueba@example.com', 'SIN_ACCESO', 'PENDIENTE')
    returning id_usuario into v_id_usuario;

  for td in (select id_tipo_documento, codigo from tipo_documento
              where id_empresa = v_id_empresa and obligatorio = 'S' and estado = 'ACTIVO') loop
    insert into documento_usuario (id_empresa, id_usuario, id_tipo_documento, nombre_archivo, tipo_mime, archivo)
      values (v_id_empresa, v_id_usuario, td.id_tipo_documento, lower(td.codigo) || '_prueba.pdf',
              'application/pdf', utl_raw.cast_to_raw('documento de prueba ' || td.codigo));
    v_docs := v_docs + 1;
  end loop;

  commit;
  dbms_output.put_line('Solicitud creada: usuario ' || c_nombre_usuario || ' (id ' || v_id_usuario || ') con ' || v_docs || ' documentos');
exception when others then
  rollback;
  dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

prompt === Verificacion: la solicitud y sus documentos ===
select nombre_usuario, estado, docs_faltantes from v_app_usuario where nombre_usuario = 'solicitante_prueba';
select tipo_documento, obligatorio, nombre_archivo, estado from v_app_documento_usuario where nombre_usuario = 'solicitante_prueba' order by tipo_documento;
