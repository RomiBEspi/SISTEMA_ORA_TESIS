-- Pruebas del paso 18A (extraidas de 18A_1_seguridad.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


-- ---------------------------------------------------------------------
-- Verificacion (todo se deshace con rollback; no se modifica ningun dato real)
-- ---------------------------------------------------------------------
declare
  v_total      number := 0;
  v_correctas  number := 0;
  v_hash_1     varchar2(300);
  v_hash_2     varchar2(300);
  v_codigo     number;
  v_resultado  boolean;
  v_intentos   number;
  v_id_empresa number;
  v_id_persona number;
  v_id_usuario number;
  v_hash_guardado usuario.clave_hash%type;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_correctas := v_correctas + 1;
      dbms_output.put_line('OK     ' || p_nombre);
    else
      dbms_output.put_line('FALLO  ' || p_nombre || ' -> ' || p_detalle);
    end if;
  end;
begin
  -- S1 el hash lleva formato, sal propia y no contiene la clave
  v_hash_1 := pkg_seguridad.hash_clave('ClaveSegura123');
  v_hash_2 := pkg_seguridad.hash_clave('ClaveSegura123');
  verificar('S1 el hash tiene el formato SHA512$vueltas$sal$hash y no contiene la clave',
            regexp_instr(v_hash_1, '^SHA512\$2000\$[0-9a-f]{32}\$[0-9a-f]{128}$') = 1 and instr(v_hash_1, 'ClaveSegura123') = 0,
            v_hash_1);
  verificar('S2 la misma clave genera hashes distintos (la sal es propia de cada uno)', v_hash_1 <> v_hash_2, 'iguales');

  -- S3..S5 verificacion
  verificar('S3 la clave correcta verifica', pkg_seguridad.verificar_clave('ClaveSegura123', v_hash_1), 'no verifica');
  verificar('S4 una clave distinta no verifica', not pkg_seguridad.verificar_clave('ClaveSegura124', v_hash_1), 'verifica');
  verificar('S5 un hash invalido o la clave SIN_ACCESO nunca verifica',
            not pkg_seguridad.verificar_clave('SIN_ACCESO', 'SIN_ACCESO') and not pkg_seguridad.verificar_clave('x', null),
            'verifica');

  -- S6..S7 politica de claves
  v_codigo := 0;
  begin
    pkg_seguridad.establecer_clave(-1, 'corta1A');
  exception when others then v_codigo := sqlcode; end;
  verificar('S6 una clave de menos de 10 caracteres se rechaza con ORA-20150', v_codigo = -20150, 'codigo=' || v_codigo);
  v_codigo := 0;
  begin
    pkg_seguridad.establecer_clave(-1, 'sinmayuscula123');
  exception when others then v_codigo := sqlcode; end;
  verificar('S7 una clave sin mayuscula se rechaza con ORA-20150', v_codigo = -20150, 'codigo=' || v_codigo);
  v_codigo := 0;
  begin
    pkg_seguridad.establecer_clave(-1, 'SINMINUSCULA123');
  exception when others then v_codigo := sqlcode; end;
  verificar('S7b una clave sin minuscula se rechaza con ORA-20150', v_codigo = -20150, 'codigo=' || v_codigo);
  v_codigo := 0;
  begin
    pkg_seguridad.establecer_clave(-1, 'SinNingunNumero');
  exception when others then v_codigo := sqlcode; end;
  verificar('S7c una clave sin numero se rechaza con ORA-20150', v_codigo = -20150, 'codigo=' || v_codigo);
  v_codigo := 0;
  begin
    pkg_seguridad.establecer_clave(-1, 'ClaveValida123');
  exception when others then v_codigo := sqlcode; end;
  verificar('S8 una clave valida para un usuario inexistente falla con ORA-20151', v_codigo = -20151, 'codigo=' || v_codigo);

  -- S9..S10 establecer la clave de un usuario de prueba (se deshace)
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba18A', '9999918');
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and cedula = '9999918';
  insert into usuario (id_empresa, id_persona, nombre_usuario, clave_hash, estado)
    values (v_id_empresa, v_id_persona, 'prueba_18a', 'SIN_ACCESO', 'ACTIVO');
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'prueba_18a';
  pkg_seguridad.establecer_clave(v_id_usuario, 'ClaveValida123');
  select clave_hash into v_hash_guardado from usuario where id_usuario = v_id_usuario;
  verificar('S9 la clave se guarda solo como hash y verifica',
            v_hash_guardado like 'SHA512$%' and instr(v_hash_guardado, 'ClaveValida123') = 0
            and pkg_seguridad.verificar_clave('ClaveValida123', v_hash_guardado), v_hash_guardado);
  verificar('S10 los datos de sesion se obtienen sin importar mayusculas',
            pkg_seguridad.id_usuario_de('PRUEBA_18A') = v_id_usuario and pkg_seguridad.id_empresa_de('Prueba_18a') = v_id_empresa,
            'no coincide');
  verificar('S11 sin rol, el usuario no tiene ningun permiso', not pkg_seguridad.tiene_permiso('prueba_18a', 'USUARIO_GESTIONAR'), 'tiene');
  insert into usuario_rol (id_usuario, id_rol) select v_id_usuario, id_rol from rol where nombre = 'ADMINISTRADOR';
  verificar('S12 con el rol ADMINISTRADOR tiene USUARIO_GESTIONAR y no tiene un permiso de otro rol',
            pkg_seguridad.tiene_permiso('prueba_18a', 'USUARIO_GESTIONAR')
            and not pkg_seguridad.tiene_permiso('prueba_18a', 'PAGO_INICIAR'), 'no coincide');
  update usuario set estado = 'DESACTIVADO' where id_usuario = v_id_usuario;
  verificar('S13 un usuario desactivado pierde todos sus permisos', not pkg_seguridad.tiene_permiso('prueba_18a', 'USUARIO_GESTIONAR'), 'tiene');

  -- S14..S16 ingreso: casos que NO deben entrar (no se escribe nada porque no hay intento valido que registrar)
  v_resultado := pkg_seguridad.autenticar('proceso_sistema', 'SIN_ACCESO');
  select intentos_fallidos into v_intentos from usuario where nombre_usuario = 'proceso_sistema';
  verificar('S14 el usuario de los procesos no puede ingresar nunca y su contador no cambia', not v_resultado and v_intentos = 0,
            'resultado/intentos=' || v_intentos);
  v_resultado := pkg_seguridad.autenticar('no_existe_18a', 'ClaveValida123');
  verificar('S15 un usuario inexistente devuelve falso sin error', not v_resultado, 'devolvio verdadero');
  v_resultado := pkg_seguridad.autenticar('prueba_18a', 'ClaveValida123');
  verificar('S16 un usuario DESACTIVADO no ingresa aunque la clave sea correcta', not v_resultado, 'ingreso');

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_correctas || ' de ' || v_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Rollback hecho: no quedaron datos de prueba.');
exception
  when others then
    dbms_output.put_line('ERROR INESPERADO: ' || sqlerrm);
    dbms_output.put_line(dbms_utility.format_error_backtrace);
    rollback;
end;
/

select object_name, object_type, status from user_objects where object_name = 'PKG_SEGURIDAD' order by object_type;
select count(*) as usuarios_de_prueba_restantes from usuario where nombre_usuario = 'prueba_18a';

