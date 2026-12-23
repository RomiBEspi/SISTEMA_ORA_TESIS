-- =====================================================================
-- AGUATERA - M11: PKG_NODO_ADMIN (CU-007, bloque 3: nodos) y vistas V_APP_NODO / V_APP_NODO_DISPOSITIVO
-- Ejecutar como AGUATERA. Repetible. No cambia tablas. Requiere M09 y M10. (PKG_NODO, que recibe lecturas, no se toca.)
-- Codigos de error: -20250 a -20259.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_nodo_admin as
  -- Registra un nodo PENDIENTE en una conexion de la prestadora del actor. Si no se da codigo, se genera NODO-0001...
  function crear_nodo(
    p_id_conexion in number,
    p_id_pasarela in number,
    p_codigo      in varchar2,
    p_latitud     in number,
    p_longitud    in number,
    p_id_actor    in number) return number;

  -- Cambia la pasarela y/o las coordenadas. El codigo no se cambia (identifica al nodo en los paquetes LoRa).
  procedure modificar_nodo(
    p_id_nodo     in number,
    p_id_pasarela in number,
    p_latitud     in number,
    p_longitud    in number,
    p_id_actor    in number);

  -- PENDIENTE <-> ACTIVO. Para activar hacen falta una placa LORA y un CAUDALIMETRO instalados y la pasarela ACTIVA.
  -- EN_FALLA lo maneja el sistema.
  procedure cambiar_estado(p_id_nodo in number, p_estado in varchar2, p_id_actor in number);

  -- Instala una pieza (LORA, CAUDALIMETRO o ELECTROVALVULA, DISPONIBLE); la pieza pasa a EN_USO.
  procedure asignar_dispositivo(p_id_nodo in number, p_id_dispositivo in number, p_id_actor in number);

  -- Retira una pieza con motivo. En un nodo ACTIVO o EN_FALLA, la placa LORA y el caudalimetro no se retiran:
  -- se reemplazan (reemplazar_dispositivo) o se pasa el nodo a PENDIENTE antes.
  procedure retirar_dispositivo(
    p_id_nodo_dispositivo in number,
    p_estado_final        in varchar2,
    p_motivo              in varchar2,
    p_id_actor            in number);

  -- Cambia una pieza por otra del mismo tipo en un solo paso (con historial y motivo).
  procedure reemplazar_dispositivo(
    p_id_nodo_dispositivo in number,
    p_id_dispositivo_nuevo in number,
    p_estado_final        in varchar2,
    p_motivo              in varchar2,
    p_id_actor            in number);

  -- Baja del nodo: pasa a INACTIVO, retira todas sus piezas (quedan DISPONIBLE) y libera la conexion.
  procedure dar_de_baja(p_id_nodo in number, p_motivo in varchar2, p_id_actor in number);
end pkg_nodo_admin;
/

