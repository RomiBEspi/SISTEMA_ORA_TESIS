-- =====================================================================
-- AGUATERA - M09: PKG_DISPOSITIVO (CU-007, bloque 1: inventario de dispositivos) y vista V_APP_DISPOSITIVO
-- Requiere: permiso EXECUTE sobre SYS.DBMS_CRYPTO para AGUATERA (ver 24A_permiso_dbms_crypto.sql, ejecutado como ADMIN).
-- Ejecutar como AGUATERA. Repetible. No cambia tablas.
-- Codigos de error: -20230 a -20239.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_dispositivo as
  -- Registra un dispositivo en el inventario de la prestadora del actor (estado DISPONIBLE).
  -- Si es una placa LORA, genera su identificador (LORA-0001, ...) y una clave de 128 bits que se devuelve
  -- UNA SOLA VEZ (para cargarla en el firmware): despues no se vuelve a mostrar en ninguna pantalla.
  procedure crear_dispositivo(
    p_codigo_tipo       in  varchar2,
    p_modelo            in  varchar2,
    p_numero_serie      in  varchar2,
    p_fecha_adquisicion in  date,
    p_id_actor          in  number,
    p_id_dispositivo    out number,
    p_id_lora           out varchar2,
    p_clave_lora        out varchar2);

  -- Modifica el modelo y la fecha de adquisicion (el numero de serie y el tipo no se cambian)
  procedure modificar_dispositivo(
    p_id_dispositivo    in number,
    p_modelo            in varchar2,
    p_fecha_adquisicion in date,
    p_id_actor          in number);

  -- DISPONIBLE <-> AVERIADO, y cualquiera de los dos -> RETIRADO (definitivo).
  -- EN_USO lo manejan la instalacion y el reemplazo de dispositivos, no se cambia aqui.
  procedure cambiar_estado(p_id_dispositivo in number, p_estado in varchar2, p_id_actor in number);

  -- Genera una clave nueva para una placa LORA (la anterior deja de valer). La devuelve una sola vez.
  function regenerar_clave_lora(p_id_dispositivo in number, p_id_actor in number) return varchar2;
end pkg_dispositivo;
/

