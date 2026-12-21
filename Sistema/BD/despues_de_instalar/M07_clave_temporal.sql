-- =====================================================================
-- AGUATERA - M07: clave temporal y cambio obligatorio de clave (CU-005)
-- Agrega USUARIO.DEBE_CAMBIAR_CLAVE (S/N, por defecto N), la audita y amplia PKG_SEGURIDAD con
-- ASIGNAR_CLAVE_TEMPORAL, CAMBIAR_CLAVE y DEBE_CAMBIAR_CLAVE. Ejecutar como AGUATERA. Repetible.
-- Los usuarios existentes quedan en 'N': no se les pide cambiar la clave.
-- Codigos de error nuevos: -20153 a -20156.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_n number;
begin
  select count(*) into v_n from user_tab_columns where table_name = 'USUARIO' and column_name = 'DEBE_CAMBIAR_CLAVE';
  if v_n = 0 then
    execute immediate q'[alter table usuario add (debe_cambiar_clave char(1) default 'N' not null
      constraint ck_usuario_cambiar_clave check (debe_cambiar_clave in ('S','N')))]';
    dbms_output.put_line('Columna USUARIO.DEBE_CAMBIAR_CLAVE agregada');
  else
    dbms_output.put_line('La columna USUARIO.DEBE_CAMBIAR_CLAVE ya existia');
  end if;
end;
/

comment on column usuario.debe_cambiar_clave is 'S = el usuario debe cambiar su clave en el proximo ingreso (se asigna con una clave temporal).';

-- Trigger de auditoria de USUARIO con la columna nueva
create or replace trigger trg_aud_usuario
after insert or update or delete on usuario
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'INSERT', 'Alta del registro', null,
      'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_persona=' || fn_aud_num(:new.id_persona) || '; ' ||
        'nombre_usuario=' || :new.nombre_usuario || '; ' ||
        'email=' || :new.email || '; ' ||
        'clave_hash=' || '***' || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'debe_cambiar_clave=' || :new.debe_cambiar_clave,
      null, :new.id_usuario);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'USUARIO', fn_aud_num(:old.id_usuario), 'DELETE', 'Baja del registro',
      'id_usuario=' || fn_aud_num(:old.id_usuario) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'id_persona=' || fn_aud_num(:old.id_persona) || '; ' ||
        'nombre_usuario=' || :old.nombre_usuario || '; ' ||
        'email=' || :old.email || '; ' ||
        'clave_hash=' || '***' || '; ' ||
        'estado=' || :old.estado || '; ' ||
        'debe_cambiar_clave=' || :old.debe_cambiar_clave,
      null, null, :old.id_usuario);
  else
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), null, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, :new.id_usuario);
    end if;
    if (:old.id_persona <> :new.id_persona or (:old.id_persona is null and :new.id_persona is not null) or (:old.id_persona is not null and :new.id_persona is null)) then
      pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'UPDATE', 'id_persona',
        fn_aud_num(:old.id_persona), fn_aud_num(:new.id_persona), null, :new.id_usuario);
    end if;
    if (:old.nombre_usuario <> :new.nombre_usuario or (:old.nombre_usuario is null and :new.nombre_usuario is not null) or (:old.nombre_usuario is not null and :new.nombre_usuario is null)) then
      pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'UPDATE', 'nombre_usuario',
        :old.nombre_usuario, :new.nombre_usuario, null, :new.id_usuario);
    end if;
    if (:old.email <> :new.email or (:old.email is null and :new.email is not null) or (:old.email is not null and :new.email is null)) then
      pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'UPDATE', 'email',
        :old.email, :new.email, null, :new.id_usuario);
    end if;
    if (:old.clave_hash <> :new.clave_hash or (:old.clave_hash is null and :new.clave_hash is not null) or (:old.clave_hash is not null and :new.clave_hash is null)) then
      pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'UPDATE', 'clave_hash',
        '***', '***', null, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, :new.id_usuario);
    end if;
    if (:old.debe_cambiar_clave <> :new.debe_cambiar_clave or (:old.debe_cambiar_clave is null and :new.debe_cambiar_clave is not null) or (:old.debe_cambiar_clave is not null and :new.debe_cambiar_clave is null)) then
      pr_auditar(:new.id_empresa, 'USUARIO', fn_aud_num(:new.id_usuario), 'UPDATE', 'debe_cambiar_clave',
        :old.debe_cambiar_clave, :new.debe_cambiar_clave, null, :new.id_usuario);
    end if;
  end if;
end;
/

show errors

