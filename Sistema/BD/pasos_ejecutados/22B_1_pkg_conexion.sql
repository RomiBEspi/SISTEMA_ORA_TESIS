-- =====================================================================
-- AGUATERA - Paso 22B_1: PKG_CONEXION (reglas de negocio de las conexiones) y pruebas
-- Ejecutar como AGUATERA. Crea el paquete y prueba cada regla con datos reales; las pruebas se DESHACEN al final.
-- Estados de la conexion: PENDIENTE (recien registrada) -> ACTIVA (al activarla se emite el cargo de conexion
--                         si la tarifa vigente lo define; si no, se activa sin cargo)
--                         ACTIVA/PENDIENTE -> INACTIVA (baja) -> ACTIVA (reactivacion, sin nuevo cargo)
-- Errores: 20200 conexion inexistente, 20201 actor invalido, 20202 actor de otra prestadora,
--          20203 persona inexistente o inactiva, 20204 codigo vacio, 20205 codigo repetido,
--          20206 direccion vacia, 20207 el estado no lo permite, 20208 tiene comprobantes sin pagar,
--          20209 tiene un plan de pago activo, 20210 tiene un corte pendiente.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set linesize 200

create or replace package pkg_conexion as
  -- Registra una conexion en estado PENDIENTE. Devuelve su id_conexion.
  function crear_conexion(
    p_id_persona in number,
    p_codigo     in varchar2,
    p_direccion  in varchar2,
    p_calle      in varchar2,
    p_nro_casa   in varchar2,
    p_manzana    in varchar2,
    p_lote       in varchar2,
    p_id_actor   in number) return number;

  -- Cambia la direccion de una conexion (no el titular ni el codigo)
  procedure modificar_conexion(
    p_id_conexion in number,
    p_direccion   in varchar2,
    p_calle       in varchar2,
    p_nro_casa    in varchar2,
    p_manzana     in varchar2,
    p_lote        in varchar2,
    p_id_actor    in number);

  -- PENDIENTE -> ACTIVA. Emite el comprobante del cargo de conexion (pago unico) si la tarifa vigente lo define
  procedure activar_conexion(p_id_conexion in number, p_id_actor in number);

  -- PENDIENTE o ACTIVA -> INACTIVA, si no tiene deuda, plan de pago activo ni corte pendiente
  procedure inactivar_conexion(p_id_conexion in number, p_id_actor in number);

  -- INACTIVA -> ACTIVA (no emite un nuevo cargo de conexion)
  procedure reactivar_conexion(p_id_conexion in number, p_id_actor in number);
end pkg_conexion;
/

