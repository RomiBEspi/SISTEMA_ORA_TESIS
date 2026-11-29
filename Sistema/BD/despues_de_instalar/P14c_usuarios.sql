-- Pruebas del paso 21A (extraidas de 21A_1_pkg_usuarios.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


-- ---------------------------------------------------------------------
-- Pruebas (se deshacen al final). El ingreso con clave (bloqueo, usuario desactivado) ya esta probado en 18A_1.
-- ---------------------------------------------------------------------
declare
  v_id_empresa   number;
  v_id_admin     number;
  v_id_persona   number;
  v_id_pend      number;
  v_id_td_ced    number;
  v_id_td_con    number;
  v_id_doc_ced   number;
  v_id_doc_con   number;
  v_estado       varchar2(12);
  v_cuenta       number;
  v_codigo_error number;
  v_intentos     number;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;

  function notificaciones(p_codigo varchar2, p_id_persona number) return number is
    v_n number;
  begin
    select count(*) into v_n
      from notificacion n
      join tipo_notificacion t on t.id_tipo_notificacion = n.id_tipo_notificacion
     where t.codigo = p_codigo and n.entidad_origen = 'USUARIO' and n.id_persona = p_id_persona;
    return v_n;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_admin from usuario where nombre_usuario = 'admin_pytyvora';

  -- Preparacion: dos tipos de documento obligatorios, una persona y un usuario pendiente con sus documentos
  insert into tipo_documento (id_empresa, codigo, nombre, obligatorio)
    values (v_id_empresa, 'CEDULA_PRUEBA', 'Cedula de identidad', 'S') returning id_tipo_documento into v_id_td_ced;
  insert into tipo_documento (id_empresa, codigo, nombre, obligatorio)
    values (v_id_empresa, 'CONTRATO_PRUEBA', 'Contrato firmado', 'S') returning id_tipo_documento into v_id_td_con;
  -- La prestadora ya tiene tipos de documento obligatorios reales: dentro de la prueba se desactivan,
  -- para que solo cuenten los dos de prueba (la transaccion se deshace al final)
  update tipo_documento set estado = 'INACTIVO'
   where id_empresa = v_id_empresa and codigo not in ('CEDULA_PRUEBA', 'CONTRATO_PRUEBA');
  insert into persona (id_empresa, nombre, apellido, email)
    values (v_id_empresa, 'Persona', 'Prueba Usuarios', 'prueba.usuarios@example.com') returning id_persona into v_id_persona;
  insert into usuario (id_empresa, id_persona, nombre_usuario, email, clave_hash, estado)
    values (v_id_empresa, v_id_persona, 'prueba_pendiente', 'prueba.usuarios@example.com', 'SIN_ACCESO', 'PENDIENTE')
    returning id_usuario into v_id_pend;
  insert into documento_usuario (id_empresa, id_usuario, id_tipo_documento, nombre_archivo, tipo_mime, archivo)
    values (v_id_empresa, v_id_pend, v_id_td_ced, 'cedula.pdf', 'application/pdf', utl_raw.cast_to_raw('cedula'))
    returning id_documento into v_id_doc_ced;
  insert into documento_usuario (id_empresa, id_usuario, id_tipo_documento, nombre_archivo, tipo_mime, archivo)
    values (v_id_empresa, v_id_pend, v_id_td_con, 'contrato.pdf', 'application/pdf', utl_raw.cast_to_raw('contrato'))
    returning id_documento into v_id_doc_con;

  verificar('U0 faltan 2 documentos obligatorios aprobados', pkg_usuarios.documentos_faltantes(v_id_pend) = 2,
            'faltan ' || pkg_usuarios.documentos_faltantes(v_id_pend));

  -- U1: aprobar sin documentos aprobados (rechazo)
  v_codigo_error := 0;
  savepoint sp_u1;
  begin pkg_usuarios.aprobar_usuario(v_id_pend, v_id_admin);
  exception when others then v_codigo_error := sqlcode; rollback to savepoint sp_u1; end;
  verificar('U1 aprobar sin documentos aprobados: ORA-20175', v_codigo_error = -20175, 'codigo=' || v_codigo_error);

  -- U2: rechazar un documento sin motivo (rechazo)
  v_codigo_error := 0;
  savepoint sp_u2;
  begin pkg_usuarios.revisar_documento(v_id_doc_con, 'RECHAZADO', '   ', v_id_admin);
  exception when others then v_codigo_error := sqlcode; rollback to savepoint sp_u2; end;
  verificar('U2 rechazar un documento sin motivo: ORA-20174', v_codigo_error = -20174, 'codigo=' || v_codigo_error);

  -- U3: aprobar la cedula y rechazar el contrato con motivo
  pkg_usuarios.revisar_documento(v_id_doc_ced, 'APROBADO',  null, v_id_admin);
  pkg_usuarios.revisar_documento(v_id_doc_con, 'RECHAZADO', 'La firma no coincide con la cedula', v_id_admin);
  verificar('U3 queda 1 documento obligatorio sin aprobar', pkg_usuarios.documentos_faltantes(v_id_pend) = 1,
            'faltan ' || pkg_usuarios.documentos_faltantes(v_id_pend));

  -- U4: aprobar con un documento rechazado (rechazo)
  v_codigo_error := 0;
  savepoint sp_u4;
  begin pkg_usuarios.aprobar_usuario(v_id_pend, v_id_admin);
  exception when others then v_codigo_error := sqlcode; rollback to savepoint sp_u4; end;
  verificar('U4 aprobar con un documento rechazado: ORA-20175', v_codigo_error = -20175, 'codigo=' || v_codigo_error);

  -- U5: rechazar la solicitud: sigue pendiente y se notifica
  pkg_usuarios.rechazar_usuario(v_id_pend, v_id_admin);
  select estado into v_estado from usuario where id_usuario = v_id_pend;
  verificar('U5 la solicitud rechazada sigue PENDIENTE', v_estado = 'PENDIENTE', 'estado ' || v_estado);
  verificar('U5 se notifica CUENTA_RECHAZADA', notificaciones('CUENTA_RECHAZADA', v_id_persona) = 1,
            notificaciones('CUENTA_RECHAZADA', v_id_persona) || ' aviso(s)');

  -- U6: el usuario corrige el contrato y el administrador lo aprueba; aprobar el usuario
  update documento_usuario set estado = 'PRESENTADO', motivo_rechazo = null where id_documento = v_id_doc_con;
  pkg_usuarios.revisar_documento(v_id_doc_con, 'APROBADO', null, v_id_admin);
  pkg_usuarios.aprobar_usuario(v_id_pend, v_id_admin);
  select estado into v_estado from usuario where id_usuario = v_id_pend;
  select count(*) into v_cuenta from usuario_rol ur join rol r on r.id_rol = ur.id_rol
   where ur.id_usuario = v_id_pend and r.nombre = 'USUARIO_FINAL';
  verificar('U6 el usuario queda ACTIVO', v_estado = 'ACTIVO', 'estado ' || v_estado);
  verificar('U6 recibe el rol USUARIO_FINAL', v_cuenta = 1);
  verificar('U6 se notifica CUENTA_APROBADA', notificaciones('CUENTA_APROBADA', v_id_persona) = 1);

  -- U7: aprobar a un usuario que ya esta activo (rechazo)
  v_codigo_error := 0;
  savepoint sp_u7;
  begin pkg_usuarios.aprobar_usuario(v_id_pend, v_id_admin);
  exception when others then v_codigo_error := sqlcode; rollback to savepoint sp_u7; end;
  verificar('U7 aprobar a un usuario ya activo: ORA-20171', v_codigo_error = -20171, 'codigo=' || v_codigo_error);

  -- U8: revisar un documento de un usuario que ya no esta pendiente (rechazo)
  v_codigo_error := 0;
  savepoint sp_u8;
  begin pkg_usuarios.revisar_documento(v_id_doc_ced, 'RECHAZADO', 'Tarde', v_id_admin);
  exception when others then v_codigo_error := sqlcode; rollback to savepoint sp_u8; end;
  verificar('U8 revisar documentos de un usuario activo: ORA-20171', v_codigo_error = -20171, 'codigo=' || v_codigo_error);

  -- U9: desactivar, sin poder ingresar; reactivar
  pkg_usuarios.desactivar_usuario(v_id_pend, v_id_admin);
  select estado into v_estado from usuario where id_usuario = v_id_pend;
  verificar('U9 desactivar: queda DESACTIVADO', v_estado = 'DESACTIVADO', 'estado ' || v_estado);
  pkg_usuarios.reactivar_usuario(v_id_pend, v_id_admin);
  select estado into v_estado from usuario where id_usuario = v_id_pend;
  verificar('U9 reactivar: vuelve a ACTIVO', v_estado = 'ACTIVO', 'estado ' || v_estado);

  -- U10: desactivarse a si mismo (rechazo)
  v_codigo_error := 0;
  savepoint sp_u10;
  begin pkg_usuarios.desactivar_usuario(v_id_admin, v_id_admin);
  exception when others then v_codigo_error := sqlcode; rollback to savepoint sp_u10; end;
  verificar('U10 desactivarse a si mismo: ORA-20177', v_codigo_error = -20177, 'codigo=' || v_codigo_error);

  -- U11: desactivar al ultimo administrador activo, por otro usuario (rechazo)
  v_codigo_error := 0;
  savepoint sp_u11;
  begin pkg_usuarios.desactivar_usuario(v_id_admin, v_id_pend);
  exception when others then v_codigo_error := sqlcode; rollback to savepoint sp_u11; end;
  verificar('U11 desactivar al ultimo administrador activo: ORA-20178', v_codigo_error = -20178, 'codigo=' || v_codigo_error);

  -- U12: usuario bloqueado por intentos fallidos y desbloqueo (el bloqueo se simula con el contador:
  -- autenticar registra los intentos en una transaccion propia y no puede tocar filas de esta prueba)
  update usuario set intentos_fallidos = pkg_seguridad.c_max_intentos where id_usuario = v_id_pend;
  pkg_usuarios.desbloquear_usuario(v_id_pend, v_id_admin);
  select intentos_fallidos into v_intentos from usuario where id_usuario = v_id_pend;
  verificar('U12 desbloquear deja los intentos fallidos en cero', v_intentos = 0, 'intentos ' || v_intentos);

  -- U13: desbloquear a quien no esta bloqueado (rechazo)
  v_codigo_error := 0;
  savepoint sp_u13;
  begin pkg_usuarios.desbloquear_usuario(v_id_pend, v_id_admin);
  exception when others then v_codigo_error := sqlcode; rollback to savepoint sp_u13; end;
  verificar('U13 desbloquear a un usuario no bloqueado: ORA-20180', v_codigo_error = -20180, 'codigo=' || v_codigo_error);

  rollback;
  dbms_output.put_line('Pruebas deshechas');
exception when others then
  rollback;
  dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

prompt === Despues de las pruebas: no debe quedar nada de prueba (esperado 0 y 0 y 0) ===
select (select count(*) from usuario where nombre_usuario = 'prueba_pendiente') as usuarios_prueba,
       (select count(*) from tipo_documento where codigo like '%PRUEBA') as tipos_doc_prueba,
       (select count(*) from persona where apellido = 'Prueba Usuarios') as personas_prueba
  from dual;

