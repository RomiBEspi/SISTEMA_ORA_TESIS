-- Pruebas de la administracion de usuarios de PKG_USUARIOS (CU-005). Ejecutar como AGUATERA.
-- Incluye casos que deben fallar a proposito. Todo se deshace al final (rollback).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_emp      number;
  v_admin    number;
  v_final    number;
  v_ajeno    number;
  v_persona  number;      -- persona creada para las pruebas
  v_persona2 number;
  v_inactiva number;
  v_nuevo    number;      -- usuario administrativo creado
  v_id_out   number;
  v_clave    varchar2(60);
  v_clave_ok varchar2(60); -- clave temporal del usuario creado
  v_hash     usuario.clave_hash%type;
  v_txt      varchar2(200);
  v_n        number;
  v_c        number;
  v_ok       number := 0;
  v_fallo    number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    if p_condicion then v_ok := v_ok + 1; else v_fallo := v_fallo + 1; end if;
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;

  function crear(p_persona number, p_usuario varchar2, p_email varchar2, p_actor number) return number is
  begin
    v_id_out := null; v_clave := null;
    pkg_usuarios.crear_usuario_administrativo(p_persona, p_usuario, p_email, p_actor, v_id_out, v_clave);
    return 0;
  exception when others then v_id_out := null; v_clave := null; return sqlcode;
  end;

  function email(p_usuario number, p_email varchar2, p_actor number) return number is
  begin
    pkg_usuarios.modificar_email(p_usuario, p_email, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function dar(p_usuario number, p_rol varchar2, p_actor number) return number is
  begin
    pkg_usuarios.asignar_rol(p_usuario, p_rol, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function quitar(p_usuario number, p_rol varchar2, p_actor number) return number is
  begin
    pkg_usuarios.quitar_rol(p_usuario, p_rol, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function tiene_rol(p_usuario number, p_rol varchar2) return boolean is
    v number;
  begin
    select count(*) into v from usuario_rol ur join rol r on r.id_rol = ur.id_rol
     where ur.id_usuario = p_usuario and r.nombre = p_rol;
    return v > 0;
  end;
begin
  select id_empresa into v_emp from empresa where nombre = 'Pytyvora';
  select id_usuario into v_admin from usuario where nombre_usuario = 'admin_pytyvora';
  select id_usuario into v_final from usuario where nombre_usuario = 'prueba_final2';
  select min(id_usuario) into v_ajeno from usuario where id_empresa <> v_emp and estado = 'ACTIVO';

  savepoint sp_inicio;

  -- personas de prueba (con el paquete de personas)
  v_persona  := pkg_personas.crear_persona('Empleado', 'Prueba Admin', '9000401', null, 'Empleado.Admin@Example.com', null, v_admin);
  v_persona2 := pkg_personas.crear_persona('Otro', 'Empleado Prueba', '9000402', null, null, null, v_admin);
  v_inactiva := pkg_personas.crear_persona('Inactivo', 'Prueba', '9000403', null, null, null, v_admin);
  pkg_personas.inactivar_persona(v_inactiva, v_admin);

  -- ---------------------------------------------------------------- crear usuario administrativo
  v_c := crear(v_persona, 'prueba_admin1', null, v_admin);
  v_nuevo := v_id_out; v_clave_ok := v_clave;
  verificar('A1 crea un usuario administrativo', v_c = 0 and v_nuevo is not null and v_clave_ok is not null, 'codigo ' || v_c);
  select estado || '|' || debe_cambiar_clave || '|' || email into v_txt from usuario where id_usuario = v_nuevo;
  verificar('A2 queda ACTIVO, con cambio obligatorio y el correo de la persona', v_txt = 'ACTIVO|S|empleado.admin@example.com', v_txt);
  verificar('A3 recibe el rol ADMINISTRADOR', tiene_rol(v_nuevo, 'ADMINISTRADOR'));
  select clave_hash into v_hash from usuario where id_usuario = v_nuevo;
  verificar('A4 la clave temporal sirve', pkg_seguridad.verificar_clave(v_clave_ok, v_hash));
  select count(*) into v_n from usuario where id_usuario = v_nuevo and id_empresa = v_emp;
  verificar('A5 queda en la prestadora del actor', v_n = 1);

  v_c := crear(v_persona, 'otro_usuario1', null, v_admin);
  verificar('A6 una persona no puede tener dos usuarios', v_c = -20158, 'codigo ' || v_c);
  v_c := crear(v_persona2, 'ADMIN_pytyvora', null, v_admin);
  verificar('A7 el nombre de usuario no se repite (sin distinguir mayusculas)', v_c = -20160, 'codigo ' || v_c);
  v_c := crear(v_persona2, 'a b', null, v_admin);
  verificar('A8 rechaza un nombre de usuario con formato invalido', v_c = -20159, 'codigo ' || v_c);
  v_c := crear(v_persona2, 'otro_usuario2', 'no-es-correo', v_admin);
  verificar('A9 rechaza un correo mal formado', v_c = -20159, 'codigo ' || v_c);
  v_c := crear(-5, 'otro_usuario3', null, v_admin);
  verificar('A10 una persona inexistente da error', v_c = -20157, 'codigo ' || v_c);
  v_c := crear(v_inactiva, 'otro_usuario4', null, v_admin);
  verificar('A11 una persona inactiva no recibe usuario', v_c = -20157, 'codigo ' || v_c);
  v_c := crear(v_persona2, 'otro_usuario5', null, -1);
  verificar('A12 un actor inexistente no crea usuarios', v_c = -20162, 'codigo ' || v_c);
  select count(*) into v_n from usuario where nombre_usuario like 'otro_usuario%';
  verificar('A13 los intentos fallidos no dejaron usuarios', v_n = 0, to_char(v_n));

  -- ---------------------------------------------------------------- modificar correo
  v_c := email(v_nuevo, ' Nuevo.Correo@Example.com ', v_admin);
  verificar('E1 modifica el correo', v_c = 0, 'codigo ' || v_c);
  select email into v_txt from usuario where id_usuario = v_nuevo;
  verificar('E2 queda limpio y en minusculas', v_txt = 'nuevo.correo@example.com', v_txt);
  v_c := email(v_nuevo, 'sin-arroba', v_admin);
  verificar('E3 rechaza un correo mal formado', v_c = -20159, 'codigo ' || v_c);
  v_c := email(-5, 'a@example.com', v_admin);
  verificar('E4 un usuario inexistente da error', v_c = -20162, 'codigo ' || v_c);
  if v_ajeno is not null then
    v_c := email(v_ajeno, 'a@example.com', v_admin);
    verificar('E5 no modifica usuarios de otra prestadora', v_c = -20162, 'codigo ' || v_c);
  else
    dbms_output.put_line('(E5 omitida: no hay usuarios activos de otra prestadora)');
  end if;

  -- ---------------------------------------------------------------- roles
  v_c := dar(v_final, 'ADMINISTRADOR', v_admin);
  verificar('R1 otorga el rol ADMINISTRADOR a un usuario activo', v_c = 0 and tiene_rol(v_final, 'ADMINISTRADOR'), 'codigo ' || v_c);
  verificar('R2 conserva su rol anterior', tiene_rol(v_final, 'USUARIO_FINAL'));
  v_c := dar(v_final, 'ADMINISTRADOR', v_admin);
  verificar('R3 no se otorga dos veces', v_c = -20166, 'codigo ' || v_c);
  v_c := dar(v_final, 'USUARIO_FINAL', v_admin);
  verificar('R4 USUARIO_FINAL no se asigna a mano', v_c = -20161, 'codigo ' || v_c);
  v_c := dar(v_final, 'ADMIN_PLATAFORMA', v_admin);
  verificar('R5 una prestadora no otorga ADMIN_PLATAFORMA', v_c = -20161, 'codigo ' || v_c);
  v_c := dar(v_final, 'INEXISTENTE', v_admin);
  verificar('R6 un rol inexistente da error', v_c = -20161, 'codigo ' || v_c);
  v_c := dar(-5, 'ADMINISTRADOR', v_admin);
  verificar('R7 un usuario inexistente da error', v_c = -20162, 'codigo ' || v_c);

  v_c := quitar(v_admin, 'ADMINISTRADOR', v_admin);
  verificar('R8 nadie se quita el rol a si mismo', v_c = -20163, 'codigo ' || v_c);
  v_c := quitar(v_final, 'ADMINISTRADOR', v_admin);
  verificar('R9 quita el rol a otro usuario', v_c = 0 and not tiene_rol(v_final, 'ADMINISTRADOR'), 'codigo ' || v_c);
  v_c := quitar(v_final, 'ADMINISTRADOR', v_admin);
  verificar('R10 no se quita un rol que no tiene', v_c = -20166, 'codigo ' || v_c);
  -- ahora los administradores activos son admin_pytyvora y prueba_admin1
  v_c := quitar(v_admin, 'ADMINISTRADOR', v_nuevo);
  verificar('R11 con otro administrador activo se puede quitar el rol', v_c = 0, 'codigo ' || v_c);
  v_c := dar(v_admin, 'ADMINISTRADOR', v_nuevo);
  verificar('R12 se vuelve a otorgar el rol a admin_pytyvora', v_c = 0, 'codigo ' || v_c);
  v_c := quitar(v_nuevo, 'ADMINISTRADOR', v_admin);
  verificar('R13 hay otro administrador: permite quitar', v_c = 0, 'codigo ' || v_c);
  -- ahora el unico administrador activo es admin_pytyvora: no se le puede quitar el rol
  v_c := quitar(v_admin, 'ADMINISTRADOR', v_final);
  verificar('R14 la prestadora no puede quedarse sin administrador', v_c = -20164, 'codigo ' || v_c);
  verificar('R15 y admin_pytyvora conserva su rol', tiene_rol(v_admin, 'ADMINISTRADOR'));

  -- ---------------------------------------------------------------- restablecer clave
  v_hash := null;
  v_clave := pkg_usuarios.restablecer_clave(v_nuevo, v_admin);
  select clave_hash into v_hash from usuario where id_usuario = v_nuevo;
  verificar('S1 restablece la clave y la nueva sirve', pkg_seguridad.verificar_clave(v_clave, v_hash));
  verificar('S2 la clave anterior ya no sirve', not pkg_seguridad.verificar_clave(v_clave_ok, v_hash));
  verificar('S3 queda marcada para cambiar', pkg_seguridad.debe_cambiar_clave('prueba_admin1') = 'S');

  rollback to sp_inicio;
  rollback;
  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
end;
/
