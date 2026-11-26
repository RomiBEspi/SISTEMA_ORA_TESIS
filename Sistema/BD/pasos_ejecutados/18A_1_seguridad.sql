-- =====================================================================
-- AGUATERA - Paso 18A: paquete de seguridad para el ingreso a la aplicacion APEX (CU-003)
-- Ejecutar como AGUATERA. Crea PKG_SEGURIDAD:
--   * hash de la clave: SHA-512 con sal propia de cada usuario y 2.000 vueltas
--     (formato SHA512$vueltas$sal$hash en usuario.clave_hash; nunca se guarda la clave)
--   * AUTENTICAR: funcion para el esquema de autenticacion propio de APEX
--   * bloqueo a los 5 intentos fallidos; solo ingresa un usuario ACTIVO
--   * TIENE_PERMISO: para los esquemas de autorizacion de APEX (uno por permiso)
--   * ESTABLECER_CLAVE: valida la politica (10 a 60 caracteres, mayuscula, minuscula y numero)
-- Despues hace una verificacion con datos de prueba que se deshacen (no toca datos reales).
-- Errores propios: ORA-20150 (clave que no cumple la politica), ORA-20151 (usuario inexistente).
-- =====================================================================
set serveroutput on size unlimited
set define off
whenever sqlerror exit failure rollback

create or replace package pkg_seguridad as
  c_max_intentos constant pls_integer := 5;

  function  hash_clave(p_clave in varchar2, p_sal in varchar2 default null) return varchar2;
  function  verificar_clave(p_clave in varchar2, p_hash in varchar2) return boolean;
  procedure establecer_clave(p_id_usuario in number, p_clave in varchar2);

  -- Para APEX: esquema de autenticacion propio (devuelve verdadero si puede ingresar)
  function  autenticar(p_username in varchar2, p_password in varchar2) return boolean;

  -- Para APEX: esquemas de autorizacion (un permiso del catalogo) y datos de la sesion
  function  tiene_permiso(p_nombre_usuario in varchar2, p_codigo_permiso in varchar2) return boolean;
  function  id_usuario_de(p_nombre_usuario in varchar2) return number;
  function  id_empresa_de(p_nombre_usuario in varchar2) return number;
end pkg_seguridad;
/