create or replace package body pkg_dispositivo as

  -- Prestadora del actor; el actor debe existir y estar ACTIVO
  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception
    when no_data_found then
      raise_application_error(-20230, 'El usuario que actua no existe o no esta activo');
  end;

  -- Bloquea el dispositivo y comprueba que sea de la prestadora del actor
  procedure cargar_dispositivo(p_id_dispositivo in number, p_id_actor in number,
                               p_id_empresa out number, p_estado out varchar2, p_codigo_tipo out varchar2) is
    v_empresa_actor number;
  begin
    begin
      select d.id_empresa, d.estado, t.codigo into p_id_empresa, p_estado, p_codigo_tipo
        from dispositivo d join tipo_dispositivo t on t.id_tipo_dispositivo = d.id_tipo_dispositivo
       where d.id_dispositivo = p_id_dispositivo for update of d.estado;
    exception
      when no_data_found then
        raise_application_error(-20234, 'El dispositivo no existe');
    end;
    v_empresa_actor := empresa_del_actor(p_id_actor);
    if v_empresa_actor <> p_id_empresa then
      raise_application_error(-20234, 'El dispositivo no es de la prestadora del usuario que actua');
    end if;
  end;

  -- 128 bits aleatorios en hexadecimal (32 caracteres)
  function generar_clave return varchar2 is
  begin
    return lower(rawtohex(sys.dbms_crypto.randombytes(16)));
  end;

  -- Siguiente identificador LORA-0001, LORA-0002, ... (unico en toda la base)
  function siguiente_id_lora return varchar2 is
    v_n number;
  begin
    select nvl(max(to_number(substr(id_lora, 6))), 0) + 1 into v_n
      from dispositivo where regexp_like(id_lora, '^LORA-[0-9]+$');
    return 'LORA-' || lpad(to_char(v_n), 4, '0');
  end;

  procedure crear_dispositivo(
    p_codigo_tipo       in  varchar2,
    p_modelo            in  varchar2,
    p_numero_serie      in  varchar2,
    p_fecha_adquisicion in  date,
    p_id_actor          in  number,
    p_id_dispositivo    out number,
    p_id_lora           out varchar2,
    p_clave_lora        out varchar2) is
    v_id_empresa number;
    v_id_tipo    number;
    v_serie      varchar2(100) := trim(p_numero_serie);
    v_n          number;
  begin
    v_id_empresa := empresa_del_actor(p_id_actor);
    begin
      select id_tipo_dispositivo into v_id_tipo from tipo_dispositivo where codigo = upper(trim(p_codigo_tipo));
    exception when no_data_found then
      raise_application_error(-20231, 'El tipo de dispositivo no existe');
    end;
    if v_serie is null then
      raise_application_error(-20232, 'El numero de serie es obligatorio');
    end if;
    select count(*) into v_n from dispositivo
     where id_empresa = v_id_empresa and id_tipo_dispositivo = v_id_tipo and upper(numero_serie) = upper(v_serie);
    if v_n > 0 then
      raise_application_error(-20233, 'Ya hay un dispositivo de ese tipo con ese numero de serie');
    end if;

    if upper(trim(p_codigo_tipo)) = 'LORA' then
      p_clave_lora := generar_clave;
      -- el identificador es unico en toda la base: si dos altas coinciden, se reintenta
      for v_intento in 1 .. 5 loop
        p_id_lora := siguiente_id_lora;
        begin
          insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie, id_lora, clave_lora,
                                   fecha_adquisicion)
          values (v_id_empresa, v_id_tipo, substr(trim(p_modelo), 1, 100), substr(v_serie, 1, 100),
                  p_id_lora, p_clave_lora, trunc(p_fecha_adquisicion))
          returning id_dispositivo into p_id_dispositivo;
          exit;
        exception when dup_val_on_index then
          if v_intento = 5 then raise; end if;
        end;
      end loop;
    else
      insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie, fecha_adquisicion)
      values (v_id_empresa, v_id_tipo, substr(trim(p_modelo), 1, 100), substr(v_serie, 1, 100),
              trunc(p_fecha_adquisicion))
      returning id_dispositivo into p_id_dispositivo;
    end if;
  exception
    when dup_val_on_index then
      raise_application_error(-20233, 'Ya hay un dispositivo de ese tipo con ese numero de serie');
  end;

  procedure modificar_dispositivo(
    p_id_dispositivo    in number,
    p_modelo            in varchar2,
    p_fecha_adquisicion in date,
    p_id_actor          in number) is
    v_id_empresa number;
    v_estado     dispositivo.estado%type;
    v_tipo       tipo_dispositivo.codigo%type;
  begin
    cargar_dispositivo(p_id_dispositivo, p_id_actor, v_id_empresa, v_estado, v_tipo);
    if v_estado = 'RETIRADO' then
      raise_application_error(-20235, 'Un dispositivo retirado no se modifica');
    end if;
    update dispositivo
       set modelo = substr(trim(p_modelo), 1, 100),
           fecha_adquisicion = trunc(p_fecha_adquisicion),
           fecha_modificacion = sysdate
     where id_dispositivo = p_id_dispositivo;
  end;

  procedure cambiar_estado(p_id_dispositivo in number, p_estado in varchar2, p_id_actor in number) is
    v_id_empresa number;
    v_estado     dispositivo.estado%type;
    v_tipo       tipo_dispositivo.codigo%type;
    v_nuevo      varchar2(12) := upper(trim(p_estado));
  begin
    cargar_dispositivo(p_id_dispositivo, p_id_actor, v_id_empresa, v_estado, v_tipo);
    if nvl(v_nuevo, '?') not in ('DISPONIBLE', 'AVERIADO', 'RETIRADO') then
      raise_application_error(-20235, 'Estado no permitido: use DISPONIBLE, AVERIADO o RETIRADO');
    end if;
    if v_estado = 'EN_USO' then
      raise_application_error(-20236, 'El dispositivo esta en uso: retirelo del nodo o de la pasarela antes de cambiarle el estado');
    end if;
    if v_estado = 'RETIRADO' then
      raise_application_error(-20235, 'Un dispositivo retirado no vuelve a otro estado');
    end if;
    if v_nuevo = v_estado then
      raise_application_error(-20235, 'El dispositivo ya esta ' || v_estado);
    end if;
    update dispositivo set estado = v_nuevo, fecha_modificacion = sysdate where id_dispositivo = p_id_dispositivo;
  end;

  function regenerar_clave_lora(p_id_dispositivo in number, p_id_actor in number) return varchar2 is
    v_id_empresa number;
    v_estado     dispositivo.estado%type;
    v_tipo       tipo_dispositivo.codigo%type;
    v_clave      varchar2(128);
  begin
    cargar_dispositivo(p_id_dispositivo, p_id_actor, v_id_empresa, v_estado, v_tipo);
    if v_tipo <> 'LORA' then
      raise_application_error(-20232, 'Solo una placa LORA tiene clave LoRa');
    end if;
    if v_estado = 'RETIRADO' then
      raise_application_error(-20235, 'Un dispositivo retirado no se modifica');
    end if;
    v_clave := generar_clave;
    update dispositivo set clave_lora = v_clave, fecha_modificacion = sysdate where id_dispositivo = p_id_dispositivo;
    return v_clave;
  end;
end pkg_dispositivo;
/

show errors

-- Vista para las pantallas. NUNCA incluye la clave LoRa.
create or replace view v_app_dispositivo (
  id_empresa, id_dispositivo, codigo_tipo, tipo, modelo, numero_serie, id_lora, estado,
  fecha_adquisicion, ubicacion, fecha_creacion, fecha_modificacion
) as
select d.id_empresa,
       d.id_dispositivo,
       t.codigo,
       t.nombre,
       d.modelo,
       d.numero_serie,
       d.id_lora,
       d.estado,
       d.fecha_adquisicion,
       coalesce(
         (select 'Nodo ' || n.codigo
            from nodo_dispositivo nd join nodo n on n.id_nodo = nd.id_nodo
           where nd.id_dispositivo = d.id_dispositivo and nd.fecha_fin is null),
         (select 'Pasarela ' || p.nombre
            from pasarela_dispositivo pd join pasarela p on p.id_pasarela = pd.id_pasarela
           where pd.id_dispositivo = d.id_dispositivo and pd.fecha_fin is null)),
       d.fecha_creacion,
       d.fecha_modificacion
  from dispositivo d
  join tipo_dispositivo t on t.id_tipo_dispositivo = d.id_tipo_dispositivo;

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
  from user_objects where object_name = 'PKG_DISPOSITIVO' group by object_type, status;
select count(*) as procedimientos_de_pkg_dispositivo from user_procedures
 where object_name = 'PKG_DISPOSITIVO' and procedure_name is not null;
select count(*) as dispositivos_en_la_vista from v_app_dispositivo;
select count(*) as dispositivos_en_la_tabla from dispositivo;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