create or replace package body pkg_nodo_admin as

  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception when no_data_found then
    raise_application_error(-20250, 'El usuario que actua no existe o no esta activo');
  end;

  -- Bloquea el nodo y comprueba que sea de la prestadora del actor
  procedure cargar_nodo(p_id_nodo in number, p_id_actor in number,
                        p_id_empresa out number, p_estado out varchar2, p_id_pasarela out number) is
    v_empresa_actor number;
  begin
    begin
      select id_empresa, estado, id_pasarela into p_id_empresa, p_estado, p_id_pasarela
        from nodo where id_nodo = p_id_nodo for update;
    exception when no_data_found then
      raise_application_error(-20255, 'El nodo no existe');
    end;
    v_empresa_actor := empresa_del_actor(p_id_actor);
    if v_empresa_actor <> p_id_empresa then
      raise_application_error(-20255, 'El nodo no es de la prestadora del usuario que actua');
    end if;
  end;

  procedure validar_coordenadas(p_latitud in number, p_longitud in number) is
  begin
    if (p_latitud is null) <> (p_longitud is null) then
      raise_application_error(-20253, 'Indique latitud y longitud juntas, o ninguna');
    end if;
    if p_latitud is not null and (p_latitud not between -90 and 90 or p_longitud not between -180 and 180) then
      raise_application_error(-20253, 'Coordenadas fuera de rango (latitud -90 a 90, longitud -180 a 180)');
    end if;
  end;

  -- La pasarela debe ser de la prestadora y estar ACTIVA
  procedure validar_pasarela(p_id_pasarela in number, p_id_empresa in number) is
    v_emp    number;
    v_estado pasarela.estado%type;
  begin
    begin
      select id_empresa, estado into v_emp, v_estado from pasarela where id_pasarela = p_id_pasarela;
    exception when no_data_found then
      raise_application_error(-20252, 'La pasarela no existe');
    end;
    if v_emp <> p_id_empresa then
      raise_application_error(-20252, 'La pasarela no es de la prestadora');
    end if;
    if v_estado <> 'ACTIVA' then
      raise_application_error(-20252, 'La pasarela no esta activa (estado ' || v_estado || ')');
    end if;
  end;

  function siguiente_codigo(p_id_empresa in number) return varchar2 is
    v_n number;
  begin
    select nvl(max(to_number(substr(codigo, 6))), 0) + 1 into v_n
      from nodo where id_empresa = p_id_empresa and regexp_like(codigo, '^NODO-[0-9]+$');
    return 'NODO-' || lpad(to_char(v_n), 4, '0');
  end;

  function crear_nodo(
    p_id_conexion in number,
    p_id_pasarela in number,
    p_codigo      in varchar2,
    p_latitud     in number,
    p_longitud    in number,
    p_id_actor    in number) return number is
    v_emp        number;
    v_emp_con    number;
    v_estado_con conexion.estado%type;
    v_codigo     varchar2(30) := upper(trim(p_codigo));
    v_n          number;
    v_id         number;
  begin
    v_emp := empresa_del_actor(p_id_actor);
    if fn_plan_incluye(v_emp, 'MEDICION') <> 'S' then
      raise_application_error(-20254, 'El plan de la prestadora no incluye medicion: no se pueden registrar nodos');
    end if;
    begin
      select id_empresa, estado into v_emp_con, v_estado_con from conexion where id_conexion = p_id_conexion;
    exception when no_data_found then
      raise_application_error(-20251, 'La conexion no existe');
    end;
    if v_emp_con <> v_emp then
      raise_application_error(-20251, 'La conexion no es de la prestadora del usuario que actua');
    end if;
    if v_estado_con = 'INACTIVA' then
      raise_application_error(-20251, 'La conexion esta inactiva');
    end if;
    validar_pasarela(p_id_pasarela, v_emp);
    validar_coordenadas(p_latitud, p_longitud);
    select count(*) into v_n from nodo where id_conexion = p_id_conexion and estado <> 'INACTIVO';
    if v_n > 0 then
      raise_application_error(-20254, 'La conexion ya tiene un nodo: dele de baja antes de registrar otro');
    end if;
    if v_codigo is null then
      v_codigo := siguiente_codigo(v_emp);
    elsif not regexp_like(v_codigo, '^[A-Z0-9_-]{3,30}$') then
      raise_application_error(-20253, 'El codigo admite letras, numeros, guion y guion bajo (3 a 30 caracteres)');
    end if;
    select count(*) into v_n from nodo where id_empresa = v_emp and codigo = v_codigo;
    if v_n > 0 then
      raise_application_error(-20253, 'Ya existe un nodo con ese codigo');
    end if;
    insert into nodo (id_empresa, id_conexion, id_pasarela, codigo, latitud, longitud)
    values (v_emp, p_id_conexion, p_id_pasarela, v_codigo, p_latitud, p_longitud)
    returning id_nodo into v_id;
    return v_id;
  end;

  procedure modificar_nodo(
    p_id_nodo     in number,
    p_id_pasarela in number,
    p_latitud     in number,
    p_longitud    in number,
    p_id_actor    in number) is
    v_emp      number;
    v_estado   nodo.estado%type;
    v_pas_act  number;
  begin
    cargar_nodo(p_id_nodo, p_id_actor, v_emp, v_estado, v_pas_act);
    if v_estado = 'INACTIVO' then
      raise_application_error(-20256, 'Un nodo inactivo no se modifica');
    end if;
    validar_coordenadas(p_latitud, p_longitud);
    if p_id_pasarela <> v_pas_act then
      validar_pasarela(p_id_pasarela, v_emp);
    end if;
    update nodo set id_pasarela = p_id_pasarela, latitud = p_latitud, longitud = p_longitud,
                    fecha_modificacion = sysdate
     where id_nodo = p_id_nodo;
  end;

  procedure cambiar_estado(p_id_nodo in number, p_estado in varchar2, p_id_actor in number) is
    v_emp     number;
    v_estado  nodo.estado%type;
    v_pas     number;
    v_nuevo   varchar2(10) := upper(trim(p_estado));
    v_n       number;
  begin
    cargar_nodo(p_id_nodo, p_id_actor, v_emp, v_estado, v_pas);
    if nvl(v_nuevo, '?') not in ('ACTIVO', 'PENDIENTE') then
      raise_application_error(-20256, 'Estado no permitido: use ACTIVO o PENDIENTE');
    end if;
    if v_estado = 'INACTIVO' then
      raise_application_error(-20256, 'Un nodo inactivo no cambia de estado');
    end if;
    if v_nuevo = v_estado then
      raise_application_error(-20256, 'El nodo ya esta ' || v_estado);
    end if;
    if v_nuevo = 'ACTIVO' then
      select count(distinct t.codigo) into v_n
        from nodo_dispositivo nd join tipo_dispositivo t on t.id_tipo_dispositivo = nd.id_tipo_dispositivo
       where nd.id_nodo = p_id_nodo and nd.fecha_fin is null and t.codigo in ('LORA', 'CAUDALIMETRO');
      if v_n < 2 then
        raise_application_error(-20256, 'Para activar el nodo hacen falta una placa LORA y un CAUDALIMETRO instalados');
      end if;
      validar_pasarela(v_pas, v_emp);
      update nodo set estado = 'ACTIVO', fecha_instalacion = nvl(fecha_instalacion, trunc(sysdate)),
                      fecha_modificacion = sysdate where id_nodo = p_id_nodo;
    else
      update nodo set estado = 'PENDIENTE', fecha_modificacion = sysdate where id_nodo = p_id_nodo;
    end if;
  end;

  procedure asignar_dispositivo(p_id_nodo in number, p_id_dispositivo in number, p_id_actor in number) is
    v_emp         number;
    v_estado_nodo nodo.estado%type;
    v_pas         number;
    v_emp_disp    number;
    v_estado_disp dispositivo.estado%type;
    v_id_tipo     number;
    v_codigo      tipo_dispositivo.codigo%type;
    v_n           number;
  begin
    cargar_nodo(p_id_nodo, p_id_actor, v_emp, v_estado_nodo, v_pas);
    if v_estado_nodo = 'INACTIVO' then
      raise_application_error(-20256, 'Un nodo inactivo no admite piezas');
    end if;
    begin
      select d.id_empresa, d.estado, d.id_tipo_dispositivo, t.codigo
        into v_emp_disp, v_estado_disp, v_id_tipo, v_codigo
        from dispositivo d join tipo_dispositivo t on t.id_tipo_dispositivo = d.id_tipo_dispositivo
       where d.id_dispositivo = p_id_dispositivo for update of d.estado;
    exception when no_data_found then
      raise_application_error(-20257, 'El dispositivo no existe');
    end;
    if v_emp_disp <> v_emp then
      raise_application_error(-20257, 'El dispositivo no es de la prestadora del nodo');
    end if;
    if v_codigo not in ('LORA', 'CAUDALIMETRO', 'ELECTROVALVULA') then
      raise_application_error(-20257, 'Un nodo solo admite piezas LORA, CAUDALIMETRO o ELECTROVALVULA, no ' || v_codigo);
    end if;
    if v_estado_disp <> 'DISPONIBLE' then
      raise_application_error(-20257, 'El dispositivo no esta disponible (estado ' || v_estado_disp || ')');
    end if;
    select count(*) into v_n from nodo_dispositivo
     where id_nodo = p_id_nodo and id_tipo_dispositivo = v_id_tipo and fecha_fin is null;
    if v_n > 0 then
      raise_application_error(-20258, 'El nodo ya tiene una pieza ' || v_codigo || ' vigente: retirela o reemplacela');
    end if;
    insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario)
    values (v_emp, p_id_nodo, p_id_dispositivo, v_id_tipo, p_id_actor);
    update dispositivo set estado = 'EN_USO', fecha_modificacion = sysdate where id_dispositivo = p_id_dispositivo;
  end;

  -- Datos de una pieza instalada (bloqueada) y del nodo; valida prestadora, vigencia, motivo y estado final
  procedure cargar_instalada(p_id_nd in number, p_id_actor in number, p_estado_final in varchar2, p_motivo in varchar2,
                             p_id_nodo out number, p_id_disp out number, p_id_tipo out number,
                             p_codigo out varchar2, p_estado_nodo out varchar2) is
    v_emp_actor number;
    v_emp       number;
    v_fin       timestamp;
  begin
    v_emp_actor := empresa_del_actor(p_id_actor);
    begin
      select nd.id_empresa, nd.id_nodo, nd.id_dispositivo, nd.id_tipo_dispositivo, nd.fecha_fin, t.codigo, n.estado
        into v_emp, p_id_nodo, p_id_disp, p_id_tipo, v_fin, p_codigo, p_estado_nodo
        from nodo_dispositivo nd
        join tipo_dispositivo t on t.id_tipo_dispositivo = nd.id_tipo_dispositivo
        join nodo n on n.id_nodo = nd.id_nodo
       where nd.id_nodo_dispositivo = p_id_nd for update of nd.fecha_fin;
    exception when no_data_found then
      raise_application_error(-20259, 'La pieza instalada no existe');
    end;
    if v_emp <> v_emp_actor then
      raise_application_error(-20259, 'La pieza no es de la prestadora del usuario que actua');
    end if;
    if v_fin is not null then
      raise_application_error(-20259, 'La pieza ya fue retirada del nodo');
    end if;
    if nvl(upper(trim(p_estado_final)), '?') not in ('DISPONIBLE', 'AVERIADO', 'RETIRADO') then
      raise_application_error(-20259, 'Indique en que estado queda la pieza: Disponible, Averiado o Retirado');
    end if;
    if nvl(length(trim(p_motivo)), 0) < 10 then
      raise_application_error(-20259, 'El motivo es obligatorio (minimo 10 caracteres)');
    end if;
  end;

  procedure retirar_dispositivo(
    p_id_nodo_dispositivo in number,
    p_estado_final        in varchar2,
    p_motivo              in varchar2,
    p_id_actor            in number) is
    v_nodo number; v_disp number; v_tipo number; v_codigo varchar2(30); v_est_nodo varchar2(10);
  begin
    cargar_instalada(p_id_nodo_dispositivo, p_id_actor, p_estado_final, p_motivo,
                     v_nodo, v_disp, v_tipo, v_codigo, v_est_nodo);
    if v_est_nodo in ('ACTIVO', 'EN_FALLA') and v_codigo in ('LORA', 'CAUDALIMETRO') then
      raise_application_error(-20259,
        'El nodo esta en servicio: la pieza ' || v_codigo || ' se reemplaza, o pase el nodo a PENDIENTE antes de retirarla');
    end if;
    update nodo_dispositivo set fecha_fin = systimestamp, motivo = substr(trim(p_motivo), 1, 250)
     where id_nodo_dispositivo = p_id_nodo_dispositivo;
    update dispositivo set estado = upper(trim(p_estado_final)), fecha_modificacion = sysdate
     where id_dispositivo = v_disp;
  end;

  procedure reemplazar_dispositivo(
    p_id_nodo_dispositivo  in number,
    p_id_dispositivo_nuevo in number,
    p_estado_final         in varchar2,
    p_motivo               in varchar2,
    p_id_actor             in number) is
    v_nodo number; v_disp number; v_tipo number; v_codigo varchar2(30); v_est_nodo varchar2(10);
    v_emp_nuevo number; v_estado_nuevo dispositivo.estado%type; v_tipo_nuevo number; v_emp number;
  begin
    cargar_instalada(p_id_nodo_dispositivo, p_id_actor, p_estado_final, p_motivo,
                     v_nodo, v_disp, v_tipo, v_codigo, v_est_nodo);
    v_emp := empresa_del_actor(p_id_actor);
    begin
      select id_empresa, estado, id_tipo_dispositivo into v_emp_nuevo, v_estado_nuevo, v_tipo_nuevo
        from dispositivo where id_dispositivo = p_id_dispositivo_nuevo for update;
    exception when no_data_found then
      raise_application_error(-20257, 'El dispositivo nuevo no existe');
    end;
    if v_emp_nuevo <> v_emp then
      raise_application_error(-20257, 'El dispositivo nuevo no es de la prestadora');
    end if;
    if v_tipo_nuevo <> v_tipo then
      raise_application_error(-20259, 'El reemplazo debe ser del mismo tipo (' || v_codigo || ')');
    end if;
    if v_estado_nuevo <> 'DISPONIBLE' then
      raise_application_error(-20257, 'El dispositivo nuevo no esta disponible (estado ' || v_estado_nuevo || ')');
    end if;
    update nodo_dispositivo set fecha_fin = systimestamp, motivo = substr(trim(p_motivo), 1, 250)
     where id_nodo_dispositivo = p_id_nodo_dispositivo;
    update dispositivo set estado = upper(trim(p_estado_final)), fecha_modificacion = sysdate
     where id_dispositivo = v_disp;
    insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario)
    values (v_emp, v_nodo, p_id_dispositivo_nuevo, v_tipo, p_id_actor);
    update dispositivo set estado = 'EN_USO', fecha_modificacion = sysdate where id_dispositivo = p_id_dispositivo_nuevo;
  end;

  procedure dar_de_baja(p_id_nodo in number, p_motivo in varchar2, p_id_actor in number) is
    v_emp number; v_estado nodo.estado%type; v_pas number;
  begin
    cargar_nodo(p_id_nodo, p_id_actor, v_emp, v_estado, v_pas);
    if v_estado = 'INACTIVO' then
      raise_application_error(-20256, 'El nodo ya esta inactivo');
    end if;
    if nvl(length(trim(p_motivo)), 0) < 10 then
      raise_application_error(-20259, 'El motivo es obligatorio (minimo 10 caracteres)');
    end if;
    for r in (select id_nodo_dispositivo, id_dispositivo from nodo_dispositivo
               where id_nodo = p_id_nodo and fecha_fin is null) loop
      update nodo_dispositivo set fecha_fin = systimestamp, motivo = substr(trim(p_motivo), 1, 250)
       where id_nodo_dispositivo = r.id_nodo_dispositivo;
      update dispositivo set estado = 'DISPONIBLE', fecha_modificacion = sysdate
       where id_dispositivo = r.id_dispositivo;
    end loop;
    update nodo set estado = 'INACTIVO', fecha_modificacion = sysdate where id_nodo = p_id_nodo;
  end;
