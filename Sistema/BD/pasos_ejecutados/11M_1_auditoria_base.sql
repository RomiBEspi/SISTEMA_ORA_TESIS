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

create or replace view v_auditoria as
select a.id_auditoria,
       a.id_empresa,
       a.fecha_hora,
       a.id_usuario,
       u.nombre_usuario as usuario,
       a.accion,
       a.entidad,
       a.id_registro,
       a.detalle as columna,
       a.valor_anterior,
       a.valor_nuevo,
       a.motivo,
       a.ip
  from auditoria_aplicativo a
  join usuario u on u.id_usuario = a.id_usuario;

insert into permiso (codigo, nombre, descripcion) values ('AUDITORIA_PLATAFORMA_VER', 'Consultar la auditoria de todas las prestadoras', 'RF-34: la plataforma audita los registros de las prestadoras activas e inactivas');
insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p on (r.nombre, p.codigo) in (('ADMIN_PLATAFORMA', 'AUDITORIA_PLATAFORMA_VER'));
commit;
