-- =====================================================================
-- AGUATERA - Paso 19B_1: usuario de prueba con rol USUARIO_FINAL (para probar accesos denegados en APEX)
-- Ejecutar como AGUATERA. Crea el usuario PRUEBA_FINAL ligado a la persona titular de la conexion PYT-034
-- (asi vera "sus" comprobantes), con el rol USUARIO_FINAL. Despues prueba ingreso y permisos.
-- No repetible: si el usuario ya existe, se detiene sin cambiar nada.
-- Al terminar las pruebas de la aplicacion se desactiva (script 19B_3).
-- La clave se pide sin mostrarla. No uses comillas ni el simbolo de ampersand.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define on
accept clave char prompt 'Clave de PRUEBA_FINAL (10 a 60 caracteres, con mayuscula, minuscula y numero): ' hide

declare
  c_nombre_usuario constant varchar2(60) := 'prueba_final';
  c_conexion       constant varchar2(30) := 'PYT-034';
  v_id_empresa  number;
  v_id_persona  number;
  v_id_usuario  number;
  v_cantidad    number;

  procedure verificar(p_nombre varchar2, p_ok boolean) is
  begin
    dbms_output.put_line(case when p_ok then 'OK     ' else 'FALLO  ' end || p_nombre);
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select count(*) into v_cantidad from usuario where upper(nombre_usuario) = upper(c_nombre_usuario);
  if v_cantidad > 0 then
    dbms_output.put_line('El usuario ' || c_nombre_usuario || ' ya existe: no se cambio nada');
    return;
  end if;

  select id_persona into v_id_persona from conexion
   where id_empresa = v_id_empresa and codigo = c_conexion;
  select count(*) into v_cantidad from usuario where id_persona = v_id_persona;
  if v_cantidad > 0 then
    dbms_output.put_line('La persona de ' || c_conexion || ' ya tiene un usuario: no se cambio nada');
    return;
  end if;

  insert into usuario (id_empresa, id_persona, nombre_usuario, email, clave_hash, estado)
    values (v_id_empresa, v_id_persona, c_nombre_usuario, 'romiespinola.beni@gmail.com', 'SIN_ACCESO', 'ACTIVO');
  select id_usuario into v_id_usuario from usuario where nombre_usuario = c_nombre_usuario;

  pkg_seguridad.establecer_clave(v_id_usuario, '&clave');
  insert into usuario_rol (id_usuario, id_rol) select v_id_usuario, id_rol from rol where nombre = 'USUARIO_FINAL';
  commit;
  dbms_output.put_line('Usuario ' || c_nombre_usuario || ' creado con el rol USUARIO_FINAL (persona de ' || c_conexion || ')');

  verificar('una clave equivocada se rechaza', not pkg_seguridad.autenticar(c_nombre_usuario, 'ClaveEquivocada999'));
  verificar('la clave correcta ingresa',        pkg_seguridad.autenticar(c_nombre_usuario, '&clave'));
  verificar('empresa de la sesion = Pytyvora',  pkg_seguridad.id_empresa_de(c_nombre_usuario) = v_id_empresa);

  -- Debe tener los permisos del abonado y NINGUNO de los administrativos
  verificar('tiene PAGO_ONLINE_REALIZAR',             pkg_seguridad.tiene_permiso(c_nombre_usuario, 'PAGO_ONLINE_REALIZAR'));
  verificar('NO tiene REPORTE_GENERAR',               not pkg_seguridad.tiene_permiso(c_nombre_usuario, 'REPORTE_GENERAR'));
  verificar('NO tiene PAGO_EFECTIVO_REGISTRAR',       not pkg_seguridad.tiene_permiso(c_nombre_usuario, 'PAGO_EFECTIVO_REGISTRAR'));
  verificar('NO tiene COMPROBANTE_VER_EMPRESA',       not pkg_seguridad.tiene_permiso(c_nombre_usuario, 'COMPROBANTE_VER_EMPRESA'));
exception when others then
  rollback;
  dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

undefine clave

prompt === Verificacion ===
select u.nombre_usuario, u.estado, u.intentos_fallidos, r.nombre as rol,
       (select count(*) from rol_permiso rp where rp.id_rol = r.id_rol) as permisos_del_rol
  from usuario u join usuario_rol ur on ur.id_usuario = u.id_usuario join rol r on r.id_rol = ur.id_rol
 where u.nombre_usuario = 'prueba_final';