end pkg_nodo_admin;
/

show errors

create or replace view v_app_nodo (
  id_empresa, id_nodo, codigo, id_conexion, conexion, abonado, direccion, id_pasarela, pasarela, estado,
  latitud, longitud, placa_lora, caudalimetro, electrovalvula, fecha_instalacion, fecha_creacion
) as
select n.id_empresa, n.id_nodo, n.codigo, n.id_conexion, c.codigo, pe.apellido || ', ' || pe.nombre, c.direccion,
       n.id_pasarela, pa.nombre, n.estado, n.latitud, n.longitud,
       (select d.id_lora from nodo_dispositivo nd join dispositivo d on d.id_dispositivo = nd.id_dispositivo
          join tipo_dispositivo t on t.id_tipo_dispositivo = nd.id_tipo_dispositivo
         where nd.id_nodo = n.id_nodo and nd.fecha_fin is null and t.codigo = 'LORA'),
       (select d.numero_serie from nodo_dispositivo nd join dispositivo d on d.id_dispositivo = nd.id_dispositivo
          join tipo_dispositivo t on t.id_tipo_dispositivo = nd.id_tipo_dispositivo
         where nd.id_nodo = n.id_nodo and nd.fecha_fin is null and t.codigo = 'CAUDALIMETRO'),
       (select d.numero_serie from nodo_dispositivo nd join dispositivo d on d.id_dispositivo = nd.id_dispositivo
          join tipo_dispositivo t on t.id_tipo_dispositivo = nd.id_tipo_dispositivo
         where nd.id_nodo = n.id_nodo and nd.fecha_fin is null and t.codigo = 'ELECTROVALVULA'),
       n.fecha_instalacion, n.fecha_creacion
  from nodo n
  join conexion c on c.id_conexion = n.id_conexion
  join persona pe on pe.id_persona = c.id_persona
  join pasarela pa on pa.id_pasarela = n.id_pasarela;

