-- Pruebas de PKG_USUARIOS.REGISTRAR_SOLICITUD y ADJUNTAR_DOCUMENTO (CU-001). Ejecutar como AGUATERA.
-- Incluye casos que deben fallar a proposito. Todo se deshace al final (rollback).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_emp       number;
  v_plat      number;
  v_admin     number;
  v_td_ced    number;
  v_td_plat   number;
  v_id        number;      -- usuario creado por la ultima llamada a reg()
  v_id_r0     number;
  v_persona   number;
  v_c         number;
  v_n         number;
  v_txt       varchar2(200);
  v_pdf       blob;
  v_falso     blob;
  v_grande    blob;
  v_ok        number := 0;
  v_fallo     number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    if p_condicion then v_ok := v_ok + 1; else v_fallo := v_fallo + 1; end if;
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;

  function reg(p_emp number, p_nom varchar2, p_ape varchar2, p_ced varchar2, p_tel varchar2, p_mail varchar2,
               p_dir varchar2, p_usr varchar2, p_clave varchar2) return number is
  begin
    v_id := null;
    pkg_usuarios.registrar_solicitud(p_emp, p_nom, p_ape, p_ced, p_tel, p_mail, p_dir, p_usr, p_clave, v_id);
    return 0;
  exception when others then
    return sqlcode;
  end;

  function adj(p_usr varchar2, p_clave varchar2, p_td number, p_nombre varchar2, p_mime varchar2, p_arch blob) return number is
  begin
    pkg_usuarios.adjuntar_documento(p_usr, p_clave, p_td, p_nombre, p_mime, p_arch);
    return 0;
  exception when others then
    return sqlcode;
  end;

  function estado_doc(p_id_usuario number, p_td number) return varchar2 is
    v varchar2(12);
  begin
    select estado into v from documento_usuario where id_usuario = p_id_usuario and id_tipo_documento = p_td;
    return v;
  exception when no_data_found then
    return 'NO HAY';
  end;