-- PKG_SEGURIDAD (especificacion y cuerpo)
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

  -- Clave temporal: la genera el sistema, se muestra una sola vez a quien la entrega y obliga al
  -- usuario a cambiarla en su primer ingreso. Devuelve la clave en claro (no se guarda en ningun lado).
  function  asignar_clave_temporal(p_id_usuario in number, p_id_actor in number) return varchar2;
  -- El propio usuario cambia su clave (verifica la actual y aplica la politica). Quita la marca de cambio obligatorio.
  procedure cambiar_clave(p_id_usuario in number, p_clave_actual in varchar2, p_clave_nueva in varchar2);
  -- 'S' si el usuario debe cambiar su clave antes de usar el sistema
  function  debe_cambiar_clave(p_nombre_usuario in varchar2) return varchar2;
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
       set clave_hash = hash_clave(p_clave), intentos_fallidos = 0, debe_cambiar_clave = 'N', fecha_modificacion = sysdate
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

  -- Clave aleatoria de 14 caracteres (sin letras ni numeros ambiguos) con mayuscula, minuscula y numero
  function generar_clave return varchar2 is
    c_mayus  constant varchar2(24) := 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    c_minus  constant varchar2(30) := 'abcdefghijkmnopqrstuvwxyz';
    c_todo   constant varchar2(60) := 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    v_bytes  raw(64);
    v_clave  varchar2(14);
    v_pos    pls_integer;
  begin
    select standard_hash(sys_guid() || to_char(systimestamp, 'FF9') || dbms_random.value || dbms_random.value, 'SHA512')
      into v_bytes from dual;
    for v_i in 1 .. 14 loop
      v_pos := utl_raw.cast_to_binary_integer(utl_raw.substr(v_bytes, v_i * 2 - 1, 2)) ;
      v_pos := mod(abs(v_pos), case when v_i = 1 then 24 when v_i = 2 then 25 when v_i = 3 then 8 else 57 end) + 1;
      v_clave := v_clave || case
        when v_i = 1 then substr(c_mayus, v_pos, 1)
        when v_i = 2 then substr(c_minus, v_pos, 1)
        when v_i = 3 then substr('23456789', v_pos, 1)
        else substr(c_todo, v_pos, 1) end;
    end loop;
    return v_clave;
  end;

  function asignar_clave_temporal(p_id_usuario in number, p_id_actor in number) return varchar2 is
    v_empresa_actor  number;
    v_empresa_user   number;
    v_estado         usuario.estado%type;
    v_clave          varchar2(14);
  begin
    begin
      select id_empresa into v_empresa_actor from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    exception when no_data_found then
      raise_application_error(-20155, 'El usuario que actua no existe o no esta activo');
    end;
    begin
      select id_empresa, estado into v_empresa_user, v_estado
        from usuario where id_usuario = p_id_usuario for update;
    exception when no_data_found then
      raise_application_error(-20151, 'El usuario no existe');
    end;
    if v_empresa_user <> v_empresa_actor then
      raise_application_error(-20155, 'El usuario no es de la prestadora de quien actua');
    end if;
    if v_estado <> 'ACTIVO' then
      raise_application_error(-20156, 'Solo se asigna una clave temporal a un usuario ACTIVO (estado actual: ' || v_estado || ')');
    end if;
    v_clave := generar_clave;
    validar_politica(v_clave);
    update usuario
       set clave_hash = hash_clave(v_clave), intentos_fallidos = 0, debe_cambiar_clave = 'S', fecha_modificacion = sysdate
     where id_usuario = p_id_usuario;
    return v_clave;
  end;

  procedure cambiar_clave(p_id_usuario in number, p_clave_actual in varchar2, p_clave_nueva in varchar2) is
    v_hash usuario.clave_hash%type;
  begin
    begin
      select clave_hash into v_hash from usuario where id_usuario = p_id_usuario and estado = 'ACTIVO' for update;
    exception when no_data_found then
      raise_application_error(-20151, 'El usuario no existe o no esta activo');
    end;
    if v_hash not like c_formato || '%' or not verificar_clave(p_clave_actual, v_hash) then
      raise_application_error(-20153, 'La clave actual no es correcta');
    end if;
    if p_clave_nueva = p_clave_actual then
      raise_application_error(-20154, 'La clave nueva debe ser distinta de la actual');
    end if;
    validar_politica(p_clave_nueva);
    update usuario
       set clave_hash = hash_clave(p_clave_nueva), intentos_fallidos = 0, debe_cambiar_clave = 'N', fecha_modificacion = sysdate
     where id_usuario = p_id_usuario;
  end;

  function debe_cambiar_clave(p_nombre_usuario in varchar2) return varchar2 is
    v_marca varchar2(1);
  begin
    select debe_cambiar_clave into v_marca from usuario where upper(nombre_usuario) = upper(p_nombre_usuario);
    return v_marca;
  exception when no_data_found then
    return 'N';
  end;
end pkg_seguridad;
/

show errors

-- Recompila lo que dependa del paquete (vistas, otros cuerpos)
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
select count(*) as usuarios_con_marca_s from usuario where debe_cambiar_clave = 'S';
select count(*) as usuarios_total from usuario;
select object_name, object_type, status from user_objects
 where object_name in ('PKG_SEGURIDAD', 'TRG_AUD_USUARIO') order by 1, 2;
select count(*) as procedimientos_de_pkg_seguridad from user_procedures
 where object_name = 'PKG_SEGURIDAD' and procedure_name is not null;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
