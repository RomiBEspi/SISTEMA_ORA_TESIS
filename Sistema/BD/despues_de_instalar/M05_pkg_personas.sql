-- =====================================================================
-- AGUATERA - M05: PKG_PERSONAS (CU-006: registra y mantiene personas)
-- Ejecutar como AGUATERA. Repetible (reemplaza el paquete). No cambia tablas.
-- Reglas: la cedula no se edita junto con los demas datos; se completa o se corrige con
-- CORREGIR_CEDULA (motivo obligatorio y registro propio en la auditoria).
-- Codigos de error: -20191 a -20198.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_personas as
  -- Registra una persona ACTIVA en la prestadora del actor. Devuelve su id_persona.
  function crear_persona(
    p_nombre    in varchar2,
    p_apellido  in varchar2,
    p_cedula    in varchar2,
    p_telefono  in varchar2,
    p_email     in varchar2,
    p_direccion in varchar2,
    p_id_actor  in number) return number;

  -- Modifica nombre, apellido y datos de contacto. NO modifica la cedula.
  procedure modificar_persona(
    p_id_persona in number,
    p_nombre     in varchar2,
    p_apellido   in varchar2,
    p_telefono   in varchar2,
    p_email      in varchar2,
    p_direccion  in varchar2,
    p_id_actor   in number);

  -- Completa la cedula (si no tenia) o la corrige (si ya tenia: el motivo es obligatorio)
  procedure corregir_cedula(
    p_id_persona in number,
    p_cedula     in varchar2,
    p_motivo     in varchar2,
    p_id_actor   in number);

  -- ACTIVA -> INACTIVA, si no tiene conexiones PENDIENTES o ACTIVAS ni un usuario PENDIENTE o ACTIVO
  procedure inactivar_persona(p_id_persona in number, p_id_actor in number);

  -- INACTIVA -> ACTIVA
  procedure reactivar_persona(p_id_persona in number, p_id_actor in number);
end pkg_personas;
/

