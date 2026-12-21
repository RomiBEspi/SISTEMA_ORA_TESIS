-- =====================================================================
-- AGUATERA - Archivo 06: auditoria automatica
-- Ejecutar despues del archivo 05 (necesita el usuario del sistema y la empresa
-- de la plataforma, que crea el 04). Instala:
--   - las funciones y el procedimiento de auditoria (quien cambio y con que valores)
--   - un trigger por tabla critica que registra cada cambio en AUDITORIA_APLICATIVO
--     (31 triggers generados por generar_auditoria.py a partir del esquema)
--   - la auditoria de la base: cada create, alter y drop del esquema queda en AUDITORIA_DB
-- Si cambia el esquema, volver a generar los triggers con generar_auditoria.py.
-- Las claves nunca se registran: solo consta que cambiaron (***).
-- =====================================================================

set define off
set sqlblanklines on

-- ---------------------------------------------------------------------
-- Funciones y procedimiento de auditoria
-- ---------------------------------------------------------------------

create or replace function fn_aud_num(p number) return varchar2
is
begin
  return rtrim(to_char(p, 'FM99999999999999990.999999', 'NLS_NUMERIC_CHARACTERS=''.,'''), '.');
end;
/

create or replace function fn_aud_fecha(p date) return varchar2
is
begin
  return to_char(p, 'YYYY-MM-DD HH24:MI:SS');
end;
/

create or replace function fn_aud_ts(p timestamp) return varchar2
is
begin
  return to_char(p, 'YYYY-MM-DD HH24:MI:SS.FF3');
end;
/

create or replace function fn_empresa_sistema return number
is
  pragma autonomous_transaction;
  v_id number;
begin
  select min(id_empresa) into v_id from empresa where es_sistema = 'S';
  rollback;
  return v_id;
end;
/

create or replace function fn_empresa_de_usuario(p_id_usuario number) return number
is
  v_id number;
begin
  select id_empresa into v_id from usuario where id_usuario = p_id_usuario;
  return v_id;
exception
  when no_data_found then
    return fn_empresa_sistema;
end;
/

create or replace function fn_actor_auditoria(p_id_empresa number, p_respaldo number default null)
return number
is
  pragma autonomous_transaction;
  v_ident   varchar2(400) := sys_context('USERENV', 'CLIENT_IDENTIFIER');
  v_apex    varchar2(400) := sys_context('APEX$SESSION', 'APP_USER');
  v_nombre  varchar2(200);
  v_id      number;
begin
  v_nombre := coalesce(v_apex, regexp_substr(v_ident, '^[^:]+'));

  if v_nombre is not null then
    select min(id_usuario) into v_id from usuario where upper(nombre_usuario) = upper(v_nombre);
  end if;

  if v_id is null then
    select min(u.id_usuario) into v_id
      from usuario u join empresa e on e.id_empresa = u.id_empresa
     where e.es_sistema = 'S' and u.nombre_usuario = 'proceso_sistema';
  end if;

  rollback;
  return coalesce(v_id, p_respaldo);
end;
/

create or replace procedure pr_auditar(
  p_id_empresa   number,
  p_entidad      varchar2,
  p_id_registro  varchar2,
  p_accion       varchar2,
  p_columna      varchar2,
  p_anterior     varchar2,
  p_nuevo        varchar2,
  p_motivo       varchar2,
  p_respaldo     number)
is
  v_usuario number;
begin
  v_usuario := fn_actor_auditoria(p_id_empresa, p_respaldo);
  if v_usuario is null then
    raise_application_error(-20068, 'No se pudo identificar al usuario para la auditoria');
  end if;

  insert into auditoria_aplicativo
    (id_empresa, id_usuario, accion, entidad, id_registro, valor_anterior, valor_nuevo,
     motivo, ip, detalle)
  values
    (p_id_empresa, v_usuario, p_accion, substrb(p_entidad, 1, 58), substrb(p_id_registro, 1, 58),
     substrb(p_anterior, 1, 3990), substrb(p_nuevo, 1, 3990), substrb(p_motivo, 1, 240),
     substrb(sys_context('USERENV', 'IP_ADDRESS'), 1, 44), substrb(p_columna, 1, 3990));
end;
/

-- ---------------------------------------------------------------------
-- Triggers de auditoria de los cambios de datos (generados)
-- ---------------------------------------------------------------------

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

create or replace trigger trg_aud_usuario_rol
after insert or delete on usuario_rol
for each row
begin
  if inserting then
    pr_auditar(fn_empresa_de_usuario(:new.id_usuario), 'USUARIO_ROL', fn_aud_num(:new.id_usuario) || '/' || fn_aud_num(:new.id_rol), 'INSERT', 'Alta del registro', null,
      'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'id_rol=' || fn_aud_num(:new.id_rol) || '; ' ||
        'fecha_asignacion=' || fn_aud_fecha(:new.fecha_asignacion),
      null, :new.id_usuario);
  elsif deleting then
    pr_auditar(fn_empresa_de_usuario(:old.id_usuario), 'USUARIO_ROL', fn_aud_num(:old.id_usuario) || '/' || fn_aud_num(:old.id_rol), 'DELETE', 'Baja del registro',
      'id_usuario=' || fn_aud_num(:old.id_usuario) || '; ' ||
        'id_rol=' || fn_aud_num(:old.id_rol) || '; ' ||
        'fecha_asignacion=' || fn_aud_fecha(:old.fecha_asignacion),
      null, null, :old.id_usuario);
  end if;
end;
/