create or replace package body pkg_conexion as

  -- Prestadora del actor; el actor debe existir y estar ACTIVO
  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception
    when no_data_found then
      raise_application_error(-20201, 'El usuario que actua no existe o no esta activo');
  end;

  -- Bloquea la conexion y comprueba que sea de la prestadora del actor
  procedure cargar_conexion(
    p_id_conexion in  number,
    p_id_actor    in  number,
    p_id_empresa  out number,
    p_estado      out varchar2) is
    v_empresa_actor number;
  begin
    begin
      select id_empresa, estado into p_id_empresa, p_estado
        from conexion where id_conexion = p_id_conexion for update;
    exception
      when no_data_found then
        raise_application_error(-20200, 'La conexion no existe');
    end;
    v_empresa_actor := empresa_del_actor(p_id_actor);
    if v_empresa_actor <> p_id_empresa then
      raise_application_error(-20202, 'La conexion no es de la prestadora del usuario que actua');
    end if;
  end;

  function crear_conexion(
    p_id_persona in number,
    p_codigo     in varchar2,
    p_direccion  in varchar2,
    p_calle      in varchar2,
    p_nro_casa   in varchar2,
    p_manzana    in varchar2,
    p_lote       in varchar2,
    p_id_actor   in number) return number is
    v_id_empresa  number;
    v_codigo      conexion.codigo%type := substr(upper(trim(p_codigo)), 1, 30);
    v_cantidad    number;
    v_id_conexion number;
  begin
    v_id_empresa := empresa_del_actor(p_id_actor);

    select count(*) into v_cantidad from persona
     where id_persona = p_id_persona and id_empresa = v_id_empresa and estado = 'ACTIVA';
    if v_cantidad = 0 then
      raise_application_error(-20203, 'La persona no existe o esta inactiva en su prestadora');
    end if;
    if v_codigo is null then
      raise_application_error(-20204, 'El codigo de la conexion es obligatorio');
    end if;
    select count(*) into v_cantidad from conexion
     where id_empresa = v_id_empresa and upper(codigo) = v_codigo;
    if v_cantidad > 0 then
      raise_application_error(-20205, 'Ya existe una conexion con el codigo ' || v_codigo);
    end if;
    if trim(p_direccion) is null then
      raise_application_error(-20206, 'La direccion es obligatoria');
    end if;

    insert into conexion (id_empresa, id_persona, codigo, direccion, calle, nro_casa, manzana, lote)
    values (v_id_empresa, p_id_persona, v_codigo, substr(trim(p_direccion), 1, 250),
            substr(trim(p_calle), 1, 60), substr(trim(p_nro_casa), 1, 10),
            substr(trim(p_manzana), 1, 10), substr(trim(p_lote), 1, 10))
    returning id_conexion into v_id_conexion;
    return v_id_conexion;
  end;

  procedure modificar_conexion(
    p_id_conexion in number,
    p_direccion   in varchar2,
    p_calle       in varchar2,
    p_nro_casa    in varchar2,
    p_manzana     in varchar2,
    p_lote        in varchar2,
    p_id_actor    in number) is
    v_id_empresa number;
    v_estado     conexion.estado%type;
  begin
    cargar_conexion(p_id_conexion, p_id_actor, v_id_empresa, v_estado);
    if v_estado = 'INACTIVA' then
      raise_application_error(-20207, 'Una conexion inactiva no se modifica: reactivela primero');
    end if;
    if trim(p_direccion) is null then
      raise_application_error(-20206, 'La direccion es obligatoria');
    end if;
    update conexion
       set direccion = substr(trim(p_direccion), 1, 250),
           calle     = substr(trim(p_calle), 1, 60),
           nro_casa  = substr(trim(p_nro_casa), 1, 10),
           manzana   = substr(trim(p_manzana), 1, 10),
           lote      = substr(trim(p_lote), 1, 10),
           fecha_modificacion = sysdate
     where id_conexion = p_id_conexion;
  end;

  procedure activar_conexion(p_id_conexion in number, p_id_actor in number) is
    v_id_empresa     number;
    v_estado         conexion.estado%type;
    v_id_comprobante number;
    v_con_cargo      number;
  begin
    cargar_conexion(p_id_conexion, p_id_actor, v_id_empresa, v_estado);
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20207, 'Solo se activa una conexion PENDIENTE (estado actual: ' || v_estado || ')');
    end if;
    -- El cargo de conexion se emite solo si la tarifa vigente lo define; si no, se activa sin cargo
    select count(*) into v_con_cargo
      from tarifa_cargo tc
      join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
     where t.codigo = 'CARGO_CONEXION'
       and tc.id_tarifa = pkg_facturacion.tarifa_vigente(v_id_empresa, trunc(sysdate));
    if v_con_cargo > 0 then
      v_id_comprobante := pkg_facturacion.emitir_conexion(p_id_conexion);
    end if;
    update conexion set estado = 'ACTIVA', fecha_modificacion = sysdate where id_conexion = p_id_conexion;
  end;

  procedure inactivar_conexion(p_id_conexion in number, p_id_actor in number) is
    v_id_empresa number;
    v_estado     conexion.estado%type;
    v_cantidad   number;
  begin
    cargar_conexion(p_id_conexion, p_id_actor, v_id_empresa, v_estado);
    if v_estado = 'INACTIVA' then
      raise_application_error(-20207, 'La conexion ya esta inactiva');
    end if;

    select count(*) into v_cantidad from comprobante
     where id_conexion = p_id_conexion and estado in ('EMITIDO', 'VENCIDO');
    if v_cantidad > 0 then
      raise_application_error(-20208, 'La conexion tiene ' || v_cantidad || ' comprobantes sin pagar');
    end if;
    select count(*) into v_cantidad from plan_pago
     where id_conexion = p_id_conexion and estado in ('PENDIENTE', 'VIGENTE');
    if v_cantidad > 0 then
      raise_application_error(-20209, 'La conexion tiene un plan de pago activo');
    end if;
    select count(*) into v_cantidad from evento_servicio
     where id_conexion = p_id_conexion and tipo = 'CORTE' and estado = 'PENDIENTE';
    if v_cantidad > 0 then
      raise_application_error(-20210, 'La conexion tiene un corte pendiente');
    end if;

    update conexion set estado = 'INACTIVA', fecha_modificacion = sysdate where id_conexion = p_id_conexion;
  end;

  procedure reactivar_conexion(p_id_conexion in number, p_id_actor in number) is
    v_id_empresa number;
    v_estado     conexion.estado%type;
  begin
    cargar_conexion(p_id_conexion, p_id_actor, v_id_empresa, v_estado);
    if v_estado <> 'INACTIVA' then
      raise_application_error(-20207, 'Solo se reactiva una conexion INACTIVA (estado actual: ' || v_estado || ')');
    end if;
    update conexion set estado = 'ACTIVA', fecha_modificacion = sysdate where id_conexion = p_id_conexion;
  end;
