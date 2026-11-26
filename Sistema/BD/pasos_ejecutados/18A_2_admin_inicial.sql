-- =====================================================================
-- AGUATERA - Paso 18A_2: primer administrador de la prestadora Pytyvora (para ingresar a la aplicacion)
-- Ejecutar como AGUATERA, despues de 18A_1. Crea la persona y el usuario ADMIN_PYTYVORA con el rol
-- ADMINISTRADOR, guarda la clave solo como hash y prueba el ingreso (una clave mala y la buena).
-- No repetible: si el usuario ya existe, se detiene sin cambiar nada.
-- La clave se pide sin mostrarla. No uses comillas ni el simbolo de ampersand.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define on
accept clave char prompt 'Clave del administrador (10 a 60 caracteres, con mayuscula, minuscula y numero): ' hide

declare
  c_nombre_usuario constant varchar2(60) := 'admin_pytyvora';
  v_id_empresa  number;
  v_id_persona  number;
  v_id_usuario  number;
  v_cantidad    number;
  v_intentos    number;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select count(*) into v_cantidad from usuario where upper(nombre_usuario) = upper(c_nombre_usuario);
  if v_cantidad > 0 then
    dbms_output.put_line('El usuario ' || c_nombre_usuario || ' ya existe: no se cambio nada');
    return;
  end if;

  insert into persona (id_empresa, nombre, apellido, email)
    values (v_id_empresa, 'Administrador', 'Pytyvora', 'romiespinola.beni@gmail.com');
  select max(id_persona) into v_id_persona from persona
   where id_empresa = v_id_empresa and nombre = 'Administrador' and apellido = 'Pytyvora';

  insert into usuario (id_empresa, id_persona, nombre_usuario, email, clave_hash, estado)
    values (v_id_empresa, v_id_persona, c_nombre_usuario, 'romiespinola.beni@gmail.com', 'SIN_ACCESO', 'ACTIVO');
  select id_usuario into v_id_usuario from usuario where nombre_usuario = c_nombre_usuario;

  pkg_seguridad.establecer_clave(v_id_usuario, '&clave');
  insert into usuario_rol (id_usuario, id_rol) select v_id_usuario, id_rol from rol where nombre = 'ADMINISTRADOR';
  commit;
  dbms_output.put_line('Usuario ' || c_nombre_usuario || ' creado con el rol ADMINISTRADOR');

  -- Prueba de ingreso: primero una clave equivocada, despues la buena
  if pkg_seguridad.autenticar(c_nombre_usuario, 'ClaveEquivocada999') then
    dbms_output.put_line('FALLO: acepto una clave equivocada');
  else
    dbms_output.put_line('OK     una clave equivocada se rechaza');
  end if;
  if pkg_seguridad.autenticar(c_nombre_usuario, '&clave') then
    dbms_output.put_line('OK     la clave correcta ingresa');
  else
    dbms_output.put_line('FALLO: la clave correcta no ingreso');
  end if;
  select intentos_fallidos into v_intentos from usuario where id_usuario = v_id_usuario;
  dbms_output.put_line(case when v_intentos = 0 then 'OK     el contador de intentos vuelve a 0 tras el ingreso correcto'
                            else 'FALLO: intentos fallidos = ' || v_intentos end);
exception when others then
  rollback;
  dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

undefine clave

prompt === Verificacion ===
select u.nombre_usuario, u.estado, u.intentos_fallidos, to_char(u.ultimo_acceso, 'DD/MM/YYYY HH24:MI') as ultimo_acceso,
       substr(u.clave_hash, 1, 14) || '...' as clave_hash, r.nombre as rol
  from usuario u join usuario_rol ur on ur.id_usuario = u.id_usuario join rol r on r.id_rol = ur.id_rol
 where u.nombre_usuario = 'admin_pytyvora';

select count(*) as permisos_del_administrador
  from usuario u join usuario_rol ur on ur.id_usuario = u.id_usuario
  join rol_permiso rp on rp.id_rol = ur.id_rol where u.nombre_usuario = 'admin_pytyvora';
