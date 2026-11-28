-- =====================================================================
-- AGUATERA - Paso 21A_1: PKG_USUARIOS (CU-002 aprobar usuarios y gestion de cuentas) y sus pruebas
-- Ejecutar como AGUATERA. Crea el paquete y lo prueba con datos creados dentro de una transaccion
-- que se DESHACE al final: no queda ningun usuario, persona, documento ni notificacion de prueba.
--
-- Reglas (CU-002):
--   * Solo se revisan documentos de usuarios PENDIENTE; rechazar un documento exige el motivo.
--   * Aprobar un usuario exige TODOS los tipos de documento obligatorios y activos de la prestadora aprobados;
--     deja el usuario ACTIVO con el rol USUARIO_FINAL y notifica CUENTA_APROBADA.
--   * Rechazar una solicitud exige un motivo real (documento rechazado o documento obligatorio faltante);
--     el usuario sigue PENDIENTE y se notifica CUENTA_RECHAZADA con los motivos.
-- Reglas de gestion (CU-005):
--   * Desactivar: solo a un usuario ACTIVO, nunca a uno mismo ni al ultimo administrador activo.
--   * Reactivar: solo a un usuario DESACTIVADO (deja en cero los intentos fallidos).
--   * Desbloquear: solo a un usuario ACTIVO bloqueado por intentos fallidos.
-- Errores: ORA-20170 usuario inexistente, 20171 no esta pendiente, 20172 el revisor no es de la prestadora,
--          20173 documento inexistente o estado invalido, 20174 rechazo sin motivo,
--          20175 faltan documentos obligatorios aprobados, 20176 no hay motivo para rechazar la solicitud,
--          20177 no puede desactivarse a si mismo, 20178 ultimo administrador activo,
--          20179 el estado actual no permite la operacion, 20180 el usuario no esta bloqueado.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set linesize 200

create or replace package pkg_usuarios as
  -- Cantidad de documentos obligatorios (de tipos activos) que el usuario todavia no tiene aprobados
  function documentos_faltantes(p_id_usuario in number) return number;

  procedure revisar_documento(p_id_documento in number, p_estado in varchar2,
                              p_motivo in varchar2, p_id_revisor in number);
  procedure aprobar_usuario  (p_id_usuario in number, p_id_revisor in number);
  procedure rechazar_usuario (p_id_usuario in number, p_id_revisor in number);

  procedure desactivar_usuario (p_id_usuario in number, p_id_actor in number);
  procedure reactivar_usuario  (p_id_usuario in number, p_id_actor in number);
  procedure desbloquear_usuario(p_id_usuario in number, p_id_actor in number);
end pkg_usuarios;
/

