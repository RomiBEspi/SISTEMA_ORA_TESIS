-- =====================================================================
-- AGUATERA - M08: PKG_USUARIOS con la administracion de usuarios (CU-005)
-- Agrega CREAR_USUARIO_ADMINISTRATIVO, MODIFICAR_EMAIL, ASIGNAR_ROL, QUITAR_ROL y RESTABLECER_CLAVE.
-- Requiere M07 (clave temporal). Ejecutar como AGUATERA. Repetible: reemplaza el paquete completo. No cambia tablas.
-- Codigos de error nuevos: -20157 a -20166.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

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

  -- CU-001: alta publica de una solicitud de usuario (queda PENDIENTE hasta que se apruebe, CU-002).
  -- Usa la persona existente de esa cedula si no tiene cuenta; si no existe, la crea.
  procedure registrar_solicitud(p_id_empresa in number, p_nombre in varchar2, p_apellido in varchar2,
                                p_cedula in varchar2, p_telefono in varchar2, p_email in varchar2,
                                p_direccion in varchar2, p_nombre_usuario in varchar2, p_clave in varchar2,
                                p_id_usuario out number);
  -- CU-001: presenta (o vuelve a presentar, si fue rechazado) un documento de una solicitud pendiente.
  -- Se identifica con el usuario y la clave de la solicitud.
  procedure adjuntar_documento(p_nombre_usuario in varchar2, p_clave in varchar2, p_id_tipo_documento in number,
                               p_nombre_archivo in varchar2, p_tipo_mime in varchar2, p_archivo in blob);

  -- CU-005: alta de un usuario administrativo (empleado de la prestadora) sobre una persona ya registrada.
  -- Queda ACTIVO con el rol ADMINISTRADOR y una clave temporal que debe cambiar en su primer ingreso.
  procedure crear_usuario_administrativo(p_id_persona in number, p_nombre_usuario in varchar2, p_email in varchar2,
                                         p_id_actor in number, p_id_usuario out number, p_clave_temporal out varchar2);
  -- Corrige el correo del usuario (el nombre de usuario no se modifica)
  procedure modificar_email(p_id_usuario in number, p_email in varchar2, p_id_actor in number);
  -- Otorga o quita el rol administrativo (ADMINISTRADOR; ADMIN_PLATAFORMA en la prestadora de la plataforma)
  procedure asignar_rol(p_id_usuario in number, p_rol in varchar2, p_id_actor in number);
  procedure quitar_rol (p_id_usuario in number, p_rol in varchar2, p_id_actor in number);
  -- Genera una clave temporal nueva para un usuario que olvido la suya (la devuelve una sola vez)
  function  restablecer_clave(p_id_usuario in number, p_id_actor in number) return varchar2;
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

  procedure registrar_solicitud(p_id_empresa in number, p_nombre in varchar2, p_apellido in varchar2,
                                p_cedula in varchar2, p_telefono in varchar2, p_email in varchar2,
                                p_direccion in varchar2, p_nombre_usuario in varchar2, p_clave in varchar2,
                                p_id_usuario out number) is
    v_estado_emp  empresa.estado%type;
    v_es_sistema  empresa.es_sistema%type;
    v_cuenta      number;
    v_nombre      varchar2(100) := substr(trim(p_nombre), 1, 100);
    v_apellido    varchar2(100) := substr(trim(p_apellido), 1, 100);
    v_cedula      varchar2(20)  := trim(p_cedula);
    v_telefono    varchar2(30)  := trim(p_telefono);
    v_email       varchar2(120) := lower(trim(p_email));
    v_direccion   varchar2(250) := substr(trim(p_direccion), 1, 250);
    v_usuario     varchar2(60)  := trim(p_nombre_usuario);
    v_id_persona  number;
    v_estado_pers persona.estado%type;
    v_hash        varchar2(255);
  begin
    p_id_usuario := null;

    -- Prestadora: debe existir, estar activa, no ser la de la plataforma y tener una suscripcion vigente
    begin
      select estado, es_sistema into v_estado_emp, v_es_sistema from empresa where id_empresa = p_id_empresa;
    exception when no_data_found then
      raise_application_error(-20181, 'La prestadora no existe');
    end;
    select count(*) into v_cuenta from suscripcion where id_empresa = p_id_empresa and fecha_fin is null;
    if v_estado_emp <> 'ACTIVA' or v_es_sistema = 'S' or v_cuenta = 0 then
      raise_application_error(-20181, 'La prestadora no esta disponible para registrar usuarios');
    end if;

    -- Formato de los datos
    if v_nombre is null or v_apellido is null then
      raise_application_error(-20182, 'Complete el nombre y el apellido');
    end if;
    if v_cedula is null or not regexp_like(v_cedula, '^[0-9]{5,10}$') then
      raise_application_error(-20182, 'La cedula debe tener entre 5 y 10 digitos, sin puntos ni guiones');
    end if;
    if v_email is null and v_telefono is null then
      raise_application_error(-20182, 'Indique al menos un correo electronico o un telefono');
    end if;
    if v_email is not null and not regexp_like(v_email, '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$') then
      raise_application_error(-20182, 'El correo electronico no tiene un formato valido');
    end if;
    if v_telefono is not null and not regexp_like(v_telefono, '^[0-9+() -]{6,30}$') then
      raise_application_error(-20182, 'El telefono solo admite digitos, espacios y los signos + ( ) -');
    end if;
    if v_usuario is null or not regexp_like(v_usuario, '^[A-Za-z0-9._-]{4,30}$') then
      raise_application_error(-20182, 'El usuario debe tener entre 4 y 30 caracteres: letras, numeros, punto, guion o guion bajo');
    end if;
    if p_clave is null or length(p_clave) < 8 or length(p_clave) > 64 or upper(p_clave) = upper(v_usuario) then
      raise_application_error(-20182, 'La clave debe tener entre 8 y 64 caracteres y ser distinta del usuario');
    end if;

    -- Unicidad: el ingreso no distingue mayusculas
    select count(*) into v_cuenta from usuario where upper(nombre_usuario) = upper(v_usuario);
    if v_cuenta > 0 then
      raise_application_error(-20183, 'El nombre de usuario ya esta en uso');
    end if;

    -- Persona: se usa la existente de esa cedula (si no tiene cuenta) o se crea una nueva
    begin
      select id_persona, estado into v_id_persona, v_estado_pers
        from persona where id_empresa = p_id_empresa and cedula = v_cedula;
      if v_estado_pers <> 'ACTIVA' then
        raise_application_error(-20185, 'La persona esta inactiva: comuniquese con la prestadora');
      end if;
      select count(*) into v_cuenta from usuario where id_persona = v_id_persona;
      if v_cuenta > 0 then
        raise_application_error(-20184, 'Ya existe una cuenta para esa cedula en la prestadora');
      end if;
      -- Solo se completan los datos de contacto que faltaban; los existentes no se pisan
      update persona
         set email = coalesce(email, v_email), telefono = coalesce(telefono, v_telefono),
             direccion = coalesce(direccion, v_direccion), fecha_modificacion = sysdate
       where id_persona = v_id_persona;
    exception when no_data_found then
      insert into persona (id_empresa, nombre, apellido, cedula, telefono, email, direccion)
        values (p_id_empresa, v_nombre, v_apellido, v_cedula, v_telefono, v_email, v_direccion)
        returning id_persona into v_id_persona;
    end;

    v_hash := pkg_seguridad.hash_clave(p_clave);
    begin
      insert into usuario (id_empresa, id_persona, nombre_usuario, email, clave_hash, estado)
        values (p_id_empresa, v_id_persona, v_usuario, v_email, v_hash, 'PENDIENTE')
        returning id_usuario into p_id_usuario;
    exception when dup_val_on_index then
      raise_application_error(-20183, 'El nombre de usuario o la persona ya tienen una cuenta');
    end;
  end;

  procedure adjuntar_documento(p_nombre_usuario in varchar2, p_clave in varchar2, p_id_tipo_documento in number,
                               p_nombre_archivo in varchar2, p_tipo_mime in varchar2, p_archivo in blob) is
    c_max_bytes constant number := 5 * 1024 * 1024;
    v_id_usuario  usuario.id_usuario%type;
    v_id_empresa  usuario.id_empresa%type;
    v_hash        usuario.clave_hash%type;
    v_estado      usuario.estado%type;
    v_correcta    boolean;
    v_cuenta      number;
    v_cab         raw(4);
    v_formato_ok  boolean;
    v_nombre_arch varchar2(255);
    v_estado_doc  documento_usuario.estado%type;
    v_id_doc      documento_usuario.id_documento%type;
  begin
    -- Identificacion: el mismo mensaje si el usuario no existe o la clave no coincide
    begin
      select id_usuario, id_empresa, clave_hash, estado
        into v_id_usuario, v_id_empresa, v_hash, v_estado
        from usuario where upper(nombre_usuario) = upper(trim(p_nombre_usuario));
    exception when no_data_found then
      v_correcta := pkg_seguridad.verificar_clave(p_clave, pkg_seguridad.hash_clave('Relleno-Sin-Usuario-1'));
      raise_application_error(-20186, 'Usuario o clave incorrectos');
    end;
    if v_hash not like 'SHA512$%' or not pkg_seguridad.verificar_clave(p_clave, v_hash) then
      raise_application_error(-20186, 'Usuario o clave incorrectos');
    end if;
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20187, 'Solo se presentan documentos mientras la solicitud esta pendiente');
    end if;

    select count(*) into v_cuenta from tipo_documento
     where id_tipo_documento = p_id_tipo_documento and id_empresa = v_id_empresa and estado = 'ACTIVO';
    if v_cuenta = 0 then
      raise_application_error(-20188, 'El tipo de documento no corresponde a la prestadora');
    end if;

    -- Archivo: tamano, tipo declarado y contenido real (los primeros bytes) deben coincidir
    if p_archivo is null or dbms_lob.getlength(p_archivo) = 0 or dbms_lob.getlength(p_archivo) > c_max_bytes then
      raise_application_error(-20189, 'El archivo debe pesar entre 1 byte y 5 MB');
    end if;
    v_cab := dbms_lob.substr(p_archivo, 4, 1);
    v_formato_ok :=
         (p_tipo_mime = 'application/pdf' and v_cab = utl_raw.cast_to_raw('%PDF'))
      or (p_tipo_mime = 'image/jpeg'      and substr(rawtohex(v_cab), 1, 6) = 'FFD8FF')
      or (p_tipo_mime = 'image/png'       and rawtohex(v_cab) = '89504E47');
    if v_formato_ok is null or not v_formato_ok then
      raise_application_error(-20189, 'Solo se admiten archivos PDF, JPG o PNG validos');
    end if;
    v_nombre_arch := coalesce(regexp_replace(substr(trim(p_nombre_archivo), 1, 255), '[^A-Za-z0-9._ -]', '_'), 'documento');

    -- Un documento por tipo: se reemplaza el presentado o rechazado, nunca el aprobado
    begin
      select id_documento, estado into v_id_doc, v_estado_doc
        from documento_usuario where id_usuario = v_id_usuario and id_tipo_documento = p_id_tipo_documento;
      if v_estado_doc = 'APROBADO' then
        raise_application_error(-20190, 'Ese documento ya fue aprobado y no se puede reemplazar');
      end if;
      update documento_usuario
         set nombre_archivo = v_nombre_arch, tipo_mime = p_tipo_mime, archivo = p_archivo,
             estado = 'PRESENTADO', motivo_rechazo = null, id_usuario_revisor = null,
             fecha_revision = null, fecha_presentacion = sysdate
       where id_documento = v_id_doc;
    exception when no_data_found then
      insert into documento_usuario (id_empresa, id_usuario, id_tipo_documento, nombre_archivo, tipo_mime, archivo)
        values (v_id_empresa, v_id_usuario, p_id_tipo_documento, v_nombre_arch, p_tipo_mime, p_archivo);
    end;
  end;

  -- ---------------------------------------------------------------- CU-005: administracion de usuarios
  -- Prestadora del actor (debe existir y estar ACTIVO) y si es la prestadora de la plataforma
  procedure datos_actor(p_id_actor in number, p_id_empresa out number, p_es_sistema out varchar2) is
  begin
    select u.id_empresa, e.es_sistema into p_id_empresa, p_es_sistema
      from usuario u join empresa e on e.id_empresa = u.id_empresa
     where u.id_usuario = p_id_actor and u.estado = 'ACTIVO';
  exception when no_data_found then
    raise_application_error(-20162, 'El usuario que actua no existe o no esta activo');
  end;

  -- Rol que ese actor puede otorgar o quitar
  function rol_gestionable(p_rol in varchar2, p_es_sistema in varchar2) return number is
    v_id_rol number;
  begin
    if upper(trim(p_rol)) <> case when p_es_sistema = 'S' then 'ADMIN_PLATAFORMA' else 'ADMINISTRADOR' end then
      raise_application_error(-20161, 'Ese rol no se asigna aqui. USUARIO_FINAL se asigna al aprobar la solicitud');
    end if;
    select id_rol into v_id_rol from rol where nombre = upper(trim(p_rol));
    return v_id_rol;
  exception when no_data_found then
    raise_application_error(-20161, 'El rol no existe');
  end;

  -- Bloquea al usuario y comprueba que sea de la prestadora del actor
  procedure cargar_usuario_de_actor(p_id_usuario in number, p_id_empresa_actor in number,
                                    p_estado out varchar2) is
    v_empresa number;
  begin
    select id_empresa, estado into v_empresa, p_estado from usuario where id_usuario = p_id_usuario for update;
    if v_empresa <> p_id_empresa_actor then
      raise_application_error(-20162, 'El usuario no es de la prestadora de quien actua');
    end if;
  exception when no_data_found then
    raise_application_error(-20162, 'El usuario no existe');
  end;

  procedure validar_email_usuario(p_email in varchar2) is
  begin
    if p_email is not null and not regexp_like(p_email, '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$') then
      raise_application_error(-20159, 'El correo electronico no tiene un formato valido');
    end if;
  end;

  procedure crear_usuario_administrativo(p_id_persona in number, p_nombre_usuario in varchar2, p_email in varchar2,
                                         p_id_actor in number, p_id_usuario out number, p_clave_temporal out varchar2) is
    v_empresa  number;
    v_sistema  varchar2(1);
    v_estado   persona.estado%type;
    v_email_p  persona.email%type;
    v_nombre   varchar2(60) := trim(p_nombre_usuario);
    v_email    varchar2(120);
    v_id_rol   number;
    v_n        number;
  begin
    datos_actor(p_id_actor, v_empresa, v_sistema);
    begin
      select estado, email into v_estado, v_email_p
        from persona where id_persona = p_id_persona and id_empresa = v_empresa for update;
    exception when no_data_found then
      raise_application_error(-20157, 'La persona no existe en la prestadora');
    end;
    if v_estado <> 'ACTIVA' then
      raise_application_error(-20157, 'La persona esta inactiva: reactivela primero');
    end if;
    select count(*) into v_n from usuario where id_persona = p_id_persona;
    if v_n > 0 then
      raise_application_error(-20158, 'La persona ya tiene un usuario');
    end if;
    if v_nombre is null or not regexp_like(v_nombre, '^[A-Za-z0-9._-]{4,30}$') then
      raise_application_error(-20159, 'El usuario debe tener entre 4 y 30 caracteres: letras, numeros, punto, guion o guion bajo');
    end if;
    v_email := lower(trim(nvl(p_email, v_email_p)));
    validar_email_usuario(v_email);
    select count(*) into v_n from usuario where upper(nombre_usuario) = upper(v_nombre);
    if v_n > 0 then
      raise_application_error(-20160, 'Ese nombre de usuario ya existe');
    end if;
    v_id_rol := rol_gestionable(case when v_sistema = 'S' then 'ADMIN_PLATAFORMA' else 'ADMINISTRADOR' end, v_sistema);
    begin
      -- La clave definitiva es la temporal que se asigna a continuacion; esta es solo un relleno
      insert into usuario (id_empresa, id_persona, nombre_usuario, email, clave_hash, estado)
      values (v_empresa, p_id_persona, v_nombre, v_email,
              pkg_seguridad.hash_clave('Relleno-' || sys_guid() || '-Aa1'), 'ACTIVO')
      returning id_usuario into p_id_usuario;
    exception when dup_val_on_index then
      raise_application_error(-20160, 'Ese nombre de usuario ya existe');
    end;
    insert into usuario_rol (id_usuario, id_rol) values (p_id_usuario, v_id_rol);
    p_clave_temporal := pkg_seguridad.asignar_clave_temporal(p_id_usuario, p_id_actor);
  end;

  procedure modificar_email(p_id_usuario in number, p_email in varchar2, p_id_actor in number) is
    v_empresa number;
    v_sistema varchar2(1);
    v_estado  usuario.estado%type;
    v_email   varchar2(120) := lower(trim(p_email));
  begin
    datos_actor(p_id_actor, v_empresa, v_sistema);
    cargar_usuario_de_actor(p_id_usuario, v_empresa, v_estado);
    validar_email_usuario(v_email);
    update usuario set email = v_email, fecha_modificacion = sysdate where id_usuario = p_id_usuario;
  end;

  procedure asignar_rol(p_id_usuario in number, p_rol in varchar2, p_id_actor in number) is
    v_empresa number;
    v_sistema varchar2(1);
    v_estado  usuario.estado%type;
    v_id_rol  number;
    v_n       number;
  begin
    datos_actor(p_id_actor, v_empresa, v_sistema);
    v_id_rol := rol_gestionable(p_rol, v_sistema);
    cargar_usuario_de_actor(p_id_usuario, v_empresa, v_estado);
    if v_estado <> 'ACTIVO' then
      raise_application_error(-20165, 'Solo se asigna un rol administrativo a un usuario ACTIVO (estado actual: ' || v_estado || ')');
    end if;
    select count(*) into v_n from usuario_rol where id_usuario = p_id_usuario and id_rol = v_id_rol;
    if v_n > 0 then
      raise_application_error(-20166, 'El usuario ya tiene ese rol');
    end if;
    insert into usuario_rol (id_usuario, id_rol) values (p_id_usuario, v_id_rol);
  end;

  procedure quitar_rol(p_id_usuario in number, p_rol in varchar2, p_id_actor in number) is
    v_empresa number;
    v_sistema varchar2(1);
    v_estado  usuario.estado%type;
    v_id_rol  number;
    v_n       number;
  begin
    datos_actor(p_id_actor, v_empresa, v_sistema);
    v_id_rol := rol_gestionable(p_rol, v_sistema);
    cargar_usuario_de_actor(p_id_usuario, v_empresa, v_estado);
    if p_id_usuario = p_id_actor then
      raise_application_error(-20163, 'No puede quitarse a si mismo el rol administrativo');
    end if;
    select count(*) into v_n from usuario_rol where id_usuario = p_id_usuario and id_rol = v_id_rol;
    if v_n = 0 then
      raise_application_error(-20166, 'El usuario no tiene ese rol');
    end if;
    -- La prestadora no puede quedarse sin ningun usuario activo con ese rol
    select count(*) into v_n
      from usuario_rol ur join usuario u on u.id_usuario = ur.id_usuario
     where ur.id_rol = v_id_rol and u.id_empresa = v_empresa and u.estado = 'ACTIVO'
       and u.id_usuario <> p_id_usuario;
    if v_n = 0 then
      raise_application_error(-20164, 'Es el ultimo usuario activo con ese rol: la prestadora no puede quedarse sin administrador');
    end if;
    delete from usuario_rol where id_usuario = p_id_usuario and id_rol = v_id_rol;
  end;

  function restablecer_clave(p_id_usuario in number, p_id_actor in number) return varchar2 is
  begin
    return pkg_seguridad.asignar_clave_temporal(p_id_usuario, p_id_actor);
  end;
end pkg_usuarios;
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
select object_type, status, count(*) as cantidad
  from user_objects where object_name = 'PKG_USUARIOS' group by object_type, status;
select count(*) as procedimientos_de_pkg_usuarios from user_procedures
 where object_name = 'PKG_USUARIOS' and procedure_name is not null;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