begin
  select id_empresa into v_emp  from empresa where nombre = 'Pytyvora';
  select id_empresa into v_plat from empresa where es_sistema = 'S';
  select id_usuario into v_admin from usuario where nombre_usuario = 'admin_pytyvora';
  select id_tipo_documento into v_td_ced from tipo_documento where id_empresa = v_emp and codigo = 'CEDULA';
  select to_blob(utl_raw.cast_to_raw('%PDF-1.4 documento de prueba')) into v_pdf from dual;
  select to_blob(utl_raw.cast_to_raw('esto no es un pdf')) into v_falso from dual;

  -- ---------------------------------------------------------------- registrar_solicitud
  savepoint sp_inicio;

  v_c := reg(v_emp, 'Prueba', 'Registro', '9000001', '0981000001', 'Registro.Prueba@example.com', 'Calle 1', 'reg_prueba1', 'ClavePrueba1');
  v_id_r0 := v_id;
  verificar('R0 alta correcta', v_c = 0 and v_id_r0 is not null, 'codigo ' || v_c);
  select estado into v_txt from usuario where id_usuario = v_id_r0;
  verificar('R0b queda PENDIENTE', v_txt = 'PENDIENTE', v_txt);
  select substr(clave_hash, 1, 7) into v_txt from usuario where id_usuario = v_id_r0;
  verificar('R0c la clave se guarda con hash', v_txt = 'SHA512$', v_txt);
  select count(*) into v_n from usuario_rol where id_usuario = v_id_r0;
  verificar('R0d sin rol hasta ser aprobado', v_n = 0, to_char(v_n));
  select count(*) into v_n from persona where id_empresa = v_emp and cedula = '9000001';
  verificar('R0e se crea la persona', v_n = 1, to_char(v_n));
  verificar('R0f no puede ingresar mientras esta pendiente', not pkg_seguridad.autenticar('reg_prueba1', 'ClavePrueba1'));

  v_c := reg(v_emp, 'Otra', 'Persona', '9000002', '0981000002', 'otra@example.com', null, 'REG_PRUEBA1', 'ClavePrueba2');
  verificar('R1 usuario repetido (sin distinguir mayusculas)', v_c = -20183, 'codigo ' || v_c);
  select count(*) into v_n from persona where cedula = '9000002';
  verificar('R1b no deja una persona suelta', v_n = 0, to_char(v_n));

  v_c := reg(v_emp, 'Otra', 'Vez', '9000001', null, 'otra2@example.com', null, 'reg_prueba2', 'ClavePrueba3');
  verificar('R2 la cedula ya tiene cuenta', v_c = -20184, 'codigo ' || v_c);

  v_c := reg(v_emp, 'A', 'B', '12.345', null, 'a@example.com', null, 'reg_prueba3', 'ClavePrueba4');
  verificar('R3 cedula con formato invalido', v_c = -20182, 'codigo ' || v_c);

  v_c := reg(v_emp, 'A', 'B', '9000006', null, 'a@example.com', null, 'reg_prueba3', '1234567');
  verificar('R4 clave de menos de 8 caracteres', v_c = -20182, 'codigo ' || v_c);

  v_c := reg(v_emp, 'A', 'B', '9000006', null, null, null, 'reg_prueba3', 'ClavePrueba4');
  verificar('R5 sin correo ni telefono', v_c = -20182, 'codigo ' || v_c);

  v_c := reg(v_emp, 'A', 'B', '9000006', null, 'correo-sin-arroba', null, 'reg_prueba3', 'ClavePrueba4');
  verificar('R6 correo con formato invalido', v_c = -20182, 'codigo ' || v_c);

  v_c := reg(v_plat, 'A', 'B', '9000006', null, 'a@example.com', null, 'reg_prueba3', 'ClavePrueba4');
  verificar('R7 la empresa de la plataforma no admite registros', v_c = -20181, 'codigo ' || v_c);
  v_c := reg(-1, 'A', 'B', '9000006', null, 'a@example.com', null, 'reg_prueba3', 'ClavePrueba4');
  verificar('R7b prestadora inexistente', v_c = -20181, 'codigo ' || v_c);

  -- Persona que ya existe (cargada por la prestadora) y todavia no tiene cuenta
  insert into persona (id_empresa, nombre, apellido, cedula, email)
    values (v_emp, 'Previa', 'Cargada', '9000003', 'previo@example.com') returning id_persona into v_persona;
  v_c := reg(v_emp, 'Distinto', 'Nombre', '9000003', '0981000003', 'nuevo@example.com', 'Calle 3', 'reg_prueba4', 'ClavePrueba5');
  verificar('R8 usa la persona existente', v_c = 0 and v_id is not null, 'codigo ' || v_c);
  select count(*) into v_n from usuario where id_usuario = v_id and id_persona = v_persona;
  verificar('R8b el usuario queda ligado a esa persona', v_n = 1, to_char(v_n));
  select nombre || '/' || email || '/' || telefono into v_txt from persona where id_persona = v_persona;
  verificar('R8c no pisa nombre ni correo, completa el telefono', v_txt = 'Previa/previo@example.com/0981000003', v_txt);

  insert into persona (id_empresa, nombre, apellido, cedula, email, estado)
    values (v_emp, 'Persona', 'Inactiva', '9000004', 'inactiva@example.com', 'INACTIVA');
  v_c := reg(v_emp, 'X', 'Y', '9000004', null, 'x@example.com', null, 'reg_prueba5', 'ClavePrueba6');
  verificar('R9 persona inactiva', v_c = -20185, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- adjuntar_documento
  v_c := adj('reg_prueba1', 'ClavePrueba1', v_td_ced, 'cedula.pdf', 'application/pdf', v_pdf);
  verificar('D1 presenta un documento', v_c = 0 and estado_doc(v_id_r0, v_td_ced) = 'PRESENTADO', 'codigo ' || v_c);

  v_c := adj('reg_prueba1', 'ClaveIncorrecta', v_td_ced, 'cedula.pdf', 'application/pdf', v_pdf);
  verificar('D2 clave incorrecta', v_c = -20186, 'codigo ' || v_c);
  v_c := adj('no_existe_usuario', 'ClavePrueba1', v_td_ced, 'cedula.pdf', 'application/pdf', v_pdf);
  verificar('D2b usuario inexistente (mismo mensaje)', v_c = -20186, 'codigo ' || v_c);

  v_c := adj('reg_prueba1', 'ClavePrueba1', v_td_ced, 'falso.pdf', 'application/pdf', v_falso);
  verificar('D3 contenido que no es PDF', v_c = -20189, 'codigo ' || v_c);
  v_c := adj('reg_prueba1', 'ClavePrueba1', v_td_ced, 'x.txt', 'text/plain', v_pdf);
  verificar('D3b tipo de archivo no admitido', v_c = -20189, 'codigo ' || v_c);

  select to_blob(utl_raw.cast_to_raw('%PDF' || rpad('a', 1996, 'a'))) into v_grande from dual;
  for i in 1 .. 2622 loop
    dbms_lob.writeappend(v_grande, 2000, utl_raw.cast_to_raw(rpad('a', 2000, 'a')));
  end loop;
  v_c := adj('reg_prueba1', 'ClavePrueba1', v_td_ced, 'grande.pdf', 'application/pdf', v_grande);
  verificar('D3c archivo de mas de 5 MB', v_c = -20189, 'codigo ' || v_c || ', ' || dbms_lob.getlength(v_grande) || ' bytes');

  v_c := adj('reg_prueba1', 'ClavePrueba1', -1, 'cedula.pdf', 'application/pdf', v_pdf);
  verificar('D4 tipo de documento inexistente', v_c = -20188, 'codigo ' || v_c);
  insert into tipo_documento (id_empresa, codigo, nombre) values (v_plat, 'OTRA_PRESTADORA', 'Documento de otra prestadora')
    returning id_tipo_documento into v_td_plat;
  v_c := adj('reg_prueba1', 'ClavePrueba1', v_td_plat, 'cedula.pdf', 'application/pdf', v_pdf);
  verificar('D4b tipo de documento de otra prestadora', v_c = -20188, 'codigo ' || v_c);

  -- Rechazado: se puede volver a presentar
  update documento_usuario set estado = 'RECHAZADO', motivo_rechazo = 'Imagen borrosa',
         id_usuario_revisor = v_admin, fecha_revision = sysdate
   where id_usuario = v_id_r0 and id_tipo_documento = v_td_ced;
  v_c := adj('reg_prueba1', 'ClavePrueba1', v_td_ced, 'cedula nueva.pdf', 'application/pdf', v_pdf);
  select count(*) into v_n from documento_usuario
   where id_usuario = v_id_r0 and id_tipo_documento = v_td_ced and estado = 'PRESENTADO'
     and motivo_rechazo is null and id_usuario_revisor is null;
  verificar('D5 reemplaza el rechazado y limpia la revision', v_c = 0 and v_n = 1, 'codigo ' || v_c);
  select count(*) into v_n from documento_usuario where id_usuario = v_id_r0 and id_tipo_documento = v_td_ced;
  verificar('D5b sigue habiendo un solo documento por tipo', v_n = 1, to_char(v_n));

  -- Aprobado: no se reemplaza
  update documento_usuario set estado = 'APROBADO', id_usuario_revisor = v_admin, fecha_revision = sysdate
   where id_usuario = v_id_r0 and id_tipo_documento = v_td_ced;
  v_c := adj('reg_prueba1', 'ClavePrueba1', v_td_ced, 'otra.pdf', 'application/pdf', v_pdf);
  verificar('D6 el documento aprobado no se reemplaza', v_c = -20190, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- flujo completo hasta el ingreso
  v_c := reg(v_emp, 'Flujo', 'Completo', '9000005', '0981000005', 'flujo@example.com', 'Calle 5', 'reg_flujo', 'ClaveFlujo99');
  verificar('F0 alta del solicitante', v_c = 0, 'codigo ' || v_c);
  v_n := 0;
  for td in (select id_tipo_documento from tipo_documento
              where id_empresa = v_emp and obligatorio = 'S' and estado = 'ACTIVO') loop
    v_c := adj('reg_flujo', 'ClaveFlujo99', td.id_tipo_documento, 'doc.pdf', 'application/pdf', v_pdf);
    v_n := v_n + case when v_c = 0 then 1 else 0 end;
  end loop;
  verificar('F1 presenta todos los documentos obligatorios', v_n > 0, v_n || ' documentos');
  verificar('F2 faltan todos hasta que se aprueben', pkg_usuarios.documentos_faltantes(v_id) = v_n,
            'faltan ' || pkg_usuarios.documentos_faltantes(v_id));
  for d in (select id_documento from documento_usuario where id_usuario = v_id) loop
    pkg_usuarios.revisar_documento(d.id_documento, 'APROBADO', null, v_admin);
  end loop;
  pkg_usuarios.aprobar_usuario(v_id, v_admin);
  select estado into v_txt from usuario where id_usuario = v_id;
  verificar('F3 el administrador aprueba y queda ACTIVO', v_txt = 'ACTIVO', v_txt);
  select count(*) into v_n from usuario_rol ur join rol r on r.id_rol = ur.id_rol
   where ur.id_usuario = v_id and r.nombre = 'USUARIO_FINAL';
  verificar('F4 recibe el rol USUARIO_FINAL', v_n = 1, to_char(v_n));
  verificar('F5 ya puede ingresar con su clave', pkg_seguridad.autenticar('reg_flujo', 'ClaveFlujo99'));
  verificar('F6 con otra clave no', not pkg_seguridad.autenticar('reg_flujo', 'OtraClave123'));
  v_c := adj('reg_flujo', 'ClaveFlujo99', v_td_ced, 'doc.pdf', 'application/pdf', v_pdf);
  verificar('F7 un usuario ACTIVO ya no presenta documentos', v_c = -20187, 'codigo ' || v_c);

  rollback to sp_inicio;
  rollback;
  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
end;
/