create or replace package body pkg_seguridad as
  c_formato      constant varchar2(8)  := 'SHA512$';
  c_vueltas      constant pls_integer  := 2000;

  -- Calcula el hash con sal: SHA-512 encadenado "vueltas" veces
  function calcular(p_sal in varchar2, p_clave in varchar2, p_vueltas in pls_integer) return varchar2 is
    v_base  raw(2000) := utl_raw.cast_to_raw(p_sal || ':' || p_clave);
    v_hash  raw(64);
  begin
    select standard_hash(v_base, 'SHA512') into v_hash from dual;
    for v_i in 2 .. p_vueltas loop
      select standard_hash(utl_raw.concat(v_hash, v_base), 'SHA512') into v_hash from dual;
    end loop;
    return lower(rawtohex(v_hash));
  end;

  function hash_clave(p_clave in varchar2, p_sal in varchar2 default null) return varchar2 is
    v_sal varchar2(64);
  begin
    if p_clave is null then
      raise_application_error(-20150, 'La clave no puede estar vacia');
    end if;
    v_sal := p_sal;
    if v_sal is null then
      select substr(lower(rawtohex(standard_hash(
               sys_guid() || to_char(systimestamp, 'FF9') || dbms_random.value, 'SHA256'))), 1, 32)
        into v_sal from dual;
    end if;
    return c_formato || c_vueltas || '$' || v_sal || '$' || calcular(v_sal, p_clave, c_vueltas);
  end;

  function verificar_clave(p_clave in varchar2, p_hash in varchar2) return boolean is
    v_vueltas pls_integer;
    v_sal     varchar2(64);
    v_esperado varchar2(200);
  begin
    if p_clave is null or p_hash is null or p_hash not like c_formato || '%' then
      return false;
    end if;
    v_vueltas  := to_number(regexp_substr(p_hash, '^SHA512\$([0-9]+)\$', 1, 1, null, 1));
    v_sal      := regexp_substr(p_hash, '^SHA512\$[0-9]+\$([0-9a-f]+)\$', 1, 1, null, 1);
    v_esperado := regexp_substr(p_hash, '\$([0-9a-f]+)$', 1, 1, null, 1);
    if v_vueltas is null or v_sal is null or v_esperado is null then
      return false;
    end if;
    return calcular(v_sal, p_clave, v_vueltas) = v_esperado;
  exception when others then
    return false;
  end;

  procedure validar_politica(p_clave in varchar2) is
  begin
    if p_clave is null or length(p_clave) < 10 or length(p_clave) > 60
       or p_clave = lower(p_clave)      -- no tiene ninguna mayuscula
       or p_clave = upper(p_clave)      -- no tiene ninguna minuscula
       or regexp_instr(p_clave, '[0-9]') = 0 then
      raise_application_error(-20150,
        'La clave debe tener de 10 a 60 caracteres, con mayuscula, minuscula y numero');
    end if;
  end;

  procedure establecer_clave(p_id_usuario in number, p_clave in varchar2) is
    v_cantidad number;
  begin
    validar_politica(p_clave);
    update usuario
       set clave_hash = hash_clave(p_clave), intentos_fallidos = 0, fecha_modificacion = sysdate
     where id_usuario = p_id_usuario;
    v_cantidad := sql%rowcount;
    if v_cantidad = 0 then
      raise_application_error(-20151, 'El usuario no existe');
    end if;
  end;

  -- Registra el resultado del intento en su propia transaccion, para que el contador de
  -- intentos fallidos no se pierda aunque APEX deshaga la transaccion de la pagina de ingreso
  procedure registrar_resultado(p_id_usuario in number, p_exito in boolean) is
    pragma autonomous_transaction;
  begin
    if p_exito then
      update usuario set intentos_fallidos = 0, ultimo_acceso = sysdate where id_usuario = p_id_usuario;
    else
      update usuario set intentos_fallidos = intentos_fallidos + 1 where id_usuario = p_id_usuario;
    end if;
    commit;
  end;

  function autenticar(p_username in varchar2, p_password in varchar2) return boolean is
    v_id        usuario.id_usuario%type;
    v_hash      usuario.clave_hash%type;
    v_estado    usuario.estado%type;
    v_intentos  usuario.intentos_fallidos%type;
    v_correcta  boolean;
  begin
    begin
      select id_usuario, clave_hash, estado, intentos_fallidos
        into v_id, v_hash, v_estado, v_intentos
        from usuario where upper(nombre_usuario) = upper(trim(p_username));
    exception when no_data_found then
      -- Usuario inexistente: se hace el mismo trabajo que con uno real y se devuelve falso
      v_correcta := verificar_clave(p_password, hash_clave('Relleno-Sin-Usuario-1'));
      return false;
    end;

    -- Solo ingresa una cuenta ACTIVA, no bloqueada y con una clave real (el usuario de los procesos no)
    if v_estado <> 'ACTIVO' or v_intentos >= c_max_intentos or v_hash not like c_formato || '%' then
      return false;
    end if;

    v_correcta := verificar_clave(p_password, v_hash);
    registrar_resultado(v_id, v_correcta);
    return v_correcta;
  end;

  function id_usuario_de(p_nombre_usuario in varchar2) return number is
    v_id number;
  begin
    select id_usuario into v_id from usuario where upper(nombre_usuario) = upper(p_nombre_usuario);
    return v_id;
  exception when no_data_found then
    return null;
  end;

  function id_empresa_de(p_nombre_usuario in varchar2) return number is
    v_id number;
  begin
    select id_empresa into v_id from usuario where upper(nombre_usuario) = upper(p_nombre_usuario);
    return v_id;
  exception when no_data_found then
    return null;
  end;

  function tiene_permiso(p_nombre_usuario in varchar2, p_codigo_permiso in varchar2) return boolean is
    v_cantidad number;
  begin
    select count(*) into v_cantidad
      from usuario u
      join usuario_rol ur on ur.id_usuario = u.id_usuario
      join rol_permiso rp on rp.id_rol = ur.id_rol
      join permiso p on p.id_permiso = rp.id_permiso
     where upper(u.nombre_usuario) = upper(p_nombre_usuario)
       and u.estado = 'ACTIVO'
       and p.codigo = p_codigo_permiso;
    return v_cantidad > 0;
  end;
end pkg_seguridad;
/

show errors package pkg_seguridad
show errors package body pkg_seguridad

whenever sqlerror continue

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
