-- =====================================================================
-- AGUATERA - M04: PKG_SEGURIDAD.AUTENTICAR avisa el estado de la cuenta (pendiente o desactivada)
-- Solo cuando la clave es correcta; con clave incorrecta se mantiene el mensaje generico.
-- Ejecutar como AGUATERA, en la base donde el esquema ya esta instalado. Repetible. Cambia solo el cuerpo del paquete.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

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

    -- El usuario de los procesos no tiene una clave real: nunca ingresa
    if v_hash not like c_formato || '%' then
      return false;
    end if;

    -- Cuenta pendiente o desactivada: no ingresa. Solo si la clave es correcta se le explica el motivo
    -- (quien no conoce la clave sigue viendo el mensaje generico). Se verifica la clave en ambos casos,
    -- asi la demora no delata el estado de la cuenta.
    if v_estado in ('PENDIENTE', 'DESACTIVADO') then
      v_correcta := verificar_clave(p_password, v_hash);
      if v_correcta then
        begin
          apex_util.set_custom_auth_status(case v_estado
            when 'PENDIENTE' then 'Tu cuenta esta pendiente de aprobacion. La prestadora te avisara cuando este habilitada.'
            else 'Tu cuenta esta desactivada. Comunicate con la prestadora.' end);
        exception when others then
          null;  -- fuera de una sesion APEX (pruebas desde SQL) no hay donde mostrarlo
        end;
      end if;
      return false;
    end if;

    -- Solo ingresa una cuenta ACTIVA y no bloqueada
    if v_estado <> 'ACTIVO' or v_intentos >= c_max_intentos then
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

show errors

begin
  for r in (select object_type, object_name from user_objects where status <> 'VALID'
             order by decode(object_type,'PACKAGE',1,'PACKAGE BODY',2,3)) loop
    begin
      execute immediate 'alter '||replace(r.object_type,' BODY','')||' '||r.object_name||' compile'||case when r.object_type like '% BODY' then ' body' end;
    exception when others then dbms_output.put_line('FALLO al recompilar '||r.object_name||': '||sqlerrm); end;
  end loop;
end;
/

prompt === Verificacion ===
select object_type, status from user_objects where object_name = 'PKG_SEGURIDAD' order by object_type;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
