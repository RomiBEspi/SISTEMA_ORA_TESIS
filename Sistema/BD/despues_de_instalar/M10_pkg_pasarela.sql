-- =====================================================================
-- AGUATERA - M10: PKG_PASARELA (CU-007, bloque 2: pasarelas) y vistas V_APP_PASARELA / V_APP_PASARELA_DISPOSITIVO
-- Ejecutar como AGUATERA. Repetible. No cambia tablas. Requiere M09.
-- Codigos de error: -20240 a -20249.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_pasarela as
  -- Crea una pasarela ACTIVA en la prestadora del actor. Devuelve su id.
  function crear_pasarela(
    p_nombre    in varchar2,
    p_ubicacion in varchar2,
    p_latitud   in number,
    p_longitud  in number,
    p_id_actor  in number) return number;

  procedure modificar_pasarela(
    p_id_pasarela in number,
    p_nombre      in varchar2,
    p_ubicacion   in varchar2,
    p_latitud     in number,
    p_longitud    in number,
    p_id_actor    in number);

  -- ACTIVA <-> INACTIVA. EN_FALLA lo marca el sistema (falta de contacto), no se asigna a mano.
  -- No se puede inactivar una pasarela con nodos que no esten INACTIVO.
  procedure cambiar_estado(p_id_pasarela in number, p_estado in varchar2, p_id_actor in number);

  -- Instala una pieza (PASARELA o RECEPTOR_LORA, DISPONIBLE) en la pasarela; la pieza pasa a EN_USO.
  procedure asignar_dispositivo(p_id_pasarela in number, p_id_dispositivo in number, p_id_actor in number);

  -- Retira una pieza vigente: cierra su historial con el motivo y la deja DISPONIBLE, AVERIADO o RETIRADO.
  procedure retirar_dispositivo(
    p_id_pasarela_dispositivo in number,
    p_estado_final            in varchar2,
    p_motivo                  in varchar2,
    p_id_actor                in number);
end pkg_pasarela;
/