create or replace trigger trg_aud_persona
after insert or update or delete on persona
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'INSERT', 'Alta del registro', null,
      'id_persona=' || fn_aud_num(:new.id_persona) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'nombre=' || :new.nombre || '; ' ||
        'apellido=' || :new.apellido || '; ' ||
        'cedula=' || :new.cedula || '; ' ||
        'telefono=' || :new.telefono || '; ' ||
        'email=' || :new.email || '; ' ||
        'direccion=' || :new.direccion || '; ' ||
        'estado=' || :new.estado,
      null, null);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'PERSONA', fn_aud_num(:old.id_persona), 'DELETE', 'Baja del registro',
      'id_persona=' || fn_aud_num(:old.id_persona) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'nombre=' || :old.nombre || '; ' ||
        'apellido=' || :old.apellido || '; ' ||
        'cedula=' || :old.cedula || '; ' ||
        'telefono=' || :old.telefono || '; ' ||
        'email=' || :old.email || '; ' ||
        'direccion=' || :old.direccion || '; ' ||
        'estado=' || :old.estado,
      null, null, null);
  else
    if (:old.id_persona <> :new.id_persona or (:old.id_persona is null and :new.id_persona is not null) or (:old.id_persona is not null and :new.id_persona is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'id_persona',
        fn_aud_num(:old.id_persona), fn_aud_num(:new.id_persona), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.nombre <> :new.nombre or (:old.nombre is null and :new.nombre is not null) or (:old.nombre is not null and :new.nombre is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'nombre',
        :old.nombre, :new.nombre, null, null);
    end if;
    if (:old.apellido <> :new.apellido or (:old.apellido is null and :new.apellido is not null) or (:old.apellido is not null and :new.apellido is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'apellido',
        :old.apellido, :new.apellido, null, null);
    end if;
    if (:old.cedula <> :new.cedula or (:old.cedula is null and :new.cedula is not null) or (:old.cedula is not null and :new.cedula is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'cedula',
        :old.cedula, :new.cedula, null, null);
    end if;
    if (:old.telefono <> :new.telefono or (:old.telefono is null and :new.telefono is not null) or (:old.telefono is not null and :new.telefono is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'telefono',
        :old.telefono, :new.telefono, null, null);
    end if;
    if (:old.email <> :new.email or (:old.email is null and :new.email is not null) or (:old.email is not null and :new.email is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'email',
        :old.email, :new.email, null, null);
    end if;
    if (:old.direccion <> :new.direccion or (:old.direccion is null and :new.direccion is not null) or (:old.direccion is not null and :new.direccion is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'direccion',
        :old.direccion, :new.direccion, null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'PERSONA', fn_aud_num(:new.id_persona), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_documento_usuario
after insert or update on documento_usuario
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'INSERT', 'Alta del registro', null,
      'id_documento=' || fn_aud_num(:new.id_documento) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'id_tipo_documento=' || fn_aud_num(:new.id_tipo_documento) || '; ' ||
        'nombre_archivo=' || :new.nombre_archivo || '; ' ||
        'tipo_mime=' || :new.tipo_mime || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'motivo_rechazo=' || :new.motivo_rechazo || '; ' ||
        'id_usuario_revisor=' || fn_aud_num(:new.id_usuario_revisor) || '; ' ||
        'fecha_presentacion=' || fn_aud_fecha(:new.fecha_presentacion) || '; ' ||
        'fecha_revision=' || fn_aud_fecha(:new.fecha_revision),
      :new.motivo_rechazo, :new.id_usuario);
  else
    if (:old.id_documento <> :new.id_documento or (:old.id_documento is null and :new.id_documento is not null) or (:old.id_documento is not null and :new.id_documento is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'id_documento',
        fn_aud_num(:old.id_documento), fn_aud_num(:new.id_documento), :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.id_tipo_documento <> :new.id_tipo_documento or (:old.id_tipo_documento is null and :new.id_tipo_documento is not null) or (:old.id_tipo_documento is not null and :new.id_tipo_documento is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'id_tipo_documento',
        fn_aud_num(:old.id_tipo_documento), fn_aud_num(:new.id_tipo_documento), :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.nombre_archivo <> :new.nombre_archivo or (:old.nombre_archivo is null and :new.nombre_archivo is not null) or (:old.nombre_archivo is not null and :new.nombre_archivo is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'nombre_archivo',
        :old.nombre_archivo, :new.nombre_archivo, :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.tipo_mime <> :new.tipo_mime or (:old.tipo_mime is null and :new.tipo_mime is not null) or (:old.tipo_mime is not null and :new.tipo_mime is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'tipo_mime',
        :old.tipo_mime, :new.tipo_mime, :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.motivo_rechazo <> :new.motivo_rechazo or (:old.motivo_rechazo is null and :new.motivo_rechazo is not null) or (:old.motivo_rechazo is not null and :new.motivo_rechazo is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'motivo_rechazo',
        :old.motivo_rechazo, :new.motivo_rechazo, :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.id_usuario_revisor <> :new.id_usuario_revisor or (:old.id_usuario_revisor is null and :new.id_usuario_revisor is not null) or (:old.id_usuario_revisor is not null and :new.id_usuario_revisor is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'id_usuario_revisor',
        fn_aud_num(:old.id_usuario_revisor), fn_aud_num(:new.id_usuario_revisor), :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.fecha_presentacion <> :new.fecha_presentacion or (:old.fecha_presentacion is null and :new.fecha_presentacion is not null) or (:old.fecha_presentacion is not null and :new.fecha_presentacion is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'fecha_presentacion',
        fn_aud_fecha(:old.fecha_presentacion), fn_aud_fecha(:new.fecha_presentacion), :new.motivo_rechazo, :new.id_usuario);
    end if;
    if (:old.fecha_revision <> :new.fecha_revision or (:old.fecha_revision is null and :new.fecha_revision is not null) or (:old.fecha_revision is not null and :new.fecha_revision is null)) then
      pr_auditar(:new.id_empresa, 'DOCUMENTO_USUARIO', fn_aud_num(:new.id_documento), 'UPDATE', 'fecha_revision',
        fn_aud_fecha(:old.fecha_revision), fn_aud_fecha(:new.fecha_revision), :new.motivo_rechazo, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_tarifa
after insert or update on tarifa
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'INSERT', 'Alta del registro', null,
      'id_tarifa=' || fn_aud_num(:new.id_tarifa) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'consumo_presunto_m3=' || fn_aud_num(:new.consumo_presunto_m3) || '; ' ||
        'consumo_base_m3=' || fn_aud_num(:new.consumo_base_m3) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'resolucion_erssan=' || :new.resolucion_erssan || '; ' ||
        'fecha_aprobacion=' || fn_aud_fecha(:new.fecha_aprobacion) || '; ' ||
        'fecha_vigencia_desde=' || fn_aud_fecha(:new.fecha_vigencia_desde) || '; ' ||
        'fecha_vigencia_hasta=' || fn_aud_fecha(:new.fecha_vigencia_hasta) || '; ' ||
        'observacion=' || :new.observacion,
      null, :new.id_usuario);
  else
    if (:old.id_tarifa <> :new.id_tarifa or (:old.id_tarifa is null and :new.id_tarifa is not null) or (:old.id_tarifa is not null and :new.id_tarifa is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'id_tarifa',
        fn_aud_num(:old.id_tarifa), fn_aud_num(:new.id_tarifa), null, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), null, :new.id_usuario);
    end if;
    if (:old.consumo_presunto_m3 <> :new.consumo_presunto_m3 or (:old.consumo_presunto_m3 is null and :new.consumo_presunto_m3 is not null) or (:old.consumo_presunto_m3 is not null and :new.consumo_presunto_m3 is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'consumo_presunto_m3',
        fn_aud_num(:old.consumo_presunto_m3), fn_aud_num(:new.consumo_presunto_m3), null, :new.id_usuario);
    end if;
    if (:old.consumo_base_m3 <> :new.consumo_base_m3 or (:old.consumo_base_m3 is null and :new.consumo_base_m3 is not null) or (:old.consumo_base_m3 is not null and :new.consumo_base_m3 is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'consumo_base_m3',
        fn_aud_num(:old.consumo_base_m3), fn_aud_num(:new.consumo_base_m3), null, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, :new.id_usuario);
    end if;
    if (:old.resolucion_erssan <> :new.resolucion_erssan or (:old.resolucion_erssan is null and :new.resolucion_erssan is not null) or (:old.resolucion_erssan is not null and :new.resolucion_erssan is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'resolucion_erssan',
        :old.resolucion_erssan, :new.resolucion_erssan, null, :new.id_usuario);
    end if;
    if (:old.fecha_aprobacion <> :new.fecha_aprobacion or (:old.fecha_aprobacion is null and :new.fecha_aprobacion is not null) or (:old.fecha_aprobacion is not null and :new.fecha_aprobacion is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'fecha_aprobacion',
        fn_aud_fecha(:old.fecha_aprobacion), fn_aud_fecha(:new.fecha_aprobacion), null, :new.id_usuario);
    end if;
    if (:old.fecha_vigencia_desde <> :new.fecha_vigencia_desde or (:old.fecha_vigencia_desde is null and :new.fecha_vigencia_desde is not null) or (:old.fecha_vigencia_desde is not null and :new.fecha_vigencia_desde is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'fecha_vigencia_desde',
        fn_aud_fecha(:old.fecha_vigencia_desde), fn_aud_fecha(:new.fecha_vigencia_desde), null, :new.id_usuario);
    end if;
    if (:old.fecha_vigencia_hasta <> :new.fecha_vigencia_hasta or (:old.fecha_vigencia_hasta is null and :new.fecha_vigencia_hasta is not null) or (:old.fecha_vigencia_hasta is not null and :new.fecha_vigencia_hasta is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'fecha_vigencia_hasta',
        fn_aud_fecha(:old.fecha_vigencia_hasta), fn_aud_fecha(:new.fecha_vigencia_hasta), null, :new.id_usuario);
    end if;
    if (:old.observacion <> :new.observacion or (:old.observacion is null and :new.observacion is not null) or (:old.observacion is not null and :new.observacion is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA', fn_aud_num(:new.id_tarifa), 'UPDATE', 'observacion',
        :old.observacion, :new.observacion, null, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_tarifa_cargo
after insert or update or delete on tarifa_cargo
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'TARIFA_CARGO', fn_aud_num(:new.id_tarifa) || '/' || fn_aud_num(:new.id_tipo_cargo), 'INSERT', 'Alta del registro', null,
      'id_tarifa=' || fn_aud_num(:new.id_tarifa) || '; ' ||
        'id_tipo_cargo=' || fn_aud_num(:new.id_tipo_cargo) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'valor_gs=' || fn_aud_num(:new.valor_gs),
      null, null);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'TARIFA_CARGO', fn_aud_num(:old.id_tarifa) || '/' || fn_aud_num(:old.id_tipo_cargo), 'DELETE', 'Baja del registro',
      'id_tarifa=' || fn_aud_num(:old.id_tarifa) || '; ' ||
        'id_tipo_cargo=' || fn_aud_num(:old.id_tipo_cargo) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'valor_gs=' || fn_aud_num(:old.valor_gs),
      null, null, null);
  else
    if (:old.id_tarifa <> :new.id_tarifa or (:old.id_tarifa is null and :new.id_tarifa is not null) or (:old.id_tarifa is not null and :new.id_tarifa is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA_CARGO', fn_aud_num(:new.id_tarifa) || '/' || fn_aud_num(:new.id_tipo_cargo), 'UPDATE', 'id_tarifa',
        fn_aud_num(:old.id_tarifa), fn_aud_num(:new.id_tarifa), null, null);
    end if;
    if (:old.id_tipo_cargo <> :new.id_tipo_cargo or (:old.id_tipo_cargo is null and :new.id_tipo_cargo is not null) or (:old.id_tipo_cargo is not null and :new.id_tipo_cargo is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA_CARGO', fn_aud_num(:new.id_tarifa) || '/' || fn_aud_num(:new.id_tipo_cargo), 'UPDATE', 'id_tipo_cargo',
        fn_aud_num(:old.id_tipo_cargo), fn_aud_num(:new.id_tipo_cargo), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA_CARGO', fn_aud_num(:new.id_tarifa) || '/' || fn_aud_num(:new.id_tipo_cargo), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.valor_gs <> :new.valor_gs or (:old.valor_gs is null and :new.valor_gs is not null) or (:old.valor_gs is not null and :new.valor_gs is null)) then
      pr_auditar(:new.id_empresa, 'TARIFA_CARGO', fn_aud_num(:new.id_tarifa) || '/' || fn_aud_num(:new.id_tipo_cargo), 'UPDATE', 'valor_gs',
        fn_aud_num(:old.valor_gs), fn_aud_num(:new.valor_gs), null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_lectura
after update of consumo_corregido_l on lectura
for each row
begin
  if updating then
    if (:old.consumo_corregido_l <> :new.consumo_corregido_l or (:old.consumo_corregido_l is null and :new.consumo_corregido_l is not null) or (:old.consumo_corregido_l is not null and :new.consumo_corregido_l is null)) then
      pr_auditar(:new.id_empresa, 'LECTURA', fn_aud_num(:new.id_lectura), 'UPDATE', 'consumo_corregido_l',
        fn_aud_num(:old.consumo_corregido_l), fn_aud_num(:new.consumo_corregido_l), :new.motivo_correccion, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_pago
after insert or update or delete on pago
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'INSERT', 'Alta del registro', null,
      'id_pago=' || fn_aud_num(:new.id_pago) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'monto_gs=' || fn_aud_num(:new.monto_gs) || '; ' ||
        'medio_pago=' || :new.medio_pago || '; ' ||
        'referencia_externa=' || :new.referencia_externa || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'fecha_pago=' || fn_aud_ts(:new.fecha_pago) || '; ' ||
        'fecha_confirmacion=' || fn_aud_ts(:new.fecha_confirmacion) || '; ' ||
        'motivo_anulacion=' || :new.motivo_anulacion || '; ' ||
        'id_usuario_anulacion=' || fn_aud_num(:new.id_usuario_anulacion) || '; ' ||
        'fecha_anulacion=' || fn_aud_ts(:new.fecha_anulacion) || '; ' ||
        'observacion=' || :new.observacion,
      :new.motivo_anulacion, :new.id_usuario);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'PAGO', fn_aud_num(:old.id_pago), 'DELETE', 'Baja del registro',
      'id_pago=' || fn_aud_num(:old.id_pago) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:old.id_conexion) || '; ' ||
        'id_usuario=' || fn_aud_num(:old.id_usuario) || '; ' ||
        'monto_gs=' || fn_aud_num(:old.monto_gs) || '; ' ||
        'medio_pago=' || :old.medio_pago || '; ' ||
        'referencia_externa=' || :old.referencia_externa || '; ' ||
        'estado=' || :old.estado || '; ' ||
        'fecha_pago=' || fn_aud_ts(:old.fecha_pago) || '; ' ||
        'fecha_confirmacion=' || fn_aud_ts(:old.fecha_confirmacion) || '; ' ||
        'motivo_anulacion=' || :old.motivo_anulacion || '; ' ||
        'id_usuario_anulacion=' || fn_aud_num(:old.id_usuario_anulacion) || '; ' ||
        'fecha_anulacion=' || fn_aud_ts(:old.fecha_anulacion) || '; ' ||
        'observacion=' || :old.observacion,
      null, null, :old.id_usuario);
  else
    if (:old.id_pago <> :new.id_pago or (:old.id_pago is null and :new.id_pago is not null) or (:old.id_pago is not null and :new.id_pago is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'id_pago',
        fn_aud_num(:old.id_pago), fn_aud_num(:new.id_pago), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.monto_gs <> :new.monto_gs or (:old.monto_gs is null and :new.monto_gs is not null) or (:old.monto_gs is not null and :new.monto_gs is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'monto_gs',
        fn_aud_num(:old.monto_gs), fn_aud_num(:new.monto_gs), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.medio_pago <> :new.medio_pago or (:old.medio_pago is null and :new.medio_pago is not null) or (:old.medio_pago is not null and :new.medio_pago is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'medio_pago',
        :old.medio_pago, :new.medio_pago, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.referencia_externa <> :new.referencia_externa or (:old.referencia_externa is null and :new.referencia_externa is not null) or (:old.referencia_externa is not null and :new.referencia_externa is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'referencia_externa',
        :old.referencia_externa, :new.referencia_externa, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_pago <> :new.fecha_pago or (:old.fecha_pago is null and :new.fecha_pago is not null) or (:old.fecha_pago is not null and :new.fecha_pago is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'fecha_pago',
        fn_aud_ts(:old.fecha_pago), fn_aud_ts(:new.fecha_pago), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_confirmacion <> :new.fecha_confirmacion or (:old.fecha_confirmacion is null and :new.fecha_confirmacion is not null) or (:old.fecha_confirmacion is not null and :new.fecha_confirmacion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'fecha_confirmacion',
        fn_aud_ts(:old.fecha_confirmacion), fn_aud_ts(:new.fecha_confirmacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.motivo_anulacion <> :new.motivo_anulacion or (:old.motivo_anulacion is null and :new.motivo_anulacion is not null) or (:old.motivo_anulacion is not null and :new.motivo_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'motivo_anulacion',
        :old.motivo_anulacion, :new.motivo_anulacion, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_usuario_anulacion <> :new.id_usuario_anulacion or (:old.id_usuario_anulacion is null and :new.id_usuario_anulacion is not null) or (:old.id_usuario_anulacion is not null and :new.id_usuario_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'id_usuario_anulacion',
        fn_aud_num(:old.id_usuario_anulacion), fn_aud_num(:new.id_usuario_anulacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_anulacion <> :new.fecha_anulacion or (:old.fecha_anulacion is null and :new.fecha_anulacion is not null) or (:old.fecha_anulacion is not null and :new.fecha_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'fecha_anulacion',
        fn_aud_ts(:old.fecha_anulacion), fn_aud_ts(:new.fecha_anulacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.observacion <> :new.observacion or (:old.observacion is null and :new.observacion is not null) or (:old.observacion is not null and :new.observacion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO', fn_aud_num(:new.id_pago), 'UPDATE', 'observacion',
        :old.observacion, :new.observacion, :new.motivo_anulacion, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_pago_aplicacion
after insert or update on pago_aplicacion
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'INSERT', 'Alta del registro', null,
      'id_aplicacion=' || fn_aud_num(:new.id_aplicacion) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_pago=' || fn_aud_num(:new.id_pago) || '; ' ||
        'id_comprobante=' || fn_aud_num(:new.id_comprobante) || '; ' ||
        'monto_aplicado_gs=' || fn_aud_num(:new.monto_aplicado_gs) || '; ' ||
        'monto_tasa_gs=' || fn_aud_num(:new.monto_tasa_gs) || '; ' ||
        'origen=' || :new.origen || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'fecha_aplicacion=' || fn_aud_ts(:new.fecha_aplicacion) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'fecha_reversion=' || fn_aud_ts(:new.fecha_reversion) || '; ' ||
        'motivo_reversion=' || :new.motivo_reversion || '; ' ||
        'id_usuario_reversion=' || fn_aud_num(:new.id_usuario_reversion),
      :new.motivo_reversion, :new.id_usuario);
  else
    if (:old.id_aplicacion <> :new.id_aplicacion or (:old.id_aplicacion is null and :new.id_aplicacion is not null) or (:old.id_aplicacion is not null and :new.id_aplicacion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'id_aplicacion',
        fn_aud_num(:old.id_aplicacion), fn_aud_num(:new.id_aplicacion), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.id_pago <> :new.id_pago or (:old.id_pago is null and :new.id_pago is not null) or (:old.id_pago is not null and :new.id_pago is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'id_pago',
        fn_aud_num(:old.id_pago), fn_aud_num(:new.id_pago), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.id_comprobante <> :new.id_comprobante or (:old.id_comprobante is null and :new.id_comprobante is not null) or (:old.id_comprobante is not null and :new.id_comprobante is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'id_comprobante',
        fn_aud_num(:old.id_comprobante), fn_aud_num(:new.id_comprobante), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.monto_aplicado_gs <> :new.monto_aplicado_gs or (:old.monto_aplicado_gs is null and :new.monto_aplicado_gs is not null) or (:old.monto_aplicado_gs is not null and :new.monto_aplicado_gs is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'monto_aplicado_gs',
        fn_aud_num(:old.monto_aplicado_gs), fn_aud_num(:new.monto_aplicado_gs), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.monto_tasa_gs <> :new.monto_tasa_gs or (:old.monto_tasa_gs is null and :new.monto_tasa_gs is not null) or (:old.monto_tasa_gs is not null and :new.monto_tasa_gs is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'monto_tasa_gs',
        fn_aud_num(:old.monto_tasa_gs), fn_aud_num(:new.monto_tasa_gs), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.origen <> :new.origen or (:old.origen is null and :new.origen is not null) or (:old.origen is not null and :new.origen is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'origen',
        :old.origen, :new.origen, :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.fecha_aplicacion <> :new.fecha_aplicacion or (:old.fecha_aplicacion is null and :new.fecha_aplicacion is not null) or (:old.fecha_aplicacion is not null and :new.fecha_aplicacion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'fecha_aplicacion',
        fn_aud_ts(:old.fecha_aplicacion), fn_aud_ts(:new.fecha_aplicacion), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.fecha_reversion <> :new.fecha_reversion or (:old.fecha_reversion is null and :new.fecha_reversion is not null) or (:old.fecha_reversion is not null and :new.fecha_reversion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'fecha_reversion',
        fn_aud_ts(:old.fecha_reversion), fn_aud_ts(:new.fecha_reversion), :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.motivo_reversion <> :new.motivo_reversion or (:old.motivo_reversion is null and :new.motivo_reversion is not null) or (:old.motivo_reversion is not null and :new.motivo_reversion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'motivo_reversion',
        :old.motivo_reversion, :new.motivo_reversion, :new.motivo_reversion, :new.id_usuario);
    end if;
    if (:old.id_usuario_reversion <> :new.id_usuario_reversion or (:old.id_usuario_reversion is null and :new.id_usuario_reversion is not null) or (:old.id_usuario_reversion is not null and :new.id_usuario_reversion is null)) then
      pr_auditar(:new.id_empresa, 'PAGO_APLICACION', fn_aud_num(:new.id_aplicacion), 'UPDATE', 'id_usuario_reversion',
        fn_aud_num(:old.id_usuario_reversion), fn_aud_num(:new.id_usuario_reversion), :new.motivo_reversion, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_comprobante
after update or delete on comprobante
for each row
begin
  if deleting then
    pr_auditar(:old.id_empresa, 'COMPROBANTE', fn_aud_num(:old.id_comprobante), 'DELETE', 'Baja del registro',
      'id_comprobante=' || fn_aud_num(:old.id_comprobante) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:old.id_conexion) || '; ' ||
        'id_persona=' || fn_aud_num(:old.id_persona) || '; ' ||
        'id_tarifa=' || fn_aud_num(:old.id_tarifa) || '; ' ||
        'id_usuario=' || fn_aud_num(:old.id_usuario) || '; ' ||
        'numero=' || :old.numero || '; ' ||
        'tipo=' || :old.tipo || '; ' ||
        'periodo=' || fn_aud_fecha(:old.periodo) || '; ' ||
        'consumo_m3=' || fn_aud_num(:old.consumo_m3) || '; ' ||
        'consumo_presunto=' || :old.consumo_presunto || '; ' ||
        'monto_total_gs=' || fn_aud_num(:old.monto_total_gs) || '; ' ||
        'tasa_retributiva_pct=' || fn_aud_num(:old.tasa_retributiva_pct) || '; ' ||
        'tasa_retributiva_gs=' || fn_aud_num(:old.tasa_retributiva_gs) || '; ' ||
        'estado=' || :old.estado || '; ' ||
        'fecha_emision=' || fn_aud_ts(:old.fecha_emision) || '; ' ||
        'fecha_vencimiento=' || fn_aud_fecha(:old.fecha_vencimiento) || '; ' ||
        'motivo_anulacion=' || :old.motivo_anulacion || '; ' ||
        'id_usuario_anulacion=' || fn_aud_num(:old.id_usuario_anulacion) || '; ' ||
        'fecha_anulacion=' || fn_aud_ts(:old.fecha_anulacion),
      null, null, :old.id_usuario);
  else
    if (:old.id_comprobante <> :new.id_comprobante or (:old.id_comprobante is null and :new.id_comprobante is not null) or (:old.id_comprobante is not null and :new.id_comprobante is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'id_comprobante',
        fn_aud_num(:old.id_comprobante), fn_aud_num(:new.id_comprobante), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_persona <> :new.id_persona or (:old.id_persona is null and :new.id_persona is not null) or (:old.id_persona is not null and :new.id_persona is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'id_persona',
        fn_aud_num(:old.id_persona), fn_aud_num(:new.id_persona), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_tarifa <> :new.id_tarifa or (:old.id_tarifa is null and :new.id_tarifa is not null) or (:old.id_tarifa is not null and :new.id_tarifa is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'id_tarifa',
        fn_aud_num(:old.id_tarifa), fn_aud_num(:new.id_tarifa), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.numero <> :new.numero or (:old.numero is null and :new.numero is not null) or (:old.numero is not null and :new.numero is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'numero',
        :old.numero, :new.numero, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.tipo <> :new.tipo or (:old.tipo is null and :new.tipo is not null) or (:old.tipo is not null and :new.tipo is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'tipo',
        :old.tipo, :new.tipo, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.periodo <> :new.periodo or (:old.periodo is null and :new.periodo is not null) or (:old.periodo is not null and :new.periodo is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'periodo',
        fn_aud_fecha(:old.periodo), fn_aud_fecha(:new.periodo), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.consumo_m3 <> :new.consumo_m3 or (:old.consumo_m3 is null and :new.consumo_m3 is not null) or (:old.consumo_m3 is not null and :new.consumo_m3 is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'consumo_m3',
        fn_aud_num(:old.consumo_m3), fn_aud_num(:new.consumo_m3), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.consumo_presunto <> :new.consumo_presunto or (:old.consumo_presunto is null and :new.consumo_presunto is not null) or (:old.consumo_presunto is not null and :new.consumo_presunto is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'consumo_presunto',
        :old.consumo_presunto, :new.consumo_presunto, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.monto_total_gs <> :new.monto_total_gs or (:old.monto_total_gs is null and :new.monto_total_gs is not null) or (:old.monto_total_gs is not null and :new.monto_total_gs is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'monto_total_gs',
        fn_aud_num(:old.monto_total_gs), fn_aud_num(:new.monto_total_gs), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.tasa_retributiva_pct <> :new.tasa_retributiva_pct or (:old.tasa_retributiva_pct is null and :new.tasa_retributiva_pct is not null) or (:old.tasa_retributiva_pct is not null and :new.tasa_retributiva_pct is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'tasa_retributiva_pct',
        fn_aud_num(:old.tasa_retributiva_pct), fn_aud_num(:new.tasa_retributiva_pct), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.tasa_retributiva_gs <> :new.tasa_retributiva_gs or (:old.tasa_retributiva_gs is null and :new.tasa_retributiva_gs is not null) or (:old.tasa_retributiva_gs is not null and :new.tasa_retributiva_gs is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'tasa_retributiva_gs',
        fn_aud_num(:old.tasa_retributiva_gs), fn_aud_num(:new.tasa_retributiva_gs), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_emision <> :new.fecha_emision or (:old.fecha_emision is null and :new.fecha_emision is not null) or (:old.fecha_emision is not null and :new.fecha_emision is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'fecha_emision',
        fn_aud_ts(:old.fecha_emision), fn_aud_ts(:new.fecha_emision), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_vencimiento <> :new.fecha_vencimiento or (:old.fecha_vencimiento is null and :new.fecha_vencimiento is not null) or (:old.fecha_vencimiento is not null and :new.fecha_vencimiento is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'fecha_vencimiento',
        fn_aud_fecha(:old.fecha_vencimiento), fn_aud_fecha(:new.fecha_vencimiento), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.motivo_anulacion <> :new.motivo_anulacion or (:old.motivo_anulacion is null and :new.motivo_anulacion is not null) or (:old.motivo_anulacion is not null and :new.motivo_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'motivo_anulacion',
        :old.motivo_anulacion, :new.motivo_anulacion, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_usuario_anulacion <> :new.id_usuario_anulacion or (:old.id_usuario_anulacion is null and :new.id_usuario_anulacion is not null) or (:old.id_usuario_anulacion is not null and :new.id_usuario_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'id_usuario_anulacion',
        fn_aud_num(:old.id_usuario_anulacion), fn_aud_num(:new.id_usuario_anulacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_anulacion <> :new.fecha_anulacion or (:old.fecha_anulacion is null and :new.fecha_anulacion is not null) or (:old.fecha_anulacion is not null and :new.fecha_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'COMPROBANTE', fn_aud_num(:new.id_comprobante), 'UPDATE', 'fecha_anulacion',
        fn_aud_ts(:old.fecha_anulacion), fn_aud_ts(:new.fecha_anulacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_evento_servicio
after insert or update on evento_servicio
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'INSERT', 'Alta del registro', null,
      'id_evento=' || fn_aud_num(:new.id_evento) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_comprobante=' || fn_aud_num(:new.id_comprobante) || '; ' ||
        'id_nodo=' || fn_aud_num(:new.id_nodo) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'tipo=' || :new.tipo || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'medio=' || :new.medio || '; ' ||
        'dias_mora=' || fn_aud_num(:new.dias_mora) || '; ' ||
        'intentos=' || fn_aud_num(:new.intentos) || '; ' ||
        'fecha_evento=' || fn_aud_ts(:new.fecha_evento) || '; ' ||
        'fecha_programada=' || fn_aud_ts(:new.fecha_programada) || '; ' ||
        'fecha_ejecucion=' || fn_aud_ts(:new.fecha_ejecucion) || '; ' ||
        'motivo_anulacion=' || :new.motivo_anulacion || '; ' ||
        'id_usuario_anulacion=' || fn_aud_num(:new.id_usuario_anulacion) || '; ' ||
        'fecha_anulacion=' || fn_aud_ts(:new.fecha_anulacion) || '; ' ||
        'detalle=' || :new.detalle || '; ' ||
        'fecha_notif_erssan=' || fn_aud_fecha(:new.fecha_notif_erssan) || '; ' ||
        'constancia_erssan=' || :new.constancia_erssan || '; ' ||
        'fecha_solicitud=' || fn_aud_ts(:new.fecha_solicitud),
      :new.motivo_anulacion, :new.id_usuario);
  else
    if (:old.id_evento <> :new.id_evento or (:old.id_evento is null and :new.id_evento is not null) or (:old.id_evento is not null and :new.id_evento is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'id_evento',
        fn_aud_num(:old.id_evento), fn_aud_num(:new.id_evento), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_comprobante <> :new.id_comprobante or (:old.id_comprobante is null and :new.id_comprobante is not null) or (:old.id_comprobante is not null and :new.id_comprobante is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'id_comprobante',
        fn_aud_num(:old.id_comprobante), fn_aud_num(:new.id_comprobante), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_nodo <> :new.id_nodo or (:old.id_nodo is null and :new.id_nodo is not null) or (:old.id_nodo is not null and :new.id_nodo is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'id_nodo',
        fn_aud_num(:old.id_nodo), fn_aud_num(:new.id_nodo), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.tipo <> :new.tipo or (:old.tipo is null and :new.tipo is not null) or (:old.tipo is not null and :new.tipo is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'tipo',
        :old.tipo, :new.tipo, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.medio <> :new.medio or (:old.medio is null and :new.medio is not null) or (:old.medio is not null and :new.medio is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'medio',
        :old.medio, :new.medio, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.dias_mora <> :new.dias_mora or (:old.dias_mora is null and :new.dias_mora is not null) or (:old.dias_mora is not null and :new.dias_mora is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'dias_mora',
        fn_aud_num(:old.dias_mora), fn_aud_num(:new.dias_mora), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.intentos <> :new.intentos or (:old.intentos is null and :new.intentos is not null) or (:old.intentos is not null and :new.intentos is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'intentos',
        fn_aud_num(:old.intentos), fn_aud_num(:new.intentos), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_evento <> :new.fecha_evento or (:old.fecha_evento is null and :new.fecha_evento is not null) or (:old.fecha_evento is not null and :new.fecha_evento is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'fecha_evento',
        fn_aud_ts(:old.fecha_evento), fn_aud_ts(:new.fecha_evento), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_programada <> :new.fecha_programada or (:old.fecha_programada is null and :new.fecha_programada is not null) or (:old.fecha_programada is not null and :new.fecha_programada is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'fecha_programada',
        fn_aud_ts(:old.fecha_programada), fn_aud_ts(:new.fecha_programada), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_ejecucion <> :new.fecha_ejecucion or (:old.fecha_ejecucion is null and :new.fecha_ejecucion is not null) or (:old.fecha_ejecucion is not null and :new.fecha_ejecucion is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'fecha_ejecucion',
        fn_aud_ts(:old.fecha_ejecucion), fn_aud_ts(:new.fecha_ejecucion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.motivo_anulacion <> :new.motivo_anulacion or (:old.motivo_anulacion is null and :new.motivo_anulacion is not null) or (:old.motivo_anulacion is not null and :new.motivo_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'motivo_anulacion',
        :old.motivo_anulacion, :new.motivo_anulacion, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_usuario_anulacion <> :new.id_usuario_anulacion or (:old.id_usuario_anulacion is null and :new.id_usuario_anulacion is not null) or (:old.id_usuario_anulacion is not null and :new.id_usuario_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'id_usuario_anulacion',
        fn_aud_num(:old.id_usuario_anulacion), fn_aud_num(:new.id_usuario_anulacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_anulacion <> :new.fecha_anulacion or (:old.fecha_anulacion is null and :new.fecha_anulacion is not null) or (:old.fecha_anulacion is not null and :new.fecha_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'fecha_anulacion',
        fn_aud_ts(:old.fecha_anulacion), fn_aud_ts(:new.fecha_anulacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.detalle <> :new.detalle or (:old.detalle is null and :new.detalle is not null) or (:old.detalle is not null and :new.detalle is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'detalle',
        :old.detalle, :new.detalle, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_notif_erssan <> :new.fecha_notif_erssan or (:old.fecha_notif_erssan is null and :new.fecha_notif_erssan is not null) or (:old.fecha_notif_erssan is not null and :new.fecha_notif_erssan is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'fecha_notif_erssan',
        fn_aud_fecha(:old.fecha_notif_erssan), fn_aud_fecha(:new.fecha_notif_erssan), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.constancia_erssan <> :new.constancia_erssan or (:old.constancia_erssan is null and :new.constancia_erssan is not null) or (:old.constancia_erssan is not null and :new.constancia_erssan is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'constancia_erssan',
        :old.constancia_erssan, :new.constancia_erssan, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_solicitud <> :new.fecha_solicitud or (:old.fecha_solicitud is null and :new.fecha_solicitud is not null) or (:old.fecha_solicitud is not null and :new.fecha_solicitud is null)) then
      pr_auditar(:new.id_empresa, 'EVENTO_SERVICIO', fn_aud_num(:new.id_evento), 'UPDATE', 'fecha_solicitud',
        fn_aud_ts(:old.fecha_solicitud), fn_aud_ts(:new.fecha_solicitud), :new.motivo_anulacion, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_empresa
after insert or update on empresa
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'INSERT', 'Alta del registro', null,
      'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'nombre=' || :new.nombre || '; ' ||
        'id_tipo_prestadora=' || fn_aud_num(:new.id_tipo_prestadora) || '; ' ||
        'id_regimen=' || fn_aud_num(:new.id_regimen) || '; ' ||
        'ruc=' || :new.ruc || '; ' ||
        'direccion=' || :new.direccion || '; ' ||
        'telefono=' || :new.telefono || '; ' ||
        'email=' || :new.email || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'es_sistema=' || :new.es_sistema || '; ' ||
        'fecha_registro=' || fn_aud_fecha(:new.fecha_registro),
      null, null);
  else
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.nombre <> :new.nombre or (:old.nombre is null and :new.nombre is not null) or (:old.nombre is not null and :new.nombre is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'nombre',
        :old.nombre, :new.nombre, null, null);
    end if;
    if (:old.id_tipo_prestadora <> :new.id_tipo_prestadora or (:old.id_tipo_prestadora is null and :new.id_tipo_prestadora is not null) or (:old.id_tipo_prestadora is not null and :new.id_tipo_prestadora is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'id_tipo_prestadora',
        fn_aud_num(:old.id_tipo_prestadora), fn_aud_num(:new.id_tipo_prestadora), null, null);
    end if;
    if (:old.id_regimen <> :new.id_regimen or (:old.id_regimen is null and :new.id_regimen is not null) or (:old.id_regimen is not null and :new.id_regimen is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'id_regimen',
        fn_aud_num(:old.id_regimen), fn_aud_num(:new.id_regimen), null, null);
    end if;
    if (:old.ruc <> :new.ruc or (:old.ruc is null and :new.ruc is not null) or (:old.ruc is not null and :new.ruc is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'ruc',
        :old.ruc, :new.ruc, null, null);
    end if;
    if (:old.direccion <> :new.direccion or (:old.direccion is null and :new.direccion is not null) or (:old.direccion is not null and :new.direccion is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'direccion',
        :old.direccion, :new.direccion, null, null);
    end if;
    if (:old.telefono <> :new.telefono or (:old.telefono is null and :new.telefono is not null) or (:old.telefono is not null and :new.telefono is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'telefono',
        :old.telefono, :new.telefono, null, null);
    end if;
    if (:old.email <> :new.email or (:old.email is null and :new.email is not null) or (:old.email is not null and :new.email is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'email',
        :old.email, :new.email, null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
    if (:old.es_sistema <> :new.es_sistema or (:old.es_sistema is null and :new.es_sistema is not null) or (:old.es_sistema is not null and :new.es_sistema is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'es_sistema',
        :old.es_sistema, :new.es_sistema, null, null);
    end if;
    if (:old.fecha_registro <> :new.fecha_registro or (:old.fecha_registro is null and :new.fecha_registro is not null) or (:old.fecha_registro is not null and :new.fecha_registro is null)) then
      pr_auditar(:new.id_empresa, 'EMPRESA', fn_aud_num(:new.id_empresa), 'UPDATE', 'fecha_registro',
        fn_aud_fecha(:old.fecha_registro), fn_aud_fecha(:new.fecha_registro), null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_suscripcion
after insert or update on suscripcion
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'SUSCRIPCION', fn_aud_num(:new.id_suscripcion), 'INSERT', 'Alta del registro', null,
      'id_suscripcion=' || fn_aud_num(:new.id_suscripcion) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_plan=' || fn_aud_num(:new.id_plan) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'fecha_inicio=' || fn_aud_ts(:new.fecha_inicio) || '; ' ||
        'fecha_fin=' || fn_aud_ts(:new.fecha_fin) || '; ' ||
        'motivo=' || :new.motivo,
      :new.motivo, :new.id_usuario);
  else
    if (:old.id_suscripcion <> :new.id_suscripcion or (:old.id_suscripcion is null and :new.id_suscripcion is not null) or (:old.id_suscripcion is not null and :new.id_suscripcion is null)) then
      pr_auditar(:new.id_empresa, 'SUSCRIPCION', fn_aud_num(:new.id_suscripcion), 'UPDATE', 'id_suscripcion',
        fn_aud_num(:old.id_suscripcion), fn_aud_num(:new.id_suscripcion), :new.motivo, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'SUSCRIPCION', fn_aud_num(:new.id_suscripcion), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo, :new.id_usuario);
    end if;
    if (:old.id_plan <> :new.id_plan or (:old.id_plan is null and :new.id_plan is not null) or (:old.id_plan is not null and :new.id_plan is null)) then
      pr_auditar(:new.id_empresa, 'SUSCRIPCION', fn_aud_num(:new.id_suscripcion), 'UPDATE', 'id_plan',
        fn_aud_num(:old.id_plan), fn_aud_num(:new.id_plan), :new.motivo, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'SUSCRIPCION', fn_aud_num(:new.id_suscripcion), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo, :new.id_usuario);
    end if;
    if (:old.fecha_inicio <> :new.fecha_inicio or (:old.fecha_inicio is null and :new.fecha_inicio is not null) or (:old.fecha_inicio is not null and :new.fecha_inicio is null)) then
      pr_auditar(:new.id_empresa, 'SUSCRIPCION', fn_aud_num(:new.id_suscripcion), 'UPDATE', 'fecha_inicio',
        fn_aud_ts(:old.fecha_inicio), fn_aud_ts(:new.fecha_inicio), :new.motivo, :new.id_usuario);
    end if;
    if (:old.fecha_fin <> :new.fecha_fin or (:old.fecha_fin is null and :new.fecha_fin is not null) or (:old.fecha_fin is not null and :new.fecha_fin is null)) then
      pr_auditar(:new.id_empresa, 'SUSCRIPCION', fn_aud_num(:new.id_suscripcion), 'UPDATE', 'fecha_fin',
        fn_aud_ts(:old.fecha_fin), fn_aud_ts(:new.fecha_fin), :new.motivo, :new.id_usuario);
    end if;
    if (:old.motivo <> :new.motivo or (:old.motivo is null and :new.motivo is not null) or (:old.motivo is not null and :new.motivo is null)) then
      pr_auditar(:new.id_empresa, 'SUSCRIPCION', fn_aud_num(:new.id_suscripcion), 'UPDATE', 'motivo',
        :old.motivo, :new.motivo, :new.motivo, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_conexion
after insert or update or delete on conexion
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'INSERT', 'Alta del registro', null,
      'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_persona=' || fn_aud_num(:new.id_persona) || '; ' ||
        'codigo=' || :new.codigo || '; ' ||
        'direccion=' || :new.direccion || '; ' ||
        'calle=' || :new.calle || '; ' ||
        'nro_casa=' || :new.nro_casa || '; ' ||
        'manzana=' || :new.manzana || '; ' ||
        'lote=' || :new.lote || '; ' ||
        'estado_servicio=' || :new.estado_servicio || '; ' ||
        'estado=' || :new.estado,
      null, null);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'CONEXION', fn_aud_num(:old.id_conexion), 'DELETE', 'Baja del registro',
      'id_conexion=' || fn_aud_num(:old.id_conexion) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'id_persona=' || fn_aud_num(:old.id_persona) || '; ' ||
        'codigo=' || :old.codigo || '; ' ||
        'direccion=' || :old.direccion || '; ' ||
        'calle=' || :old.calle || '; ' ||
        'nro_casa=' || :old.nro_casa || '; ' ||
        'manzana=' || :old.manzana || '; ' ||
        'lote=' || :old.lote || '; ' ||
        'estado_servicio=' || :old.estado_servicio || '; ' ||
        'estado=' || :old.estado,
      null, null, null);
  else
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.id_persona <> :new.id_persona or (:old.id_persona is null and :new.id_persona is not null) or (:old.id_persona is not null and :new.id_persona is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'id_persona',
        fn_aud_num(:old.id_persona), fn_aud_num(:new.id_persona), null, null);
    end if;
    if (:old.codigo <> :new.codigo or (:old.codigo is null and :new.codigo is not null) or (:old.codigo is not null and :new.codigo is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'codigo',
        :old.codigo, :new.codigo, null, null);
    end if;
    if (:old.direccion <> :new.direccion or (:old.direccion is null and :new.direccion is not null) or (:old.direccion is not null and :new.direccion is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'direccion',
        :old.direccion, :new.direccion, null, null);
    end if;
    if (:old.calle <> :new.calle or (:old.calle is null and :new.calle is not null) or (:old.calle is not null and :new.calle is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'calle',
        :old.calle, :new.calle, null, null);
    end if;
    if (:old.nro_casa <> :new.nro_casa or (:old.nro_casa is null and :new.nro_casa is not null) or (:old.nro_casa is not null and :new.nro_casa is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'nro_casa',
        :old.nro_casa, :new.nro_casa, null, null);
    end if;
    if (:old.manzana <> :new.manzana or (:old.manzana is null and :new.manzana is not null) or (:old.manzana is not null and :new.manzana is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'manzana',
        :old.manzana, :new.manzana, null, null);
    end if;
    if (:old.lote <> :new.lote or (:old.lote is null and :new.lote is not null) or (:old.lote is not null and :new.lote is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'lote',
        :old.lote, :new.lote, null, null);
    end if;
    if (:old.estado_servicio <> :new.estado_servicio or (:old.estado_servicio is null and :new.estado_servicio is not null) or (:old.estado_servicio is not null and :new.estado_servicio is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'estado_servicio',
        :old.estado_servicio, :new.estado_servicio, null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_nodo
after insert or update or delete on nodo
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'INSERT', 'Alta del registro', null,
      'id_nodo=' || fn_aud_num(:new.id_nodo) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_pasarela=' || fn_aud_num(:new.id_pasarela) || '; ' ||
        'codigo=' || :new.codigo || '; ' ||
        'latitud=' || fn_aud_num(:new.latitud) || '; ' ||
        'longitud=' || fn_aud_num(:new.longitud) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'fecha_instalacion=' || fn_aud_fecha(:new.fecha_instalacion),
      null, null);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'NODO', fn_aud_num(:old.id_nodo), 'DELETE', 'Baja del registro',
      'id_nodo=' || fn_aud_num(:old.id_nodo) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:old.id_conexion) || '; ' ||
        'id_pasarela=' || fn_aud_num(:old.id_pasarela) || '; ' ||
        'codigo=' || :old.codigo || '; ' ||
        'latitud=' || fn_aud_num(:old.latitud) || '; ' ||
        'longitud=' || fn_aud_num(:old.longitud) || '; ' ||
        'estado=' || :old.estado || '; ' ||
        'fecha_instalacion=' || fn_aud_fecha(:old.fecha_instalacion),
      null, null, null);
  else
    if (:old.id_nodo <> :new.id_nodo or (:old.id_nodo is null and :new.id_nodo is not null) or (:old.id_nodo is not null and :new.id_nodo is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'id_nodo',
        fn_aud_num(:old.id_nodo), fn_aud_num(:new.id_nodo), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), null, null);
    end if;
    if (:old.id_pasarela <> :new.id_pasarela or (:old.id_pasarela is null and :new.id_pasarela is not null) or (:old.id_pasarela is not null and :new.id_pasarela is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'id_pasarela',
        fn_aud_num(:old.id_pasarela), fn_aud_num(:new.id_pasarela), null, null);
    end if;
    if (:old.codigo <> :new.codigo or (:old.codigo is null and :new.codigo is not null) or (:old.codigo is not null and :new.codigo is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'codigo',
        :old.codigo, :new.codigo, null, null);
    end if;
    if (:old.latitud <> :new.latitud or (:old.latitud is null and :new.latitud is not null) or (:old.latitud is not null and :new.latitud is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'latitud',
        fn_aud_num(:old.latitud), fn_aud_num(:new.latitud), null, null);
    end if;
    if (:old.longitud <> :new.longitud or (:old.longitud is null and :new.longitud is not null) or (:old.longitud is not null and :new.longitud is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'longitud',
        fn_aud_num(:old.longitud), fn_aud_num(:new.longitud), null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
    if (:old.fecha_instalacion <> :new.fecha_instalacion or (:old.fecha_instalacion is null and :new.fecha_instalacion is not null) or (:old.fecha_instalacion is not null and :new.fecha_instalacion is null)) then
      pr_auditar(:new.id_empresa, 'NODO', fn_aud_num(:new.id_nodo), 'UPDATE', 'fecha_instalacion',
        fn_aud_fecha(:old.fecha_instalacion), fn_aud_fecha(:new.fecha_instalacion), null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_dispositivo
after insert or update or delete on dispositivo
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'INSERT', 'Alta del registro', null,
      'id_dispositivo=' || fn_aud_num(:new.id_dispositivo) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_tipo_dispositivo=' || fn_aud_num(:new.id_tipo_dispositivo) || '; ' ||
        'modelo=' || :new.modelo || '; ' ||
        'numero_serie=' || :new.numero_serie || '; ' ||
        'id_lora=' || :new.id_lora || '; ' ||
        'clave_lora=' || '***' || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'fecha_adquisicion=' || fn_aud_fecha(:new.fecha_adquisicion),
      null, null);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'DISPOSITIVO', fn_aud_num(:old.id_dispositivo), 'DELETE', 'Baja del registro',
      'id_dispositivo=' || fn_aud_num(:old.id_dispositivo) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'id_tipo_dispositivo=' || fn_aud_num(:old.id_tipo_dispositivo) || '; ' ||
        'modelo=' || :old.modelo || '; ' ||
        'numero_serie=' || :old.numero_serie || '; ' ||
        'id_lora=' || :old.id_lora || '; ' ||
        'clave_lora=' || '***' || '; ' ||
        'estado=' || :old.estado || '; ' ||
        'fecha_adquisicion=' || fn_aud_fecha(:old.fecha_adquisicion),
      null, null, null);
  else
    if (:old.id_dispositivo <> :new.id_dispositivo or (:old.id_dispositivo is null and :new.id_dispositivo is not null) or (:old.id_dispositivo is not null and :new.id_dispositivo is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'id_dispositivo',
        fn_aud_num(:old.id_dispositivo), fn_aud_num(:new.id_dispositivo), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.id_tipo_dispositivo <> :new.id_tipo_dispositivo or (:old.id_tipo_dispositivo is null and :new.id_tipo_dispositivo is not null) or (:old.id_tipo_dispositivo is not null and :new.id_tipo_dispositivo is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'id_tipo_dispositivo',
        fn_aud_num(:old.id_tipo_dispositivo), fn_aud_num(:new.id_tipo_dispositivo), null, null);
    end if;
    if (:old.modelo <> :new.modelo or (:old.modelo is null and :new.modelo is not null) or (:old.modelo is not null and :new.modelo is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'modelo',
        :old.modelo, :new.modelo, null, null);
    end if;
    if (:old.numero_serie <> :new.numero_serie or (:old.numero_serie is null and :new.numero_serie is not null) or (:old.numero_serie is not null and :new.numero_serie is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'numero_serie',
        :old.numero_serie, :new.numero_serie, null, null);
    end if;
    if (:old.id_lora <> :new.id_lora or (:old.id_lora is null and :new.id_lora is not null) or (:old.id_lora is not null and :new.id_lora is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'id_lora',
        :old.id_lora, :new.id_lora, null, null);
    end if;
    if (:old.clave_lora <> :new.clave_lora or (:old.clave_lora is null and :new.clave_lora is not null) or (:old.clave_lora is not null and :new.clave_lora is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'clave_lora',
        '***', '***', null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
    if (:old.fecha_adquisicion <> :new.fecha_adquisicion or (:old.fecha_adquisicion is null and :new.fecha_adquisicion is not null) or (:old.fecha_adquisicion is not null and :new.fecha_adquisicion is null)) then
      pr_auditar(:new.id_empresa, 'DISPOSITIVO', fn_aud_num(:new.id_dispositivo), 'UPDATE', 'fecha_adquisicion',
        fn_aud_fecha(:old.fecha_adquisicion), fn_aud_fecha(:new.fecha_adquisicion), null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_pasarela
after insert or update or delete on pasarela
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'PASARELA', fn_aud_num(:new.id_pasarela), 'INSERT', 'Alta del registro', null,
      'id_pasarela=' || fn_aud_num(:new.id_pasarela) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'nombre=' || :new.nombre || '; ' ||
        'ubicacion=' || :new.ubicacion || '; ' ||
        'latitud=' || fn_aud_num(:new.latitud) || '; ' ||
        'longitud=' || fn_aud_num(:new.longitud) || '; ' ||
        'estado=' || :new.estado,
      null, null);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'PASARELA', fn_aud_num(:old.id_pasarela), 'DELETE', 'Baja del registro',
      'id_pasarela=' || fn_aud_num(:old.id_pasarela) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'nombre=' || :old.nombre || '; ' ||
        'ubicacion=' || :old.ubicacion || '; ' ||
        'latitud=' || fn_aud_num(:old.latitud) || '; ' ||
        'longitud=' || fn_aud_num(:old.longitud) || '; ' ||
        'estado=' || :old.estado,
      null, null, null);
  else
    if (:old.id_pasarela <> :new.id_pasarela or (:old.id_pasarela is null and :new.id_pasarela is not null) or (:old.id_pasarela is not null and :new.id_pasarela is null)) then
      pr_auditar(:new.id_empresa, 'PASARELA', fn_aud_num(:new.id_pasarela), 'UPDATE', 'id_pasarela',
        fn_aud_num(:old.id_pasarela), fn_aud_num(:new.id_pasarela), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'PASARELA', fn_aud_num(:new.id_pasarela), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.nombre <> :new.nombre or (:old.nombre is null and :new.nombre is not null) or (:old.nombre is not null and :new.nombre is null)) then
      pr_auditar(:new.id_empresa, 'PASARELA', fn_aud_num(:new.id_pasarela), 'UPDATE', 'nombre',
        :old.nombre, :new.nombre, null, null);
    end if;
    if (:old.ubicacion <> :new.ubicacion or (:old.ubicacion is null and :new.ubicacion is not null) or (:old.ubicacion is not null and :new.ubicacion is null)) then
      pr_auditar(:new.id_empresa, 'PASARELA', fn_aud_num(:new.id_pasarela), 'UPDATE', 'ubicacion',
        :old.ubicacion, :new.ubicacion, null, null);
    end if;
    if (:old.latitud <> :new.latitud or (:old.latitud is null and :new.latitud is not null) or (:old.latitud is not null and :new.latitud is null)) then
      pr_auditar(:new.id_empresa, 'PASARELA', fn_aud_num(:new.id_pasarela), 'UPDATE', 'latitud',
        fn_aud_num(:old.latitud), fn_aud_num(:new.latitud), null, null);
    end if;
    if (:old.longitud <> :new.longitud or (:old.longitud is null and :new.longitud is not null) or (:old.longitud is not null and :new.longitud is null)) then
      pr_auditar(:new.id_empresa, 'PASARELA', fn_aud_num(:new.id_pasarela), 'UPDATE', 'longitud',
        fn_aud_num(:old.longitud), fn_aud_num(:new.longitud), null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'PASARELA', fn_aud_num(:new.id_pasarela), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_calibracion
after insert or update on calibracion
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'INSERT', 'Alta del registro', null,
      'id_calibracion=' || fn_aud_num(:new.id_calibracion) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_dispositivo=' || fn_aud_num(:new.id_dispositivo) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'fecha_calibracion=' || fn_aud_ts(:new.fecha_calibracion) || '; ' ||
        'volumen_patron_l=' || fn_aud_num(:new.volumen_patron_l) || '; ' ||
        'volumen_medido_l=' || fn_aud_num(:new.volumen_medido_l) || '; ' ||
        'factor_calibracion=' || fn_aud_num(:new.factor_calibracion) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'observacion=' || :new.observacion,
      null, :new.id_usuario);
  else
    if (:old.id_calibracion <> :new.id_calibracion or (:old.id_calibracion is null and :new.id_calibracion is not null) or (:old.id_calibracion is not null and :new.id_calibracion is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'id_calibracion',
        fn_aud_num(:old.id_calibracion), fn_aud_num(:new.id_calibracion), null, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, :new.id_usuario);
    end if;
    if (:old.id_dispositivo <> :new.id_dispositivo or (:old.id_dispositivo is null and :new.id_dispositivo is not null) or (:old.id_dispositivo is not null and :new.id_dispositivo is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'id_dispositivo',
        fn_aud_num(:old.id_dispositivo), fn_aud_num(:new.id_dispositivo), null, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), null, :new.id_usuario);
    end if;
    if (:old.fecha_calibracion <> :new.fecha_calibracion or (:old.fecha_calibracion is null and :new.fecha_calibracion is not null) or (:old.fecha_calibracion is not null and :new.fecha_calibracion is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'fecha_calibracion',
        fn_aud_ts(:old.fecha_calibracion), fn_aud_ts(:new.fecha_calibracion), null, :new.id_usuario);
    end if;
    if (:old.volumen_patron_l <> :new.volumen_patron_l or (:old.volumen_patron_l is null and :new.volumen_patron_l is not null) or (:old.volumen_patron_l is not null and :new.volumen_patron_l is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'volumen_patron_l',
        fn_aud_num(:old.volumen_patron_l), fn_aud_num(:new.volumen_patron_l), null, :new.id_usuario);
    end if;
    if (:old.volumen_medido_l <> :new.volumen_medido_l or (:old.volumen_medido_l is null and :new.volumen_medido_l is not null) or (:old.volumen_medido_l is not null and :new.volumen_medido_l is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'volumen_medido_l',
        fn_aud_num(:old.volumen_medido_l), fn_aud_num(:new.volumen_medido_l), null, :new.id_usuario);
    end if;
    if (:old.factor_calibracion <> :new.factor_calibracion or (:old.factor_calibracion is null and :new.factor_calibracion is not null) or (:old.factor_calibracion is not null and :new.factor_calibracion is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'factor_calibracion',
        fn_aud_num(:old.factor_calibracion), fn_aud_num(:new.factor_calibracion), null, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, :new.id_usuario);
    end if;
    if (:old.observacion <> :new.observacion or (:old.observacion is null and :new.observacion is not null) or (:old.observacion is not null and :new.observacion is null)) then
      pr_auditar(:new.id_empresa, 'CALIBRACION', fn_aud_num(:new.id_calibracion), 'UPDATE', 'observacion',
        :old.observacion, :new.observacion, null, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_orden_nodo
after insert or update on orden_nodo
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'INSERT', 'Alta del registro', null,
      'id_orden=' || fn_aud_num(:new.id_orden) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_nodo=' || fn_aud_num(:new.id_nodo) || '; ' ||
        'id_evento=' || fn_aud_num(:new.id_evento) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'tipo=' || :new.tipo || '; ' ||
        'origen=' || :new.origen || '; ' ||
        'contador_orden=' || fn_aud_num(:new.contador_orden) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'intentos=' || fn_aud_num(:new.intentos) || '; ' ||
        'fecha_envio=' || fn_aud_ts(:new.fecha_envio) || '; ' ||
        'fecha_confirmacion=' || fn_aud_ts(:new.fecha_confirmacion) || '; ' ||
        'estado_valvula_confirmado=' || :new.estado_valvula_confirmado || '; ' ||
        'id_lectura_confirmacion=' || fn_aud_num(:new.id_lectura_confirmacion) || '; ' ||
        'motivo_falla=' || :new.motivo_falla,
      :new.motivo_falla, :new.id_usuario);
  else
    if (:old.id_orden <> :new.id_orden or (:old.id_orden is null and :new.id_orden is not null) or (:old.id_orden is not null and :new.id_orden is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'id_orden',
        fn_aud_num(:old.id_orden), fn_aud_num(:new.id_orden), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.id_nodo <> :new.id_nodo or (:old.id_nodo is null and :new.id_nodo is not null) or (:old.id_nodo is not null and :new.id_nodo is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'id_nodo',
        fn_aud_num(:old.id_nodo), fn_aud_num(:new.id_nodo), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.id_evento <> :new.id_evento or (:old.id_evento is null and :new.id_evento is not null) or (:old.id_evento is not null and :new.id_evento is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'id_evento',
        fn_aud_num(:old.id_evento), fn_aud_num(:new.id_evento), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.tipo <> :new.tipo or (:old.tipo is null and :new.tipo is not null) or (:old.tipo is not null and :new.tipo is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'tipo',
        :old.tipo, :new.tipo, :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.origen <> :new.origen or (:old.origen is null and :new.origen is not null) or (:old.origen is not null and :new.origen is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'origen',
        :old.origen, :new.origen, :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.contador_orden <> :new.contador_orden or (:old.contador_orden is null and :new.contador_orden is not null) or (:old.contador_orden is not null and :new.contador_orden is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'contador_orden',
        fn_aud_num(:old.contador_orden), fn_aud_num(:new.contador_orden), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.intentos <> :new.intentos or (:old.intentos is null and :new.intentos is not null) or (:old.intentos is not null and :new.intentos is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'intentos',
        fn_aud_num(:old.intentos), fn_aud_num(:new.intentos), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.fecha_envio <> :new.fecha_envio or (:old.fecha_envio is null and :new.fecha_envio is not null) or (:old.fecha_envio is not null and :new.fecha_envio is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'fecha_envio',
        fn_aud_ts(:old.fecha_envio), fn_aud_ts(:new.fecha_envio), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.fecha_confirmacion <> :new.fecha_confirmacion or (:old.fecha_confirmacion is null and :new.fecha_confirmacion is not null) or (:old.fecha_confirmacion is not null and :new.fecha_confirmacion is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'fecha_confirmacion',
        fn_aud_ts(:old.fecha_confirmacion), fn_aud_ts(:new.fecha_confirmacion), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.estado_valvula_confirmado <> :new.estado_valvula_confirmado or (:old.estado_valvula_confirmado is null and :new.estado_valvula_confirmado is not null) or (:old.estado_valvula_confirmado is not null and :new.estado_valvula_confirmado is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'estado_valvula_confirmado',
        :old.estado_valvula_confirmado, :new.estado_valvula_confirmado, :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.id_lectura_confirmacion <> :new.id_lectura_confirmacion or (:old.id_lectura_confirmacion is null and :new.id_lectura_confirmacion is not null) or (:old.id_lectura_confirmacion is not null and :new.id_lectura_confirmacion is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'id_lectura_confirmacion',
        fn_aud_num(:old.id_lectura_confirmacion), fn_aud_num(:new.id_lectura_confirmacion), :new.motivo_falla, :new.id_usuario);
    end if;
    if (:old.motivo_falla <> :new.motivo_falla or (:old.motivo_falla is null and :new.motivo_falla is not null) or (:old.motivo_falla is not null and :new.motivo_falla is null)) then
      pr_auditar(:new.id_empresa, 'ORDEN_NODO', fn_aud_num(:new.id_orden), 'UPDATE', 'motivo_falla',
        :old.motivo_falla, :new.motivo_falla, :new.motivo_falla, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_egreso
after insert or update on egreso
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'INSERT', 'Alta del registro', null,
      'id_egreso=' || fn_aud_num(:new.id_egreso) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_categoria_egreso=' || fn_aud_num(:new.id_categoria_egreso) || '; ' ||
        'id_beneficiario=' || fn_aud_num(:new.id_beneficiario) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'numero_comprobante=' || :new.numero_comprobante || '; ' ||
        'fecha_comprobante=' || fn_aud_fecha(:new.fecha_comprobante) || '; ' ||
        'descripcion=' || :new.descripcion || '; ' ||
        'monto_total_gs=' || fn_aud_num(:new.monto_total_gs) || '; ' ||
        'cantidad_cuotas=' || fn_aud_num(:new.cantidad_cuotas) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'motivo_anulacion=' || :new.motivo_anulacion || '; ' ||
        'id_usuario_anulacion=' || fn_aud_num(:new.id_usuario_anulacion) || '; ' ||
        'fecha_anulacion=' || fn_aud_ts(:new.fecha_anulacion),
      :new.motivo_anulacion, :new.id_usuario);
  else
    if (:old.id_egreso <> :new.id_egreso or (:old.id_egreso is null and :new.id_egreso is not null) or (:old.id_egreso is not null and :new.id_egreso is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'id_egreso',
        fn_aud_num(:old.id_egreso), fn_aud_num(:new.id_egreso), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_categoria_egreso <> :new.id_categoria_egreso or (:old.id_categoria_egreso is null and :new.id_categoria_egreso is not null) or (:old.id_categoria_egreso is not null and :new.id_categoria_egreso is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'id_categoria_egreso',
        fn_aud_num(:old.id_categoria_egreso), fn_aud_num(:new.id_categoria_egreso), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_beneficiario <> :new.id_beneficiario or (:old.id_beneficiario is null and :new.id_beneficiario is not null) or (:old.id_beneficiario is not null and :new.id_beneficiario is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'id_beneficiario',
        fn_aud_num(:old.id_beneficiario), fn_aud_num(:new.id_beneficiario), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.numero_comprobante <> :new.numero_comprobante or (:old.numero_comprobante is null and :new.numero_comprobante is not null) or (:old.numero_comprobante is not null and :new.numero_comprobante is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'numero_comprobante',
        :old.numero_comprobante, :new.numero_comprobante, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_comprobante <> :new.fecha_comprobante or (:old.fecha_comprobante is null and :new.fecha_comprobante is not null) or (:old.fecha_comprobante is not null and :new.fecha_comprobante is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'fecha_comprobante',
        fn_aud_fecha(:old.fecha_comprobante), fn_aud_fecha(:new.fecha_comprobante), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.descripcion <> :new.descripcion or (:old.descripcion is null and :new.descripcion is not null) or (:old.descripcion is not null and :new.descripcion is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'descripcion',
        :old.descripcion, :new.descripcion, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.monto_total_gs <> :new.monto_total_gs or (:old.monto_total_gs is null and :new.monto_total_gs is not null) or (:old.monto_total_gs is not null and :new.monto_total_gs is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'monto_total_gs',
        fn_aud_num(:old.monto_total_gs), fn_aud_num(:new.monto_total_gs), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.cantidad_cuotas <> :new.cantidad_cuotas or (:old.cantidad_cuotas is null and :new.cantidad_cuotas is not null) or (:old.cantidad_cuotas is not null and :new.cantidad_cuotas is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'cantidad_cuotas',
        fn_aud_num(:old.cantidad_cuotas), fn_aud_num(:new.cantidad_cuotas), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.motivo_anulacion <> :new.motivo_anulacion or (:old.motivo_anulacion is null and :new.motivo_anulacion is not null) or (:old.motivo_anulacion is not null and :new.motivo_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'motivo_anulacion',
        :old.motivo_anulacion, :new.motivo_anulacion, :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.id_usuario_anulacion <> :new.id_usuario_anulacion or (:old.id_usuario_anulacion is null and :new.id_usuario_anulacion is not null) or (:old.id_usuario_anulacion is not null and :new.id_usuario_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'id_usuario_anulacion',
        fn_aud_num(:old.id_usuario_anulacion), fn_aud_num(:new.id_usuario_anulacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
    if (:old.fecha_anulacion <> :new.fecha_anulacion or (:old.fecha_anulacion is null and :new.fecha_anulacion is not null) or (:old.fecha_anulacion is not null and :new.fecha_anulacion is null)) then
      pr_auditar(:new.id_empresa, 'EGRESO', fn_aud_num(:new.id_egreso), 'UPDATE', 'fecha_anulacion',
        fn_aud_ts(:old.fecha_anulacion), fn_aud_ts(:new.fecha_anulacion), :new.motivo_anulacion, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_plan_pago
after insert or update on plan_pago
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'INSERT', 'Alta del registro', null,
      'id_plan_pago=' || fn_aud_num(:new.id_plan_pago) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'deuda_total_gs=' || fn_aud_num(:new.deuda_total_gs) || '; ' ||
        'entrega_pct=' || fn_aud_num(:new.entrega_pct) || '; ' ||
        'entrega_gs=' || fn_aud_num(:new.entrega_gs) || '; ' ||
        'saldo_financiado_gs=' || fn_aud_num(:new.saldo_financiado_gs) || '; ' ||
        'cantidad_cuotas=' || fn_aud_num(:new.cantidad_cuotas) || '; ' ||
        'interes_anual_pct=' || fn_aud_num(:new.interes_anual_pct) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'fecha_confirmacion=' || fn_aud_ts(:new.fecha_confirmacion) || '; ' ||
        'fecha_inicio=' || fn_aud_ts(:new.fecha_inicio) || '; ' ||
        'fecha_cierre=' || fn_aud_ts(:new.fecha_cierre) || '; ' ||
        'motivo_cierre=' || :new.motivo_cierre || '; ' ||
        'id_usuario_cierre=' || fn_aud_num(:new.id_usuario_cierre),
      :new.motivo_cierre, :new.id_usuario);
  else
    if (:old.id_plan_pago <> :new.id_plan_pago or (:old.id_plan_pago is null and :new.id_plan_pago is not null) or (:old.id_plan_pago is not null and :new.id_plan_pago is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'id_plan_pago',
        fn_aud_num(:old.id_plan_pago), fn_aud_num(:new.id_plan_pago), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.deuda_total_gs <> :new.deuda_total_gs or (:old.deuda_total_gs is null and :new.deuda_total_gs is not null) or (:old.deuda_total_gs is not null and :new.deuda_total_gs is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'deuda_total_gs',
        fn_aud_num(:old.deuda_total_gs), fn_aud_num(:new.deuda_total_gs), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.entrega_pct <> :new.entrega_pct or (:old.entrega_pct is null and :new.entrega_pct is not null) or (:old.entrega_pct is not null and :new.entrega_pct is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'entrega_pct',
        fn_aud_num(:old.entrega_pct), fn_aud_num(:new.entrega_pct), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.entrega_gs <> :new.entrega_gs or (:old.entrega_gs is null and :new.entrega_gs is not null) or (:old.entrega_gs is not null and :new.entrega_gs is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'entrega_gs',
        fn_aud_num(:old.entrega_gs), fn_aud_num(:new.entrega_gs), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.saldo_financiado_gs <> :new.saldo_financiado_gs or (:old.saldo_financiado_gs is null and :new.saldo_financiado_gs is not null) or (:old.saldo_financiado_gs is not null and :new.saldo_financiado_gs is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'saldo_financiado_gs',
        fn_aud_num(:old.saldo_financiado_gs), fn_aud_num(:new.saldo_financiado_gs), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.cantidad_cuotas <> :new.cantidad_cuotas or (:old.cantidad_cuotas is null and :new.cantidad_cuotas is not null) or (:old.cantidad_cuotas is not null and :new.cantidad_cuotas is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'cantidad_cuotas',
        fn_aud_num(:old.cantidad_cuotas), fn_aud_num(:new.cantidad_cuotas), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.interes_anual_pct <> :new.interes_anual_pct or (:old.interes_anual_pct is null and :new.interes_anual_pct is not null) or (:old.interes_anual_pct is not null and :new.interes_anual_pct is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'interes_anual_pct',
        fn_aud_num(:old.interes_anual_pct), fn_aud_num(:new.interes_anual_pct), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_confirmacion <> :new.fecha_confirmacion or (:old.fecha_confirmacion is null and :new.fecha_confirmacion is not null) or (:old.fecha_confirmacion is not null and :new.fecha_confirmacion is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'fecha_confirmacion',
        fn_aud_ts(:old.fecha_confirmacion), fn_aud_ts(:new.fecha_confirmacion), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_inicio <> :new.fecha_inicio or (:old.fecha_inicio is null and :new.fecha_inicio is not null) or (:old.fecha_inicio is not null and :new.fecha_inicio is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'fecha_inicio',
        fn_aud_ts(:old.fecha_inicio), fn_aud_ts(:new.fecha_inicio), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_cierre <> :new.fecha_cierre or (:old.fecha_cierre is null and :new.fecha_cierre is not null) or (:old.fecha_cierre is not null and :new.fecha_cierre is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'fecha_cierre',
        fn_aud_ts(:old.fecha_cierre), fn_aud_ts(:new.fecha_cierre), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.motivo_cierre <> :new.motivo_cierre or (:old.motivo_cierre is null and :new.motivo_cierre is not null) or (:old.motivo_cierre is not null and :new.motivo_cierre is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'motivo_cierre',
        :old.motivo_cierre, :new.motivo_cierre, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_usuario_cierre <> :new.id_usuario_cierre or (:old.id_usuario_cierre is null and :new.id_usuario_cierre is not null) or (:old.id_usuario_cierre is not null and :new.id_usuario_cierre is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO', fn_aud_num(:new.id_plan_pago), 'UPDATE', 'id_usuario_cierre',
        fn_aud_num(:old.id_usuario_cierre), fn_aud_num(:new.id_usuario_cierre), :new.motivo_cierre, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_plan_pago_cuota
after insert or update on plan_pago_cuota
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'INSERT', 'Alta del registro', null,
      'id_cuota_plan=' || fn_aud_num(:new.id_cuota_plan) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_plan_pago=' || fn_aud_num(:new.id_plan_pago) || '; ' ||
        'nro_cuota=' || fn_aud_num(:new.nro_cuota) || '; ' ||
        'tipo=' || :new.tipo || '; ' ||
        'fecha_vencimiento=' || fn_aud_fecha(:new.fecha_vencimiento) || '; ' ||
        'monto_gs=' || fn_aud_num(:new.monto_gs) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'fecha_pago=' || fn_aud_fecha(:new.fecha_pago) || '; ' ||
        'id_pago=' || fn_aud_num(:new.id_pago),
      null, null);
  else
    if (:old.id_cuota_plan <> :new.id_cuota_plan or (:old.id_cuota_plan is null and :new.id_cuota_plan is not null) or (:old.id_cuota_plan is not null and :new.id_cuota_plan is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'id_cuota_plan',
        fn_aud_num(:old.id_cuota_plan), fn_aud_num(:new.id_cuota_plan), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), null, null);
    end if;
    if (:old.id_plan_pago <> :new.id_plan_pago or (:old.id_plan_pago is null and :new.id_plan_pago is not null) or (:old.id_plan_pago is not null and :new.id_plan_pago is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'id_plan_pago',
        fn_aud_num(:old.id_plan_pago), fn_aud_num(:new.id_plan_pago), null, null);
    end if;
    if (:old.nro_cuota <> :new.nro_cuota or (:old.nro_cuota is null and :new.nro_cuota is not null) or (:old.nro_cuota is not null and :new.nro_cuota is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'nro_cuota',
        fn_aud_num(:old.nro_cuota), fn_aud_num(:new.nro_cuota), null, null);
    end if;
    if (:old.tipo <> :new.tipo or (:old.tipo is null and :new.tipo is not null) or (:old.tipo is not null and :new.tipo is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'tipo',
        :old.tipo, :new.tipo, null, null);
    end if;
    if (:old.fecha_vencimiento <> :new.fecha_vencimiento or (:old.fecha_vencimiento is null and :new.fecha_vencimiento is not null) or (:old.fecha_vencimiento is not null and :new.fecha_vencimiento is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'fecha_vencimiento',
        fn_aud_fecha(:old.fecha_vencimiento), fn_aud_fecha(:new.fecha_vencimiento), null, null);
    end if;
    if (:old.monto_gs <> :new.monto_gs or (:old.monto_gs is null and :new.monto_gs is not null) or (:old.monto_gs is not null and :new.monto_gs is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'monto_gs',
        fn_aud_num(:old.monto_gs), fn_aud_num(:new.monto_gs), null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
    if (:old.fecha_pago <> :new.fecha_pago or (:old.fecha_pago is null and :new.fecha_pago is not null) or (:old.fecha_pago is not null and :new.fecha_pago is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'fecha_pago',
        fn_aud_fecha(:old.fecha_pago), fn_aud_fecha(:new.fecha_pago), null, null);
    end if;
    if (:old.id_pago <> :new.id_pago or (:old.id_pago is null and :new.id_pago is not null) or (:old.id_pago is not null and :new.id_pago is null)) then
      pr_auditar(:new.id_empresa, 'PLAN_PAGO_CUOTA', fn_aud_num(:new.id_cuota_plan), 'UPDATE', 'id_pago',
        fn_aud_num(:old.id_pago), fn_aud_num(:new.id_pago), null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_intimacion
after insert or update on intimacion
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'INSERT', 'Alta del registro', null,
      'id_intimacion=' || fn_aud_num(:new.id_intimacion) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'medio=' || :new.medio || '; ' ||
        'numero_constancia=' || :new.numero_constancia || '; ' ||
        'deuda_acumulada_gs=' || fn_aud_num(:new.deuda_acumulada_gs) || '; ' ||
        'recargos_gs=' || fn_aud_num(:new.recargos_gs) || '; ' ||
        'costo_desconexion_gs=' || fn_aud_num(:new.costo_desconexion_gs) || '; ' ||
        'costo_reconexion_gs=' || fn_aud_num(:new.costo_reconexion_gs) || '; ' ||
        'plazo_dias=' || fn_aud_num(:new.plazo_dias) || '; ' ||
        'plazo_tipo=' || :new.plazo_tipo || '; ' ||
        'fecha_emision=' || fn_aud_fecha(:new.fecha_emision) || '; ' ||
        'fecha_notificacion=' || fn_aud_fecha(:new.fecha_notificacion) || '; ' ||
        'fecha_recepcion=' || fn_aud_fecha(:new.fecha_recepcion) || '; ' ||
        'fecha_prorroga=' || fn_aud_fecha(:new.fecha_prorroga) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'motivo_cierre=' || :new.motivo_cierre,
      :new.motivo_cierre, :new.id_usuario);
  else
    if (:old.id_intimacion <> :new.id_intimacion or (:old.id_intimacion is null and :new.id_intimacion is not null) or (:old.id_intimacion is not null and :new.id_intimacion is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'id_intimacion',
        fn_aud_num(:old.id_intimacion), fn_aud_num(:new.id_intimacion), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.medio <> :new.medio or (:old.medio is null and :new.medio is not null) or (:old.medio is not null and :new.medio is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'medio',
        :old.medio, :new.medio, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.numero_constancia <> :new.numero_constancia or (:old.numero_constancia is null and :new.numero_constancia is not null) or (:old.numero_constancia is not null and :new.numero_constancia is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'numero_constancia',
        :old.numero_constancia, :new.numero_constancia, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.deuda_acumulada_gs <> :new.deuda_acumulada_gs or (:old.deuda_acumulada_gs is null and :new.deuda_acumulada_gs is not null) or (:old.deuda_acumulada_gs is not null and :new.deuda_acumulada_gs is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'deuda_acumulada_gs',
        fn_aud_num(:old.deuda_acumulada_gs), fn_aud_num(:new.deuda_acumulada_gs), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.recargos_gs <> :new.recargos_gs or (:old.recargos_gs is null and :new.recargos_gs is not null) or (:old.recargos_gs is not null and :new.recargos_gs is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'recargos_gs',
        fn_aud_num(:old.recargos_gs), fn_aud_num(:new.recargos_gs), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.costo_desconexion_gs <> :new.costo_desconexion_gs or (:old.costo_desconexion_gs is null and :new.costo_desconexion_gs is not null) or (:old.costo_desconexion_gs is not null and :new.costo_desconexion_gs is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'costo_desconexion_gs',
        fn_aud_num(:old.costo_desconexion_gs), fn_aud_num(:new.costo_desconexion_gs), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.costo_reconexion_gs <> :new.costo_reconexion_gs or (:old.costo_reconexion_gs is null and :new.costo_reconexion_gs is not null) or (:old.costo_reconexion_gs is not null and :new.costo_reconexion_gs is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'costo_reconexion_gs',
        fn_aud_num(:old.costo_reconexion_gs), fn_aud_num(:new.costo_reconexion_gs), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.plazo_dias <> :new.plazo_dias or (:old.plazo_dias is null and :new.plazo_dias is not null) or (:old.plazo_dias is not null and :new.plazo_dias is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'plazo_dias',
        fn_aud_num(:old.plazo_dias), fn_aud_num(:new.plazo_dias), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.plazo_tipo <> :new.plazo_tipo or (:old.plazo_tipo is null and :new.plazo_tipo is not null) or (:old.plazo_tipo is not null and :new.plazo_tipo is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'plazo_tipo',
        :old.plazo_tipo, :new.plazo_tipo, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_emision <> :new.fecha_emision or (:old.fecha_emision is null and :new.fecha_emision is not null) or (:old.fecha_emision is not null and :new.fecha_emision is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'fecha_emision',
        fn_aud_fecha(:old.fecha_emision), fn_aud_fecha(:new.fecha_emision), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_notificacion <> :new.fecha_notificacion or (:old.fecha_notificacion is null and :new.fecha_notificacion is not null) or (:old.fecha_notificacion is not null and :new.fecha_notificacion is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'fecha_notificacion',
        fn_aud_fecha(:old.fecha_notificacion), fn_aud_fecha(:new.fecha_notificacion), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_recepcion <> :new.fecha_recepcion or (:old.fecha_recepcion is null and :new.fecha_recepcion is not null) or (:old.fecha_recepcion is not null and :new.fecha_recepcion is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'fecha_recepcion',
        fn_aud_fecha(:old.fecha_recepcion), fn_aud_fecha(:new.fecha_recepcion), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_prorroga <> :new.fecha_prorroga or (:old.fecha_prorroga is null and :new.fecha_prorroga is not null) or (:old.fecha_prorroga is not null and :new.fecha_prorroga is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'fecha_prorroga',
        fn_aud_fecha(:old.fecha_prorroga), fn_aud_fecha(:new.fecha_prorroga), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.motivo_cierre <> :new.motivo_cierre or (:old.motivo_cierre is null and :new.motivo_cierre is not null) or (:old.motivo_cierre is not null and :new.motivo_cierre is null)) then
      pr_auditar(:new.id_empresa, 'INTIMACION', fn_aud_num(:new.id_intimacion), 'UPDATE', 'motivo_cierre',
        :old.motivo_cierre, :new.motivo_cierre, :new.motivo_cierre, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_config_pago_empresa
after insert or update or delete on config_pago_empresa
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'INSERT', 'Alta del registro', null,
      'id_config=' || fn_aud_num(:new.id_config) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_proveedor=' || fn_aud_num(:new.id_proveedor) || '; ' ||
        'ambiente=' || :new.ambiente || '; ' ||
        'clave_publica=' || :new.clave_publica || '; ' ||
        'clave_privada_cifrada=' || '***' || '; ' ||
        'url_base=' || :new.url_base || '; ' ||
        'url_confirmacion=' || :new.url_confirmacion || '; ' ||
        'url_retorno=' || :new.url_retorno || '; ' ||
        'url_cancelacion=' || :new.url_cancelacion || '; ' ||
        'minutos_espera=' || fn_aud_num(:new.minutos_espera) || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'es_principal=' || :new.es_principal || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'observacion=' || :new.observacion,
      null, :new.id_usuario);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:old.id_config), 'DELETE', 'Baja del registro',
      'id_config=' || fn_aud_num(:old.id_config) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'id_proveedor=' || fn_aud_num(:old.id_proveedor) || '; ' ||
        'ambiente=' || :old.ambiente || '; ' ||
        'clave_publica=' || :old.clave_publica || '; ' ||
        'clave_privada_cifrada=' || '***' || '; ' ||
        'url_base=' || :old.url_base || '; ' ||
        'url_confirmacion=' || :old.url_confirmacion || '; ' ||
        'url_retorno=' || :old.url_retorno || '; ' ||
        'url_cancelacion=' || :old.url_cancelacion || '; ' ||
        'minutos_espera=' || fn_aud_num(:old.minutos_espera) || '; ' ||
        'estado=' || :old.estado || '; ' ||
        'es_principal=' || :old.es_principal || '; ' ||
        'id_usuario=' || fn_aud_num(:old.id_usuario) || '; ' ||
        'observacion=' || :old.observacion,
      null, null, :old.id_usuario);
  else
    if (:old.id_config <> :new.id_config or (:old.id_config is null and :new.id_config is not null) or (:old.id_config is not null and :new.id_config is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'id_config',
        fn_aud_num(:old.id_config), fn_aud_num(:new.id_config), null, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, :new.id_usuario);
    end if;
    if (:old.id_proveedor <> :new.id_proveedor or (:old.id_proveedor is null and :new.id_proveedor is not null) or (:old.id_proveedor is not null and :new.id_proveedor is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'id_proveedor',
        fn_aud_num(:old.id_proveedor), fn_aud_num(:new.id_proveedor), null, :new.id_usuario);
    end if;
    if (:old.ambiente <> :new.ambiente or (:old.ambiente is null and :new.ambiente is not null) or (:old.ambiente is not null and :new.ambiente is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'ambiente',
        :old.ambiente, :new.ambiente, null, :new.id_usuario);
    end if;
    if (:old.clave_publica <> :new.clave_publica or (:old.clave_publica is null and :new.clave_publica is not null) or (:old.clave_publica is not null and :new.clave_publica is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'clave_publica',
        :old.clave_publica, :new.clave_publica, null, :new.id_usuario);
    end if;
    if (:old.clave_privada_cifrada <> :new.clave_privada_cifrada or (:old.clave_privada_cifrada is null and :new.clave_privada_cifrada is not null) or (:old.clave_privada_cifrada is not null and :new.clave_privada_cifrada is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'clave_privada_cifrada',
        '***', '***', null, :new.id_usuario);
    end if;
    if (:old.url_base <> :new.url_base or (:old.url_base is null and :new.url_base is not null) or (:old.url_base is not null and :new.url_base is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'url_base',
        :old.url_base, :new.url_base, null, :new.id_usuario);
    end if;
    if (:old.url_confirmacion <> :new.url_confirmacion or (:old.url_confirmacion is null and :new.url_confirmacion is not null) or (:old.url_confirmacion is not null and :new.url_confirmacion is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'url_confirmacion',
        :old.url_confirmacion, :new.url_confirmacion, null, :new.id_usuario);
    end if;
    if (:old.url_retorno <> :new.url_retorno or (:old.url_retorno is null and :new.url_retorno is not null) or (:old.url_retorno is not null and :new.url_retorno is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'url_retorno',
        :old.url_retorno, :new.url_retorno, null, :new.id_usuario);
    end if;
    if (:old.url_cancelacion <> :new.url_cancelacion or (:old.url_cancelacion is null and :new.url_cancelacion is not null) or (:old.url_cancelacion is not null and :new.url_cancelacion is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'url_cancelacion',
        :old.url_cancelacion, :new.url_cancelacion, null, :new.id_usuario);
    end if;
    if (:old.minutos_espera <> :new.minutos_espera or (:old.minutos_espera is null and :new.minutos_espera is not null) or (:old.minutos_espera is not null and :new.minutos_espera is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'minutos_espera',
        fn_aud_num(:old.minutos_espera), fn_aud_num(:new.minutos_espera), null, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, :new.id_usuario);
    end if;
    if (:old.es_principal <> :new.es_principal or (:old.es_principal is null and :new.es_principal is not null) or (:old.es_principal is not null and :new.es_principal is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'es_principal',
        :old.es_principal, :new.es_principal, null, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), null, :new.id_usuario);
    end if;
    if (:old.observacion <> :new.observacion or (:old.observacion is null and :new.observacion is not null) or (:old.observacion is not null and :new.observacion is null)) then
      pr_auditar(:new.id_empresa, 'CONFIG_PAGO_EMPRESA', fn_aud_num(:new.id_config), 'UPDATE', 'observacion',
        :old.observacion, :new.observacion, null, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_pedido_pago
after insert or update on pedido_pago
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'INSERT', 'Alta del registro', null,
      'id_pedido=' || fn_aud_num(:new.id_pedido) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_config=' || fn_aud_num(:new.id_config) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'monto_gs=' || fn_aud_num(:new.monto_gs) || '; ' ||
        'moneda=' || :new.moneda || '; ' ||
        'descripcion=' || :new.descripcion || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'id_externo=' || :new.id_externo || '; ' ||
        'fecha_limite=' || fn_aud_ts(:new.fecha_limite) || '; ' ||
        'fecha_respuesta=' || fn_aud_ts(:new.fecha_respuesta) || '; ' ||
        'codigo_respuesta=' || :new.codigo_respuesta || '; ' ||
        'descripcion_respuesta=' || :new.descripcion_respuesta || '; ' ||
        'codigo_autorizacion=' || :new.codigo_autorizacion || '; ' ||
        'numero_ticket=' || :new.numero_ticket || '; ' ||
        'tipo_medio=' || :new.tipo_medio || '; ' ||
        'origen_tarjeta=' || :new.origen_tarjeta || '; ' ||
        'indice_riesgo=' || fn_aud_num(:new.indice_riesgo) || '; ' ||
        'tipo_reversa=' || :new.tipo_reversa || '; ' ||
        'id_pago=' || fn_aud_num(:new.id_pago) || '; ' ||
        'motivo_cierre=' || :new.motivo_cierre,
      :new.motivo_cierre, :new.id_usuario);
  else
    if (:old.id_pedido <> :new.id_pedido or (:old.id_pedido is null and :new.id_pedido is not null) or (:old.id_pedido is not null and :new.id_pedido is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'id_pedido',
        fn_aud_num(:old.id_pedido), fn_aud_num(:new.id_pedido), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_config <> :new.id_config or (:old.id_config is null and :new.id_config is not null) or (:old.id_config is not null and :new.id_config is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'id_config',
        fn_aud_num(:old.id_config), fn_aud_num(:new.id_config), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.monto_gs <> :new.monto_gs or (:old.monto_gs is null and :new.monto_gs is not null) or (:old.monto_gs is not null and :new.monto_gs is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'monto_gs',
        fn_aud_num(:old.monto_gs), fn_aud_num(:new.monto_gs), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.moneda <> :new.moneda or (:old.moneda is null and :new.moneda is not null) or (:old.moneda is not null and :new.moneda is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'moneda',
        :old.moneda, :new.moneda, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.descripcion <> :new.descripcion or (:old.descripcion is null and :new.descripcion is not null) or (:old.descripcion is not null and :new.descripcion is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'descripcion',
        :old.descripcion, :new.descripcion, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'estado',
        :old.estado, :new.estado, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_externo <> :new.id_externo or (:old.id_externo is null and :new.id_externo is not null) or (:old.id_externo is not null and :new.id_externo is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'id_externo',
        :old.id_externo, :new.id_externo, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_limite <> :new.fecha_limite or (:old.fecha_limite is null and :new.fecha_limite is not null) or (:old.fecha_limite is not null and :new.fecha_limite is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'fecha_limite',
        fn_aud_ts(:old.fecha_limite), fn_aud_ts(:new.fecha_limite), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.fecha_respuesta <> :new.fecha_respuesta or (:old.fecha_respuesta is null and :new.fecha_respuesta is not null) or (:old.fecha_respuesta is not null and :new.fecha_respuesta is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'fecha_respuesta',
        fn_aud_ts(:old.fecha_respuesta), fn_aud_ts(:new.fecha_respuesta), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.codigo_respuesta <> :new.codigo_respuesta or (:old.codigo_respuesta is null and :new.codigo_respuesta is not null) or (:old.codigo_respuesta is not null and :new.codigo_respuesta is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'codigo_respuesta',
        :old.codigo_respuesta, :new.codigo_respuesta, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.descripcion_respuesta <> :new.descripcion_respuesta or (:old.descripcion_respuesta is null and :new.descripcion_respuesta is not null) or (:old.descripcion_respuesta is not null and :new.descripcion_respuesta is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'descripcion_respuesta',
        :old.descripcion_respuesta, :new.descripcion_respuesta, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.codigo_autorizacion <> :new.codigo_autorizacion or (:old.codigo_autorizacion is null and :new.codigo_autorizacion is not null) or (:old.codigo_autorizacion is not null and :new.codigo_autorizacion is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'codigo_autorizacion',
        :old.codigo_autorizacion, :new.codigo_autorizacion, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.numero_ticket <> :new.numero_ticket or (:old.numero_ticket is null and :new.numero_ticket is not null) or (:old.numero_ticket is not null and :new.numero_ticket is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'numero_ticket',
        :old.numero_ticket, :new.numero_ticket, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.tipo_medio <> :new.tipo_medio or (:old.tipo_medio is null and :new.tipo_medio is not null) or (:old.tipo_medio is not null and :new.tipo_medio is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'tipo_medio',
        :old.tipo_medio, :new.tipo_medio, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.origen_tarjeta <> :new.origen_tarjeta or (:old.origen_tarjeta is null and :new.origen_tarjeta is not null) or (:old.origen_tarjeta is not null and :new.origen_tarjeta is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'origen_tarjeta',
        :old.origen_tarjeta, :new.origen_tarjeta, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.indice_riesgo <> :new.indice_riesgo or (:old.indice_riesgo is null and :new.indice_riesgo is not null) or (:old.indice_riesgo is not null and :new.indice_riesgo is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'indice_riesgo',
        fn_aud_num(:old.indice_riesgo), fn_aud_num(:new.indice_riesgo), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.tipo_reversa <> :new.tipo_reversa or (:old.tipo_reversa is null and :new.tipo_reversa is not null) or (:old.tipo_reversa is not null and :new.tipo_reversa is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'tipo_reversa',
        :old.tipo_reversa, :new.tipo_reversa, :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.id_pago <> :new.id_pago or (:old.id_pago is null and :new.id_pago is not null) or (:old.id_pago is not null and :new.id_pago is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'id_pago',
        fn_aud_num(:old.id_pago), fn_aud_num(:new.id_pago), :new.motivo_cierre, :new.id_usuario);
    end if;
    if (:old.motivo_cierre <> :new.motivo_cierre or (:old.motivo_cierre is null and :new.motivo_cierre is not null) or (:old.motivo_cierre is not null and :new.motivo_cierre is null)) then
      pr_auditar(:new.id_empresa, 'PEDIDO_PAGO', fn_aud_num(:new.id_pedido), 'UPDATE', 'motivo_cierre',
        :old.motivo_cierre, :new.motivo_cierre, :new.motivo_cierre, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_plantilla_notificacion
after insert or update on plantilla_notificacion
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'PLANTILLA_NOTIFICACION', fn_aud_num(:new.id_plantilla), 'INSERT', 'Alta del registro', null,
      'id_plantilla=' || fn_aud_num(:new.id_plantilla) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_tipo_notificacion=' || fn_aud_num(:new.id_tipo_notificacion) || '; ' ||
        'canal=' || :new.canal || '; ' ||
        'asunto=' || :new.asunto || '; ' ||
        'cuerpo=' || :new.cuerpo || '; ' ||
        'estado=' || :new.estado,
      null, null);
  else
    if (:old.id_plantilla <> :new.id_plantilla or (:old.id_plantilla is null and :new.id_plantilla is not null) or (:old.id_plantilla is not null and :new.id_plantilla is null)) then
      pr_auditar(:new.id_empresa, 'PLANTILLA_NOTIFICACION', fn_aud_num(:new.id_plantilla), 'UPDATE', 'id_plantilla',
        fn_aud_num(:old.id_plantilla), fn_aud_num(:new.id_plantilla), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'PLANTILLA_NOTIFICACION', fn_aud_num(:new.id_plantilla), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.id_tipo_notificacion <> :new.id_tipo_notificacion or (:old.id_tipo_notificacion is null and :new.id_tipo_notificacion is not null) or (:old.id_tipo_notificacion is not null and :new.id_tipo_notificacion is null)) then
      pr_auditar(:new.id_empresa, 'PLANTILLA_NOTIFICACION', fn_aud_num(:new.id_plantilla), 'UPDATE', 'id_tipo_notificacion',
        fn_aud_num(:old.id_tipo_notificacion), fn_aud_num(:new.id_tipo_notificacion), null, null);
    end if;
    if (:old.canal <> :new.canal or (:old.canal is null and :new.canal is not null) or (:old.canal is not null and :new.canal is null)) then
      pr_auditar(:new.id_empresa, 'PLANTILLA_NOTIFICACION', fn_aud_num(:new.id_plantilla), 'UPDATE', 'canal',
        :old.canal, :new.canal, null, null);
    end if;
    if (:old.asunto <> :new.asunto or (:old.asunto is null and :new.asunto is not null) or (:old.asunto is not null and :new.asunto is null)) then
      pr_auditar(:new.id_empresa, 'PLANTILLA_NOTIFICACION', fn_aud_num(:new.id_plantilla), 'UPDATE', 'asunto',
        :old.asunto, :new.asunto, null, null);
    end if;
    if (:old.cuerpo <> :new.cuerpo or (:old.cuerpo is null and :new.cuerpo is not null) or (:old.cuerpo is not null and :new.cuerpo is null)) then
      pr_auditar(:new.id_empresa, 'PLANTILLA_NOTIFICACION', fn_aud_num(:new.id_plantilla), 'UPDATE', 'cuerpo',
        :old.cuerpo, :new.cuerpo, null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'PLANTILLA_NOTIFICACION', fn_aud_num(:new.id_plantilla), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_tasa_retributiva
after insert or update on tasa_retributiva
for each row
begin
  if inserting then
    pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'INSERT', 'Alta del registro', null,
      'id_tasa=' || fn_aud_num(:new.id_tasa) || '; ' ||
        'id_regimen=' || fn_aud_num(:new.id_regimen) || '; ' ||
        'id_tipo_prestadora=' || fn_aud_num(:new.id_tipo_prestadora) || '; ' ||
        'conexiones_umbral=' || fn_aud_num(:new.conexiones_umbral) || '; ' ||
        'porcentaje=' || fn_aud_num(:new.porcentaje) || '; ' ||
        'resolucion_erssan=' || :new.resolucion_erssan || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'fecha_vigencia_desde=' || fn_aud_fecha(:new.fecha_vigencia_desde) || '; ' ||
        'fecha_vigencia_hasta=' || fn_aud_fecha(:new.fecha_vigencia_hasta) || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario) || '; ' ||
        'observacion=' || :new.observacion,
      null, :new.id_usuario);
  else
    if (:old.id_tasa <> :new.id_tasa or (:old.id_tasa is null and :new.id_tasa is not null) or (:old.id_tasa is not null and :new.id_tasa is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'id_tasa',
        fn_aud_num(:old.id_tasa), fn_aud_num(:new.id_tasa), null, :new.id_usuario);
    end if;
    if (:old.id_regimen <> :new.id_regimen or (:old.id_regimen is null and :new.id_regimen is not null) or (:old.id_regimen is not null and :new.id_regimen is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'id_regimen',
        fn_aud_num(:old.id_regimen), fn_aud_num(:new.id_regimen), null, :new.id_usuario);
    end if;
    if (:old.id_tipo_prestadora <> :new.id_tipo_prestadora or (:old.id_tipo_prestadora is null and :new.id_tipo_prestadora is not null) or (:old.id_tipo_prestadora is not null and :new.id_tipo_prestadora is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'id_tipo_prestadora',
        fn_aud_num(:old.id_tipo_prestadora), fn_aud_num(:new.id_tipo_prestadora), null, :new.id_usuario);
    end if;
    if (:old.conexiones_umbral <> :new.conexiones_umbral or (:old.conexiones_umbral is null and :new.conexiones_umbral is not null) or (:old.conexiones_umbral is not null and :new.conexiones_umbral is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'conexiones_umbral',
        fn_aud_num(:old.conexiones_umbral), fn_aud_num(:new.conexiones_umbral), null, :new.id_usuario);
    end if;
    if (:old.porcentaje <> :new.porcentaje or (:old.porcentaje is null and :new.porcentaje is not null) or (:old.porcentaje is not null and :new.porcentaje is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'porcentaje',
        fn_aud_num(:old.porcentaje), fn_aud_num(:new.porcentaje), null, :new.id_usuario);
    end if;
    if (:old.resolucion_erssan <> :new.resolucion_erssan or (:old.resolucion_erssan is null and :new.resolucion_erssan is not null) or (:old.resolucion_erssan is not null and :new.resolucion_erssan is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'resolucion_erssan',
        :old.resolucion_erssan, :new.resolucion_erssan, null, :new.id_usuario);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, :new.id_usuario);
    end if;
    if (:old.fecha_vigencia_desde <> :new.fecha_vigencia_desde or (:old.fecha_vigencia_desde is null and :new.fecha_vigencia_desde is not null) or (:old.fecha_vigencia_desde is not null and :new.fecha_vigencia_desde is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'fecha_vigencia_desde',
        fn_aud_fecha(:old.fecha_vigencia_desde), fn_aud_fecha(:new.fecha_vigencia_desde), null, :new.id_usuario);
    end if;
    if (:old.fecha_vigencia_hasta <> :new.fecha_vigencia_hasta or (:old.fecha_vigencia_hasta is null and :new.fecha_vigencia_hasta is not null) or (:old.fecha_vigencia_hasta is not null and :new.fecha_vigencia_hasta is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'fecha_vigencia_hasta',
        fn_aud_fecha(:old.fecha_vigencia_hasta), fn_aud_fecha(:new.fecha_vigencia_hasta), null, :new.id_usuario);
    end if;
    if (:old.id_usuario <> :new.id_usuario or (:old.id_usuario is null and :new.id_usuario is not null) or (:old.id_usuario is not null and :new.id_usuario is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'id_usuario',
        fn_aud_num(:old.id_usuario), fn_aud_num(:new.id_usuario), null, :new.id_usuario);
    end if;
    if (:old.observacion <> :new.observacion or (:old.observacion is null and :new.observacion is not null) or (:old.observacion is not null and :new.observacion is null)) then
      pr_auditar(fn_empresa_sistema, 'TASA_RETRIBUTIVA', fn_aud_num(:new.id_tasa), 'UPDATE', 'observacion',
        :old.observacion, :new.observacion, null, :new.id_usuario);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_feriado
after insert or delete on feriado
for each row
begin
  if inserting then
    pr_auditar(fn_empresa_sistema, 'FERIADO', fn_aud_fecha(:new.fecha), 'INSERT', 'Alta del registro', null,
      'fecha=' || fn_aud_fecha(:new.fecha) || '; ' ||
        'descripcion=' || :new.descripcion || '; ' ||
        'fuente=' || :new.fuente || '; ' ||
        'confirmado=' || :new.confirmado || '; ' ||
        'id_usuario=' || fn_aud_num(:new.id_usuario),
      null, :new.id_usuario);
  elsif deleting then
    pr_auditar(fn_empresa_sistema, 'FERIADO', fn_aud_fecha(:old.fecha), 'DELETE', 'Baja del registro',
      'fecha=' || fn_aud_fecha(:old.fecha) || '; ' ||
        'descripcion=' || :old.descripcion || '; ' ||
        'fuente=' || :old.fuente || '; ' ||
        'confirmado=' || :old.confirmado || '; ' ||
        'id_usuario=' || fn_aud_num(:old.id_usuario),
      null, null, :old.id_usuario);
  end if;
end;
/

create or replace trigger trg_aud_proveedor_pago
after insert or update on proveedor_pago
for each row
begin
  if inserting then
    pr_auditar(fn_empresa_sistema, 'PROVEEDOR_PAGO', fn_aud_num(:new.id_proveedor), 'INSERT', 'Alta del registro', null,
      'id_proveedor=' || fn_aud_num(:new.id_proveedor) || '; ' ||
        'codigo=' || :new.codigo || '; ' ||
        'nombre=' || :new.nombre || '; ' ||
        'version_api=' || :new.version_api || '; ' ||
        'estado=' || :new.estado || '; ' ||
        'observacion=' || :new.observacion,
      null, null);
  else
    if (:old.id_proveedor <> :new.id_proveedor or (:old.id_proveedor is null and :new.id_proveedor is not null) or (:old.id_proveedor is not null and :new.id_proveedor is null)) then
      pr_auditar(fn_empresa_sistema, 'PROVEEDOR_PAGO', fn_aud_num(:new.id_proveedor), 'UPDATE', 'id_proveedor',
        fn_aud_num(:old.id_proveedor), fn_aud_num(:new.id_proveedor), null, null);
    end if;
    if (:old.codigo <> :new.codigo or (:old.codigo is null and :new.codigo is not null) or (:old.codigo is not null and :new.codigo is null)) then
      pr_auditar(fn_empresa_sistema, 'PROVEEDOR_PAGO', fn_aud_num(:new.id_proveedor), 'UPDATE', 'codigo',
        :old.codigo, :new.codigo, null, null);
    end if;
    if (:old.nombre <> :new.nombre or (:old.nombre is null and :new.nombre is not null) or (:old.nombre is not null and :new.nombre is null)) then
      pr_auditar(fn_empresa_sistema, 'PROVEEDOR_PAGO', fn_aud_num(:new.id_proveedor), 'UPDATE', 'nombre',
        :old.nombre, :new.nombre, null, null);
    end if;
    if (:old.version_api <> :new.version_api or (:old.version_api is null and :new.version_api is not null) or (:old.version_api is not null and :new.version_api is null)) then
      pr_auditar(fn_empresa_sistema, 'PROVEEDOR_PAGO', fn_aud_num(:new.id_proveedor), 'UPDATE', 'version_api',
        :old.version_api, :new.version_api, null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(fn_empresa_sistema, 'PROVEEDOR_PAGO', fn_aud_num(:new.id_proveedor), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
    if (:old.observacion <> :new.observacion or (:old.observacion is null and :new.observacion is not null) or (:old.observacion is not null and :new.observacion is null)) then
      pr_auditar(fn_empresa_sistema, 'PROVEEDOR_PAGO', fn_aud_num(:new.id_proveedor), 'UPDATE', 'observacion',
        :old.observacion, :new.observacion, null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_plan_servicio
after update on plan_servicio
for each row
begin
  if updating then
    if (:old.id_plan <> :new.id_plan or (:old.id_plan is null and :new.id_plan is not null) or (:old.id_plan is not null and :new.id_plan is null)) then
      pr_auditar(fn_empresa_sistema, 'PLAN_SERVICIO', fn_aud_num(:new.id_plan), 'UPDATE', 'id_plan',
        fn_aud_num(:old.id_plan), fn_aud_num(:new.id_plan), null, null);
    end if;
    if (:old.codigo <> :new.codigo or (:old.codigo is null and :new.codigo is not null) or (:old.codigo is not null and :new.codigo is null)) then
      pr_auditar(fn_empresa_sistema, 'PLAN_SERVICIO', fn_aud_num(:new.id_plan), 'UPDATE', 'codigo',
        :old.codigo, :new.codigo, null, null);
    end if;
    if (:old.nombre <> :new.nombre or (:old.nombre is null and :new.nombre is not null) or (:old.nombre is not null and :new.nombre is null)) then
      pr_auditar(fn_empresa_sistema, 'PLAN_SERVICIO', fn_aud_num(:new.id_plan), 'UPDATE', 'nombre',
        :old.nombre, :new.nombre, null, null);
    end if;
    if (:old.descripcion <> :new.descripcion or (:old.descripcion is null and :new.descripcion is not null) or (:old.descripcion is not null and :new.descripcion is null)) then
      pr_auditar(fn_empresa_sistema, 'PLAN_SERVICIO', fn_aud_num(:new.id_plan), 'UPDATE', 'descripcion',
        :old.descripcion, :new.descripcion, null, null);
    end if;
    if (:old.incluye_medicion <> :new.incluye_medicion or (:old.incluye_medicion is null and :new.incluye_medicion is not null) or (:old.incluye_medicion is not null and :new.incluye_medicion is null)) then
      pr_auditar(fn_empresa_sistema, 'PLAN_SERVICIO', fn_aud_num(:new.id_plan), 'UPDATE', 'incluye_medicion',
        :old.incluye_medicion, :new.incluye_medicion, null, null);
    end if;
    if (:old.incluye_dashboards <> :new.incluye_dashboards or (:old.incluye_dashboards is null and :new.incluye_dashboards is not null) or (:old.incluye_dashboards is not null and :new.incluye_dashboards is null)) then
      pr_auditar(fn_empresa_sistema, 'PLAN_SERVICIO', fn_aud_num(:new.id_plan), 'UPDATE', 'incluye_dashboards',
        :old.incluye_dashboards, :new.incluye_dashboards, null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(fn_empresa_sistema, 'PLAN_SERVICIO', fn_aud_num(:new.id_plan), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
  end if;
end;
/

create or replace trigger trg_aud_parametro
after update on parametro
for each row
begin
  if updating then
    if (:old.id_parametro <> :new.id_parametro or (:old.id_parametro is null and :new.id_parametro is not null) or (:old.id_parametro is not null and :new.id_parametro is null)) then
      pr_auditar(fn_empresa_sistema, 'PARAMETRO', fn_aud_num(:new.id_parametro), 'UPDATE', 'id_parametro',
        fn_aud_num(:old.id_parametro), fn_aud_num(:new.id_parametro), null, null);
    end if;
    if (:old.codigo <> :new.codigo or (:old.codigo is null and :new.codigo is not null) or (:old.codigo is not null and :new.codigo is null)) then
      pr_auditar(fn_empresa_sistema, 'PARAMETRO', fn_aud_num(:new.id_parametro), 'UPDATE', 'codigo',
        :old.codigo, :new.codigo, null, null);
    end if;
    if (:old.nombre <> :new.nombre or (:old.nombre is null and :new.nombre is not null) or (:old.nombre is not null and :new.nombre is null)) then
      pr_auditar(fn_empresa_sistema, 'PARAMETRO', fn_aud_num(:new.id_parametro), 'UPDATE', 'nombre',
        :old.nombre, :new.nombre, null, null);
    end if;
    if (:old.descripcion <> :new.descripcion or (:old.descripcion is null and :new.descripcion is not null) or (:old.descripcion is not null and :new.descripcion is null)) then
      pr_auditar(fn_empresa_sistema, 'PARAMETRO', fn_aud_num(:new.id_parametro), 'UPDATE', 'descripcion',
        :old.descripcion, :new.descripcion, null, null);
    end if;
    if (:old.unidad <> :new.unidad or (:old.unidad is null and :new.unidad is not null) or (:old.unidad is not null and :new.unidad is null)) then
      pr_auditar(fn_empresa_sistema, 'PARAMETRO', fn_aud_num(:new.id_parametro), 'UPDATE', 'unidad',
        :old.unidad, :new.unidad, null, null);
    end if;
    if (:old.valor_defecto <> :new.valor_defecto or (:old.valor_defecto is null and :new.valor_defecto is not null) or (:old.valor_defecto is not null and :new.valor_defecto is null)) then
      pr_auditar(fn_empresa_sistema, 'PARAMETRO', fn_aud_num(:new.id_parametro), 'UPDATE', 'valor_defecto',
        fn_aud_num(:old.valor_defecto), fn_aud_num(:new.valor_defecto), null, null);
    end if;
    if (:old.valor_minimo <> :new.valor_minimo or (:old.valor_minimo is null and :new.valor_minimo is not null) or (:old.valor_minimo is not null and :new.valor_minimo is null)) then
      pr_auditar(fn_empresa_sistema, 'PARAMETRO', fn_aud_num(:new.id_parametro), 'UPDATE', 'valor_minimo',
        fn_aud_num(:old.valor_minimo), fn_aud_num(:new.valor_minimo), null, null);
    end if;
    if (:old.valor_maximo <> :new.valor_maximo or (:old.valor_maximo is null and :new.valor_maximo is not null) or (:old.valor_maximo is not null and :new.valor_maximo is null)) then
      pr_auditar(fn_empresa_sistema, 'PARAMETRO', fn_aud_num(:new.id_parametro), 'UPDATE', 'valor_maximo',
        fn_aud_num(:old.valor_maximo), fn_aud_num(:new.valor_maximo), null, null);
    end if;
  end if;
end;
/

begin
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
  end loop;
end;
/

-- ---------------------------------------------------------------------
-- Auditoria de la base de datos (cambios de estructura)
-- ---------------------------------------------------------------------

create or replace procedure pr_auditar_db(p_evento varchar2, p_objeto varchar2, p_detalle varchar2)
is
  pragma autonomous_transaction;
  v_empresa  number;
  v_usuario  number;
begin
  v_empresa := fn_empresa_sistema;
  v_usuario := fn_actor_auditoria(v_empresa, null);

  insert into auditoria_db
    (id_empresa, id_usuario, usuario_db, evento, objeto_afectado, resultado, ip, detalle)
  values
    (v_empresa, v_usuario, substrb(sys_context('USERENV', 'SESSION_USER'), 1, 120),
     substrb(p_evento, 1, 38), substrb(p_objeto, 1, 190), 'EXITO',
     substrb(sys_context('USERENV', 'IP_ADDRESS'), 1, 44), substrb(p_detalle, 1, 3990));
  commit;
exception
  when others then
    rollback;
end;
/

create or replace trigger trg_audit_ddl
after ddl on schema
begin
  pr_auditar_db(ora_sysevent, ora_dict_obj_type || ' ' || ora_dict_obj_name,
                'Sentencia DDL ejecutada en el esquema');
end;
/

begin
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW')) loop
    execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
  end loop;
end;
/

prompt 06_auditoria.sql terminado