end pkg_conexion;
/

show errors

-- ---------------------------------------------------------------------
-- Pruebas (se deshacen al final)
-- ---------------------------------------------------------------------
declare
  v_id_empresa   number;
  v_actor        number;
  v_actor_ajeno  number;
  v_persona      number;
  v_real         number;   -- PYT-001, con deuda vencida
  v_id1          number;
  v_id2          number;
  v_estado       varchar2(10);
  v_servicio     varchar2(10);
  v_codigo       varchar2(30);
  v_fecha_mod    date;
  v_cantidad     number;
  v_base_conex   number;
  v_base_comp    number;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_actor from usuario where nombre_usuario = 'admin_pytyvora';
  select id_conexion, id_persona into v_real, v_persona from conexion where id_empresa = v_id_empresa and codigo = 'PYT-001';
  select count(*) into v_base_conex from conexion where id_empresa = v_id_empresa;
  select count(*) into v_base_comp  from comprobante where id_empresa = v_id_empresa;
  begin
    select id_usuario into v_actor_ajeno from usuario
     where id_empresa <> v_id_empresa and estado = 'ACTIVO' and rownum = 1;
  exception when no_data_found then v_actor_ajeno := null;
  end;

  -- C1: alta valida (el codigo se normaliza a mayusculas y sin espacios)
  v_id1 := pkg_conexion.crear_conexion(v_persona, ' pyt-prueba1 ', 'Calle Prueba, manzana 1, lote 1', 'Calle Prueba', '12', '1', '1', v_actor);
  select estado, estado_servicio, codigo into v_estado, v_servicio, v_codigo from conexion where id_conexion = v_id1;
  verificar('C1 alta valida queda PENDIENTE / ACTIVO', v_estado = 'PENDIENTE' and v_servicio = 'ACTIVO', v_estado || ' / ' || v_servicio);
  verificar('C1 el codigo se normaliza', v_codigo = 'PYT-PRUEBA1', v_codigo);

  -- C2: codigo repetido (de una conexion real)
  savepoint sp;
  begin
    v_id2 := pkg_conexion.crear_conexion(v_persona, 'pyt-001', 'Otra direccion', null, null, null, null, v_actor);
    verificar('C2 codigo repetido rechazado', false, 'creo la conexion');
  exception when others then
    rollback to savepoint sp;
    verificar('C2 codigo repetido rechazado (20205)', sqlcode = -20205, substr(sqlerrm, 1, 110));
  end;

  -- C3: direccion vacia
  begin
    v_id2 := pkg_conexion.crear_conexion(v_persona, 'PYT-PRUEBA9', '   ', null, null, null, null, v_actor);
    verificar('C3 direccion vacia rechazada', false, 'creo la conexion');
  exception when others then
    rollback to savepoint sp;
    verificar('C3 direccion vacia rechazada (20206)', sqlcode = -20206, substr(sqlerrm, 1, 110));
  end;

  -- C4: codigo vacio
  begin
    v_id2 := pkg_conexion.crear_conexion(v_persona, '  ', 'Direccion', null, null, null, null, v_actor);
    verificar('C4 codigo vacio rechazado', false, 'creo la conexion');
  exception when others then
    rollback to savepoint sp;
    verificar('C4 codigo vacio rechazado (20204)', sqlcode = -20204, substr(sqlerrm, 1, 110));
  end;

  -- C5: persona inexistente
  begin
    v_id2 := pkg_conexion.crear_conexion(-1, 'PYT-PRUEBA9', 'Direccion', null, null, null, null, v_actor);
    verificar('C5 persona inexistente rechazada', false, 'creo la conexion');
  exception when others then
    rollback to savepoint sp;
    verificar('C5 persona inexistente rechazada (20203)', sqlcode = -20203, substr(sqlerrm, 1, 110));
  end;

  -- C6: modificar la direccion
  pkg_conexion.modificar_conexion(v_id1, 'Calle Nueva, manzana 2, lote 5', 'Calle Nueva', '30', '2', '5', v_actor);
  select fecha_modificacion into v_fecha_mod from conexion where id_conexion = v_id1;
  select count(*) into v_cantidad from conexion where id_conexion = v_id1 and direccion = 'Calle Nueva, manzana 2, lote 5';
  verificar('C6 la direccion se modifica y registra la fecha', v_cantidad = 1 and v_fecha_mod is not null);

  -- C7: modificar sin direccion
  begin
    pkg_conexion.modificar_conexion(v_id1, null, null, null, null, null, v_actor);
    verificar('C7 modificar sin direccion rechazado', false, 'modifico');
  exception when others then
    rollback to savepoint sp;
    verificar('C7 modificar sin direccion rechazado (20206)', sqlcode = -20206, substr(sqlerrm, 1, 110));
  end;
  -- el savepoint se tomo despues del alta (C1): los rechazos no la deshacen
  select count(*) into v_cantidad from conexion where id_conexion = v_id1;
  verificar('C7 la conexion de prueba sigue existiendo tras los rechazos', v_cantidad = 1);

  -- C8: activar con la tarifa real (sin CARGO_CONEXION) -> ACTIVA sin comprobante
  begin
    pkg_conexion.activar_conexion(v_id1, v_actor);
    select estado into v_estado from conexion where id_conexion = v_id1;
    select count(*) into v_cantidad from comprobante where id_conexion = v_id1 and tipo = 'CONEXION';
    verificar('C8 activar sin cargo en la tarifa deja la conexion ACTIVA', v_estado = 'ACTIVA', v_estado);
    verificar('C8 no se emite comprobante si la tarifa no define el cargo', v_cantidad = 0, v_cantidad || ' comprobantes');
  exception when others then
    verificar('C8 activar', false, substr(sqlerrm, 1, 150));
  end;

  -- C9: activar otra vez
  savepoint sp9;
  begin
    pkg_conexion.activar_conexion(v_id1, v_actor);
    verificar('C9 activar una conexion ya activa rechazado', false, 'activo');
  exception when others then
    rollback to savepoint sp9;
    verificar('C9 activar una conexion ya activa rechazado (20207)', sqlcode = -20207, substr(sqlerrm, 1, 110));
  end;

  -- C10: con CARGO_CONEXION en la tarifa (se agrega dentro de la prueba y se deshace): se emite el cargo
  -- y mientras este sin pagar la conexion no se puede dar de baja
  declare
    v_id3 number;
  begin
    insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select pkg_facturacion.tarifa_vigente(v_id_empresa, trunc(sysdate)), id_tipo_cargo, v_id_empresa, 150000
      from tipo_cargo where codigo = 'CARGO_CONEXION';
    v_id3 := pkg_conexion.crear_conexion(v_persona, 'PYT-PRUEBA3', 'Calle Prueba 3', null, null, null, null, v_actor);
    pkg_conexion.activar_conexion(v_id3, v_actor);
    select count(*) into v_cantidad from comprobante
     where id_conexion = v_id3 and tipo = 'CONEXION' and estado = 'EMITIDO';
    verificar('C10 con cargo en la tarifa se emite 1 comprobante de conexion', v_cantidad = 1, v_cantidad || ' comprobantes');
    savepoint sp10;
    begin
      pkg_conexion.inactivar_conexion(v_id3, v_actor);
      verificar('C10 inactivar con el cargo sin pagar rechazado', false, 'inactivo');
    exception when others then
      rollback to savepoint sp10;
      verificar('C10 inactivar con el cargo sin pagar rechazado (20208)', sqlcode = -20208, substr(sqlerrm, 1, 110));
    end;
  exception when others then
    rollback to savepoint sp9;
    dbms_output.put_line('OMITIDA C10 no se pudo agregar el cargo a la tarifa en la prueba: ' || substr(sqlerrm, 1, 120));
  end;

  -- C11: baja y reactivacion de una conexion sin deuda (una nueva, aun PENDIENTE)
  v_id2 := pkg_conexion.crear_conexion(v_persona, 'PYT-PRUEBA2', 'Calle Prueba 2', null, null, null, null, v_actor);
  pkg_conexion.inactivar_conexion(v_id2, v_actor);
  select estado into v_estado from conexion where id_conexion = v_id2;
  verificar('C11 una conexion sin deuda se da de baja', v_estado = 'INACTIVA', v_estado);
  savepoint sp11;
  begin
    pkg_conexion.modificar_conexion(v_id2, 'Otra direccion', null, null, null, null, v_actor);
    verificar('C11 modificar una conexion inactiva rechazado', false, 'modifico');
  exception when others then
    rollback to savepoint sp11;
    verificar('C11 modificar una conexion inactiva rechazado (20207)', sqlcode = -20207, substr(sqlerrm, 1, 110));
  end;
  pkg_conexion.reactivar_conexion(v_id2, v_actor);
  select estado into v_estado from conexion where id_conexion = v_id2;
  select count(*) into v_cantidad from comprobante where id_conexion = v_id2;
  verificar('C11 reactivar deja la conexion ACTIVA sin nuevo cargo', v_estado = 'ACTIVA' and v_cantidad = 0, v_estado || ', ' || v_cantidad || ' comprobantes');
  begin
    pkg_conexion.reactivar_conexion(v_id2, v_actor);
    verificar('C11 reactivar una conexion activa rechazado', false, 'reactivo');
  exception when others then
    rollback to savepoint sp11;
    verificar('C11 reactivar una conexion activa rechazado (20207)', sqlcode = -20207, substr(sqlerrm, 1, 110));
  end;

  -- C12: inactivar una conexion real con deuda vencida
  begin
    pkg_conexion.inactivar_conexion(v_real, v_actor);
    verificar('C12 inactivar PYT-001 (con deuda) rechazado', false, 'inactivo');
  exception when others then
    rollback to savepoint sp11;
    verificar('C12 inactivar PYT-001 (con deuda) rechazado (20208)', sqlcode = -20208, substr(sqlerrm, 1, 110));
  end;

  -- C13: actor de otra prestadora
  if v_actor_ajeno is null then
    dbms_output.put_line('OMITIDA C13 no hay usuarios de otra prestadora');
  else
    begin
      pkg_conexion.modificar_conexion(v_real, 'Direccion ajena', null, null, null, null, v_actor_ajeno);
      verificar('C13 actor de otra prestadora rechazado', false, 'modifico');
    exception when others then
      rollback to savepoint sp11;
      verificar('C13 actor de otra prestadora rechazado (20202)', sqlcode = -20202, substr(sqlerrm, 1, 110));
    end;
  end if;

  -- C14: actor inexistente
  begin
    pkg_conexion.modificar_conexion(v_real, 'Direccion', null, null, null, null, -1);
    verificar('C14 actor inexistente rechazado', false, 'modifico');
  exception when others then
    rollback to savepoint sp11;
    verificar('C14 actor inexistente rechazado (20201)', sqlcode = -20201, substr(sqlerrm, 1, 110));
  end;

  -- C15: conexion inexistente
  begin
    pkg_conexion.activar_conexion(-1, v_actor);
    verificar('C15 conexion inexistente rechazada', false, 'activo');
  exception when others then
    rollback to savepoint sp11;
    verificar('C15 conexion inexistente rechazada (20200)', sqlcode = -20200, substr(sqlerrm, 1, 110));
  end;

  rollback;
  select count(*) into v_cantidad from conexion where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: conexiones = ' || v_base_conex, v_cantidad = v_base_conex, v_cantidad || ' conexiones');
  select count(*) into v_cantidad from comprobante where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: comprobantes = ' || v_base_comp, v_cantidad = v_base_comp, v_cantidad || ' comprobantes');
exception when others then
  rollback;
  dbms_output.put_line('ERROR: ' || sqlerrm);
end;
/

prompt === Despues de las pruebas (esperado: 100 conexiones, 1588 comprobantes, 0 de prueba) ===
select (select count(*) from conexion where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora')) as conexiones,
       (select count(*) from comprobante where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora')) as comprobantes,
       (select count(*) from conexion where codigo like 'PYT-PRUEBA%') as conexiones_prueba
  from dual;