create or replace package body pkg_pasarela as

  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception when no_data_found then
    raise_application_error(-20240, 'El usuario que actua no existe o no esta activo');
  end;

  -- Bloquea la pasarela y comprueba que sea de la prestadora del actor
  procedure cargar_pasarela(p_id_pasarela in number, p_id_actor in number,
                            p_id_empresa out number, p_estado out varchar2) is
    v_empresa_actor number;
  begin
    begin
      select id_empresa, estado into p_id_empresa, p_estado
        from pasarela where id_pasarela = p_id_pasarela for update;
    exception when no_data_found then
      raise_application_error(-20243, 'La pasarela no existe');
    end;
    v_empresa_actor := empresa_del_actor(p_id_actor);
    if v_empresa_actor <> p_id_empresa then
      raise_application_error(-20243, 'La pasarela no es de la prestadora del usuario que actua');
    end if;
  end;

  procedure validar_datos(p_nombre in varchar2, p_latitud in number, p_longitud in number) is
  begin
    if trim(p_nombre) is null then
      raise_application_error(-20241, 'El nombre de la pasarela es obligatorio');
    end if;
    if (p_latitud is null) <> (p_longitud is null) then
      raise_application_error(-20241, 'Indique latitud y longitud juntas, o ninguna');
    end if;
    if p_latitud is not null and (p_latitud not between -90 and 90 or p_longitud not between -180 and 180) then
      raise_application_error(-20241, 'Coordenadas fuera de rango (latitud -90 a 90, longitud -180 a 180)');
    end if;
  end;

  procedure validar_nombre_unico(p_id_empresa in number, p_nombre in varchar2, p_id_pasarela in number) is
    v_n number;
  begin
    select count(*) into v_n from pasarela
     where id_empresa = p_id_empresa and upper(nombre) = upper(trim(p_nombre))
       and id_pasarela <> nvl(p_id_pasarela, -1);
    if v_n > 0 then
      raise_application_error(-20242, 'Ya existe una pasarela con ese nombre');
    end if;
  end;

  function crear_pasarela(
    p_nombre    in varchar2,
    p_ubicacion in varchar2,
    p_latitud   in number,
    p_longitud  in number,
    p_id_actor  in number) return number is
    v_id_empresa number;
    v_id         number;
  begin
    v_id_empresa := empresa_del_actor(p_id_actor);
    validar_datos(p_nombre, p_latitud, p_longitud);
    validar_nombre_unico(v_id_empresa, p_nombre, null);
    insert into pasarela (id_empresa, nombre, ubicacion, latitud, longitud)
    values (v_id_empresa, substr(trim(p_nombre), 1, 100), substr(trim(p_ubicacion), 1, 250), p_latitud, p_longitud)
    returning id_pasarela into v_id;
    return v_id;
  end;

  procedure modificar_pasarela(
    p_id_pasarela in number,
    p_nombre      in varchar2,
    p_ubicacion   in varchar2,
    p_latitud     in number,
    p_longitud    in number,
    p_id_actor    in number) is
    v_id_empresa number;
    v_estado     pasarela.estado%type;
  begin
    cargar_pasarela(p_id_pasarela, p_id_actor, v_id_empresa, v_estado);
    validar_datos(p_nombre, p_latitud, p_longitud);
    validar_nombre_unico(v_id_empresa, p_nombre, p_id_pasarela);
    update pasarela
       set nombre = substr(trim(p_nombre), 1, 100),
           ubicacion = substr(trim(p_ubicacion), 1, 250),
           latitud = p_latitud, longitud = p_longitud,
           fecha_modificacion = sysdate
     where id_pasarela = p_id_pasarela;
  end;

  procedure cambiar_estado(p_id_pasarela in number, p_estado in varchar2, p_id_actor in number) is
    v_id_empresa number;
    v_estado     pasarela.estado%type;
    v_nuevo      varchar2(10) := upper(trim(p_estado));
    v_nodos      number;
  begin
    cargar_pasarela(p_id_pasarela, p_id_actor, v_id_empresa, v_estado);
    if nvl(v_nuevo, '?') not in ('ACTIVA', 'INACTIVA') then
      raise_application_error(-20244, 'Estado no permitido: use ACTIVA o INACTIVA');
    end if;
    if v_nuevo = v_estado then
      raise_application_error(-20244, 'La pasarela ya esta ' || v_estado);
    end if;
    if v_nuevo = 'INACTIVA' then
      select count(*) into v_nodos from nodo where id_pasarela = p_id_pasarela and estado <> 'INACTIVO';
      if v_nodos > 0 then
        raise_application_error(-20245,
          'La pasarela tiene ' || v_nodos || ' nodo(s) que no estan inactivos: reasignelos o inactivelos antes');
      end if;
    end if;
    update pasarela set estado = v_nuevo, fecha_modificacion = sysdate where id_pasarela = p_id_pasarela;
  end;

  procedure asignar_dispositivo(p_id_pasarela in number, p_id_dispositivo in number, p_id_actor in number) is
    v_id_empresa  number;
    v_estado_pas  pasarela.estado%type;
    v_emp_disp    number;
    v_estado_disp dispositivo.estado%type;
    v_id_tipo     number;
    v_codigo      tipo_dispositivo.codigo%type;
    v_n           number;
  begin
    cargar_pasarela(p_id_pasarela, p_id_actor, v_id_empresa, v_estado_pas);
    begin
      select d.id_empresa, d.estado, d.id_tipo_dispositivo, t.codigo
        into v_emp_disp, v_estado_disp, v_id_tipo, v_codigo
        from dispositivo d join tipo_dispositivo t on t.id_tipo_dispositivo = d.id_tipo_dispositivo
       where d.id_dispositivo = p_id_dispositivo for update of d.estado;
    exception when no_data_found then
      raise_application_error(-20246, 'El dispositivo no existe');
    end;
    if v_emp_disp <> v_id_empresa then
      raise_application_error(-20246, 'El dispositivo no es de la prestadora de la pasarela');
    end if;
    if v_codigo not in ('PASARELA', 'RECEPTOR_LORA') then
      raise_application_error(-20246, 'Una pasarela solo admite piezas PASARELA o RECEPTOR_LORA, no ' || v_codigo);
    end if;
    if v_estado_disp <> 'DISPONIBLE' then
      raise_application_error(-20246, 'El dispositivo no esta disponible (estado ' || v_estado_disp || ')');
    end if;
    if v_estado_pas = 'INACTIVA' then
      raise_application_error(-20247, 'La pasarela esta inactiva: activela antes de instalarle piezas');
    end if;
    select count(*) into v_n from pasarela_dispositivo
     where id_pasarela = p_id_pasarela and id_tipo_dispositivo = v_id_tipo and fecha_fin is null;
    if v_n > 0 then
      raise_application_error(-20248, 'La pasarela ya tiene una pieza ' || v_codigo || ' vigente: retirela primero');
    end if;
    insert into pasarela_dispositivo (id_empresa, id_pasarela, id_dispositivo, id_tipo_dispositivo, id_usuario)
    values (v_id_empresa, p_id_pasarela, p_id_dispositivo, v_id_tipo, p_id_actor);
    update dispositivo set estado = 'EN_USO', fecha_modificacion = sysdate where id_dispositivo = p_id_dispositivo;
  end;

  procedure retirar_dispositivo(
    p_id_pasarela_dispositivo in number,
    p_estado_final            in varchar2,
    p_motivo                  in varchar2,
    p_id_actor                in number) is
    v_empresa_actor number;
    v_id_empresa    number;
    v_id_disp       number;
    v_fin           timestamp;
    v_final         varchar2(12) := upper(trim(p_estado_final));
  begin
    v_empresa_actor := empresa_del_actor(p_id_actor);
    begin
      select id_empresa, id_dispositivo, fecha_fin into v_id_empresa, v_id_disp, v_fin
        from pasarela_dispositivo where id_pasarela_dispositivo = p_id_pasarela_dispositivo for update;
    exception when no_data_found then
      raise_application_error(-20249, 'La pieza instalada no existe');
    end;
    if v_id_empresa <> v_empresa_actor then
      raise_application_error(-20249, 'La pieza no es de la prestadora del usuario que actua');
    end if;
    if v_fin is not null then
      raise_application_error(-20249, 'La pieza ya fue retirada de la pasarela');
    end if;
    if nvl(v_final, '?') not in ('DISPONIBLE', 'AVERIADO', 'RETIRADO') then
      raise_application_error(-20249, 'Indique en que estado queda la pieza: Disponible, Averiado o Retirado');
    end if;
    if nvl(length(trim(p_motivo)), 0) < 10 then
      raise_application_error(-20249, 'El motivo es obligatorio (minimo 10 caracteres)');
    end if;
    update pasarela_dispositivo
       set fecha_fin = systimestamp, motivo = substr(trim(p_motivo), 1, 250)
     where id_pasarela_dispositivo = p_id_pasarela_dispositivo;
    update dispositivo set estado = v_final, fecha_modificacion = sysdate where id_dispositivo = v_id_disp;
  end;