create or replace package body pkg_personas as

  -- Prestadora del actor; el actor debe existir y estar ACTIVO
  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception
    when no_data_found then
      raise_application_error(-20191, 'El usuario que actua no existe o no esta activo');
  end;

  -- Bloquea la persona y comprueba que sea de la prestadora del actor
  procedure cargar_persona(p_id_persona in number, p_id_actor in number,
                           p_id_empresa out number, p_estado out varchar2, p_cedula out varchar2) is
    v_empresa_actor number;
  begin
    begin
      select id_empresa, estado, cedula into p_id_empresa, p_estado, p_cedula
        from persona where id_persona = p_id_persona for update;
    exception
      when no_data_found then
        raise_application_error(-20192, 'La persona no existe');
    end;
    v_empresa_actor := empresa_del_actor(p_id_actor);
    if v_empresa_actor <> p_id_empresa then
      raise_application_error(-20193, 'La persona no es de la prestadora del usuario que actua');
    end if;
  end;

  -- Validaciones de formato (las mismas que el registro publico, CU-001)
  procedure validar_contacto(p_telefono in varchar2, p_email in varchar2) is
  begin
    if p_email is not null and not regexp_like(p_email, '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$') then
      raise_application_error(-20194, 'El correo electronico no tiene un formato valido');
    end if;
    if p_telefono is not null and not regexp_like(p_telefono, '^[0-9+() -]{6,30}$') then
      raise_application_error(-20194, 'El telefono solo admite digitos, espacios y los signos + ( ) -');
    end if;
  end;

  procedure validar_cedula(p_cedula in varchar2) is
  begin
    if p_cedula is null or not regexp_like(p_cedula, '^[0-9]{5,10}$') then
      raise_application_error(-20194, 'La cedula debe tener entre 5 y 10 digitos, sin puntos ni guiones');
    end if;
  end;

  -- La cedula no puede estar en otra persona de la misma prestadora
  procedure validar_cedula_libre(p_id_empresa in number, p_cedula in varchar2, p_id_persona in number) is
    v_n number;
  begin
    select count(*) into v_n from persona
     where id_empresa = p_id_empresa and cedula = p_cedula
       and (p_id_persona is null or id_persona <> p_id_persona);
    if v_n > 0 then
      raise_application_error(-20195, 'Ya existe una persona con esa cedula en la prestadora');
    end if;
  end;

  function crear_persona(
    p_nombre    in varchar2,
    p_apellido  in varchar2,
    p_cedula    in varchar2,
    p_telefono  in varchar2,
    p_email     in varchar2,
    p_direccion in varchar2,
    p_id_actor  in number) return number is
    v_id_empresa number;
    v_cedula     varchar2(20) := trim(p_cedula);
    v_telefono   varchar2(30) := trim(p_telefono);
    v_email      varchar2(120) := lower(trim(p_email));
    v_id         number;
  begin
    v_id_empresa := empresa_del_actor(p_id_actor);
    if trim(p_nombre) is null or trim(p_apellido) is null then
      raise_application_error(-20194, 'Complete el nombre y el apellido');
    end if;
    validar_cedula(v_cedula);
    validar_contacto(v_telefono, v_email);
    validar_cedula_libre(v_id_empresa, v_cedula, null);
    begin
      insert into persona (id_empresa, nombre, apellido, cedula, telefono, email, direccion)
      values (v_id_empresa, substr(trim(p_nombre), 1, 100), substr(trim(p_apellido), 1, 100), v_cedula,
              v_telefono, v_email, substr(trim(p_direccion), 1, 250))
      returning id_persona into v_id;
    exception
      when dup_val_on_index then
        raise_application_error(-20195, 'Ya existe una persona con esa cedula en la prestadora');
    end;
    return v_id;
  end;

  procedure modificar_persona(
    p_id_persona in number,
    p_nombre     in varchar2,
    p_apellido   in varchar2,
    p_telefono   in varchar2,
    p_email      in varchar2,
    p_direccion  in varchar2,
    p_id_actor   in number) is
    v_id_empresa number;
    v_estado     persona.estado%type;
    v_cedula     persona.cedula%type;
    v_telefono   varchar2(30) := trim(p_telefono);
    v_email      varchar2(120) := lower(trim(p_email));
  begin
    cargar_persona(p_id_persona, p_id_actor, v_id_empresa, v_estado, v_cedula);
    if v_estado = 'INACTIVA' then
      raise_application_error(-20196, 'Una persona inactiva no se modifica: reactivela primero');
    end if;
    if trim(p_nombre) is null or trim(p_apellido) is null then
      raise_application_error(-20194, 'Complete el nombre y el apellido');
    end if;
    validar_contacto(v_telefono, v_email);
    update persona
       set nombre    = substr(trim(p_nombre), 1, 100),
           apellido  = substr(trim(p_apellido), 1, 100),
           telefono  = v_telefono,
           email     = v_email,
           direccion = substr(trim(p_direccion), 1, 250),
           fecha_modificacion = sysdate
     where id_persona = p_id_persona;
  end;

  procedure corregir_cedula(
    p_id_persona in number,
    p_cedula     in varchar2,
    p_motivo     in varchar2,
    p_id_actor   in number) is
    v_id_empresa number;
    v_estado     persona.estado%type;
    v_anterior   persona.cedula%type;
    v_cedula     varchar2(20) := trim(p_cedula);
  begin
    cargar_persona(p_id_persona, p_id_actor, v_id_empresa, v_estado, v_anterior);
    if v_estado = 'INACTIVA' then
      raise_application_error(-20196, 'Una persona inactiva no se modifica: reactivela primero');
    end if;
    validar_cedula(v_cedula);
    if v_anterior is not null and v_anterior = v_cedula then
      raise_application_error(-20194, 'La cedula indicada es la misma que ya tiene la persona');
    end if;
    if v_anterior is not null and nvl(length(trim(p_motivo)), 0) < 10 then
      raise_application_error(-20198, 'Para corregir una cedula ya cargada indique el motivo (al menos 10 caracteres)');
    end if;
    validar_cedula_libre(v_id_empresa, v_cedula, p_id_persona);
    update persona set cedula = v_cedula, fecha_modificacion = sysdate where id_persona = p_id_persona;
    -- El trigger de auditoria ya registra el cambio de cedula; este registro agrega el motivo
    if v_anterior is not null then
      pr_auditar(v_id_empresa, 'PERSONA', to_char(p_id_persona), 'CORRECCION_CEDULA', 'cedula',
                 v_anterior, v_cedula, trim(p_motivo), p_id_actor);
    end if;
  exception
    when dup_val_on_index then
      raise_application_error(-20195, 'Ya existe una persona con esa cedula en la prestadora');
  end;

  procedure inactivar_persona(p_id_persona in number, p_id_actor in number) is
    v_id_empresa number;
    v_estado     persona.estado%type;
    v_cedula     persona.cedula%type;
    v_n          number;
  begin
    cargar_persona(p_id_persona, p_id_actor, v_id_empresa, v_estado, v_cedula);
    if v_estado <> 'ACTIVA' then
      raise_application_error(-20196, 'Solo se inactiva una persona ACTIVA (estado actual: ' || v_estado || ')');
    end if;
    select count(*) into v_n from conexion
     where id_persona = p_id_persona and id_empresa = v_id_empresa and estado in ('PENDIENTE', 'ACTIVA');
    if v_n > 0 then
      raise_application_error(-20197, 'La persona tiene ' || v_n || ' conexion(es) pendiente(s) o activa(s): inactivelas primero');
    end if;
    select count(*) into v_n from usuario
     where id_persona = p_id_persona and id_empresa = v_id_empresa and estado in ('PENDIENTE', 'ACTIVO');
    if v_n > 0 then
      raise_application_error(-20197, 'La persona tiene un usuario pendiente o activo: desactivelo primero');
    end if;
    update persona set estado = 'INACTIVA', fecha_modificacion = sysdate where id_persona = p_id_persona;
  end;

  procedure reactivar_persona(p_id_persona in number, p_id_actor in number) is
    v_id_empresa number;
    v_estado     persona.estado%type;
    v_cedula     persona.cedula%type;
  begin
    cargar_persona(p_id_persona, p_id_actor, v_id_empresa, v_estado, v_cedula);
    if v_estado <> 'INACTIVA' then
      raise_application_error(-20196, 'Solo se reactiva una persona INACTIVA (estado actual: ' || v_estado || ')');
    end if;
    update persona set estado = 'ACTIVA', fecha_modificacion = sysdate where id_persona = p_id_persona;
  end;
end pkg_personas;
/

show errors

prompt === Verificacion ===
select object_type, status, count(*) as cantidad
  from user_objects where object_name = 'PKG_PERSONAS' group by object_type, status;
select count(*) as procedimientos_de_pkg_personas from user_procedures
 where object_name = 'PKG_PERSONAS' and procedure_name is not null;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