create or replace view v_app_nodo_dispositivo (
  id_empresa, id_nodo_dispositivo, id_nodo, id_dispositivo, codigo_tipo, tipo, modelo, numero_serie, id_lora,
  fecha_inicio, fecha_fin, vigente, motivo, usuario
) as
select nd.id_empresa, nd.id_nodo_dispositivo, nd.id_nodo, nd.id_dispositivo, t.codigo, t.nombre,
       d.modelo, d.numero_serie, d.id_lora, nd.fecha_inicio, nd.fecha_fin,
       case when nd.fecha_fin is null then 'S' else 'N' end, nd.motivo, u.nombre_usuario
  from nodo_dispositivo nd
  join dispositivo d on d.id_dispositivo = nd.id_dispositivo
  join tipo_dispositivo t on t.id_tipo_dispositivo = nd.id_tipo_dispositivo
  join usuario u on u.id_usuario = nd.id_usuario;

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
  from user_objects where object_name = 'PKG_NODO_ADMIN' group by object_type, status;
select count(*) as procedimientos_de_pkg_nodo_admin from user_procedures
 where object_name = 'PKG_NODO_ADMIN' and procedure_name is not null;
select count(*) as nodos_en_la_vista from v_app_nodo;
select count(*) as nodos_en_la_tabla from nodo;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