end pkg_pasarela;
/

show errors

create or replace view v_app_pasarela (
  id_empresa, id_pasarela, nombre, ubicacion, latitud, longitud, estado, ultimo_contacto,
  equipo, receptor, nodos, fecha_creacion, fecha_modificacion
) as
select p.id_empresa, p.id_pasarela, p.nombre, p.ubicacion, p.latitud, p.longitud, p.estado, p.ultimo_contacto,
       (select d.modelo || ' (' || d.numero_serie || ')'
          from pasarela_dispositivo pd
          join dispositivo d on d.id_dispositivo = pd.id_dispositivo
          join tipo_dispositivo t on t.id_tipo_dispositivo = d.id_tipo_dispositivo
         where pd.id_pasarela = p.id_pasarela and pd.fecha_fin is null and t.codigo = 'PASARELA'),
       (select d.modelo || ' (' || d.numero_serie || ')'
          from pasarela_dispositivo pd
          join dispositivo d on d.id_dispositivo = pd.id_dispositivo
          join tipo_dispositivo t on t.id_tipo_dispositivo = d.id_tipo_dispositivo
         where pd.id_pasarela = p.id_pasarela and pd.fecha_fin is null and t.codigo = 'RECEPTOR_LORA'),
       (select count(*) from nodo n where n.id_pasarela = p.id_pasarela and n.estado <> 'INACTIVO'),
       p.fecha_creacion, p.fecha_modificacion
  from pasarela p;

create or replace view v_app_pasarela_dispositivo (
  id_empresa, id_pasarela_dispositivo, id_pasarela, id_dispositivo, codigo_tipo, tipo, modelo, numero_serie,
  fecha_inicio, fecha_fin, vigente, motivo, usuario
) as
select pd.id_empresa, pd.id_pasarela_dispositivo, pd.id_pasarela, pd.id_dispositivo, t.codigo, t.nombre,
       d.modelo, d.numero_serie, pd.fecha_inicio, pd.fecha_fin,
       case when pd.fecha_fin is null then 'S' else 'N' end,
       pd.motivo, u.nombre_usuario
  from pasarela_dispositivo pd
  join dispositivo d on d.id_dispositivo = pd.id_dispositivo
  join tipo_dispositivo t on t.id_tipo_dispositivo = pd.id_tipo_dispositivo
  join usuario u on u.id_usuario = pd.id_usuario;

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
  from user_objects where object_name = 'PKG_PASARELA' group by object_type, status;
select count(*) as procedimientos_de_pkg_pasarela from user_procedures
 where object_name = 'PKG_PASARELA' and procedure_name is not null;
select count(*) as pasarelas_en_la_vista from v_app_pasarela;
select count(*) as pasarelas_en_la_tabla from pasarela;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