create or replace package body pkg_usuarios as

  procedure datos_usuario(p_id_usuario in number, p_id_empresa out number, p_id_persona out number,
                          p_estado out varchar2, p_nombre out varchar2, p_intentos out number) is
  begin
    select id_empresa, id_persona, estado, nombre_usuario, intentos_fallidos
      into p_id_empresa, p_id_persona, p_estado, p_nombre, p_intentos
      from usuario where id_usuario = p_id_usuario;
  exception when no_data_found then
    raise_application_error(-20170, 'El usuario no existe');
  end;

  procedure validar_actor(p_id_actor in number, p_id_empresa in number) is
    v_id_empresa_actor number;
  begin
    select id_empresa into v_id_empresa_actor from usuario where id_usuario = p_id_actor;
    if v_id_empresa_actor <> p_id_empresa then
      raise_application_error(-20172, 'Quien revisa no pertenece a la prestadora del usuario');
    end if;
  exception when no_data_found then
    raise_application_error(-20172, 'Quien revisa no existe');
  end;

  function documentos_faltantes(p_id_usuario in number) return number is
    v_faltantes number;
  begin
    select count(*) into v_faltantes
      from tipo_documento td
      join usuario u on u.id_empresa = td.id_empresa
     where u.id_usuario = p_id_usuario
       and td.obligatorio = 'S' and td.estado = 'ACTIVO'
       and not exists (select 1 from documento_usuario d
                        where d.id_usuario = u.id_usuario
                          and d.id_tipo_documento = td.id_tipo_documento
                          and d.estado = 'APROBADO');
    return v_faltantes;
  end;

  procedure revisar_documento(p_id_documento in number, p_estado in varchar2,
                              p_motivo in varchar2, p_id_revisor in number) is
    v_id_usuario number;
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
  begin
    begin
      select id_usuario into v_id_usuario from documento_usuario where id_documento = p_id_documento;
    exception when no_data_found then
      raise_application_error(-20173, 'El documento no existe');
    end;
    if p_estado not in ('APROBADO', 'RECHAZADO') then
      raise_application_error(-20173, 'El estado del documento debe ser APROBADO o RECHAZADO');
    end if;
    datos_usuario(v_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_revisor, v_id_empresa);
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20171, 'Solo se revisan documentos de usuarios pendientes');
    end if;
    if p_estado = 'RECHAZADO' and trim(p_motivo) is null then
      raise_application_error(-20174, 'Rechazar un documento exige indicar el motivo');
    end if;
    update documento_usuario
       set estado = p_estado,
           motivo_rechazo = case when p_estado = 'RECHAZADO' then substr(trim(p_motivo), 1, 250) end,
           id_usuario_revisor = p_id_revisor,
           fecha_revision = sysdate
     where id_documento = p_id_documento;
  end;

  procedure aprobar_usuario(p_id_usuario in number, p_id_revisor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
    v_id_rol     number;
    v_valores    pkg_notificacion.t_valores;
    v_id_notif   number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_revisor, v_id_empresa);
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20171, 'Solo se aprueban usuarios pendientes');
    end if;
    if documentos_faltantes(p_id_usuario) > 0 then
      raise_application_error(-20175, 'Faltan documentos obligatorios aprobados');
    end if;

    update usuario set estado = 'ACTIVO', fecha_modificacion = sysdate where id_usuario = p_id_usuario;
    select id_rol into v_id_rol from rol where nombre = 'USUARIO_FINAL';
    insert into usuario_rol (id_usuario, id_rol)
      select p_id_usuario, v_id_rol from dual
       where not exists (select 1 from usuario_rol where id_usuario = p_id_usuario and id_rol = v_id_rol);

    v_valores('usuario') := v_nombre;
    v_id_notif := pkg_notificacion.crear(v_id_empresa, v_id_persona, 'CUENTA_APROBADA', 'USUARIO', p_id_usuario, v_valores);
  end;

  procedure rechazar_usuario(p_id_usuario in number, p_id_revisor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
    v_motivos    varchar2(2000);
    v_valores    pkg_notificacion.t_valores;
    v_id_notif   number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_revisor, v_id_empresa);
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20171, 'Solo se rechazan solicitudes de usuarios pendientes');
    end if;

    -- Motivos: documentos rechazados con su motivo y documentos obligatorios que faltan
    select listagg(motivo, '; ') within group (order by motivo) into v_motivos
      from (select td.nombre || ': ' || d.motivo_rechazo as motivo
              from documento_usuario d
              join tipo_documento td on td.id_tipo_documento = d.id_tipo_documento
             where d.id_usuario = p_id_usuario and d.estado = 'RECHAZADO'
            union all
            select td.nombre || ': falta presentar o aprobar' as motivo
              from tipo_documento td
             where td.id_empresa = v_id_empresa and td.obligatorio = 'S' and td.estado = 'ACTIVO'
               and not exists (select 1 from documento_usuario d
                                where d.id_usuario = p_id_usuario
                                  and d.id_tipo_documento = td.id_tipo_documento
                                  and d.estado in ('APROBADO', 'RECHAZADO')));
    if v_motivos is null then
      raise_application_error(-20176, 'No hay motivo para rechazar: los documentos obligatorios estan aprobados');
    end if;

    update usuario set fecha_modificacion = sysdate where id_usuario = p_id_usuario;
    v_valores('usuario') := v_nombre;
    v_valores('motivo')  := substr(v_motivos, 1, 450);
    -- La clave de idempotencia incluye el minuto: cada decision se notifica, pero no se duplica el mismo aviso
    v_id_notif := pkg_notificacion.crear(v_id_empresa, v_id_persona, 'CUENTA_RECHAZADA', 'USUARIO',
                                         to_number(p_id_usuario || to_char(sysdate, 'YYMMDDHH24MI')), v_valores);
  end;

  procedure desactivar_usuario(p_id_usuario in number, p_id_actor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
    v_es_admin   number;
    v_otros_admin number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_actor, v_id_empresa);
    if p_id_usuario = p_id_actor then
      raise_application_error(-20177, 'No puede desactivar su propio usuario');
    end if;
    if v_estado <> 'ACTIVO' then
      raise_application_error(-20179, 'Solo se desactivan usuarios activos');
    end if;
    select count(*) into v_es_admin
      from usuario_rol ur join rol r on r.id_rol = ur.id_rol
     where ur.id_usuario = p_id_usuario and r.nombre = 'ADMINISTRADOR';
    if v_es_admin > 0 then
      select count(*) into v_otros_admin
        from usuario u
        join usuario_rol ur on ur.id_usuario = u.id_usuario
        join rol r on r.id_rol = ur.id_rol
       where u.id_empresa = v_id_empresa and u.estado = 'ACTIVO'
         and r.nombre = 'ADMINISTRADOR' and u.id_usuario <> p_id_usuario;
      if v_otros_admin = 0 then
        raise_application_error(-20178, 'No se puede desactivar al ultimo administrador activo');
      end if;
    end if;
    update usuario set estado = 'DESACTIVADO', fecha_modificacion = sysdate where id_usuario = p_id_usuario;
  end;

  procedure reactivar_usuario(p_id_usuario in number, p_id_actor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_actor, v_id_empresa);
    if v_estado <> 'DESACTIVADO' then
      raise_application_error(-20179, 'Solo se reactivan usuarios desactivados');
    end if;
    update usuario set estado = 'ACTIVO', intentos_fallidos = 0, fecha_modificacion = sysdate
     where id_usuario = p_id_usuario;
  end;

  procedure desbloquear_usuario(p_id_usuario in number, p_id_actor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_actor, v_id_empresa);
    if v_estado <> 'ACTIVO' then
      raise_application_error(-20179, 'Solo se desbloquean usuarios activos');
    end if;
    if v_intentos < pkg_seguridad.c_max_intentos then
      raise_application_error(-20180, 'El usuario no esta bloqueado');
    end if;
    update usuario set intentos_fallidos = 0, fecha_modificacion = sysdate where id_usuario = p_id_usuario;
  end;
end pkg_usuarios;
/

show errors
select object_name, object_type, status from user_objects where object_name = 'PKG_USUARIOS' order by object_type;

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
