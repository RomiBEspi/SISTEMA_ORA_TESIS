-- =====================================================================
-- AGUATERA - M12: PKG_CALIBRACION (CU-007, bloque 4: calibracion del caudalimetro) y vista V_APP_CALIBRACION
-- Ejecutar como AGUATERA. Repetible. No cambia tablas. Requiere M09.
-- Codigos de error: -20260 a -20269.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_calibracion as
  -- Registra una calibracion del caudalimetro (prueba con un volumen patron conocido).
  -- La calibracion VIGENTE anterior pasa a REEMPLAZADA. Devuelve el id de la nueva.
  function registrar_calibracion(
    p_id_dispositivo   in number,
    p_volumen_patron_l in number,
    p_volumen_medido_l in number,
    p_observacion      in varchar2,
    p_id_actor         in number) return number;
end pkg_calibracion;
/

create or replace package body pkg_calibracion as

  -- Factores fuera de este rango indican una prueba mal hecha (error de carga, fuga, burbujas)
  c_factor_min constant number := 0.5;
  c_factor_max constant number := 2;

  function registrar_calibracion(
    p_id_dispositivo   in number,
    p_volumen_patron_l in number,
    p_volumen_medido_l in number,
    p_observacion      in varchar2,
    p_id_actor         in number) return number is
    v_empresa_actor number;
    v_emp           number;
    v_estado        dispositivo.estado%type;
    v_codigo        tipo_dispositivo.codigo%type;
    v_patron        number := round(p_volumen_patron_l, 3);
    v_medido        number := round(p_volumen_medido_l, 3);
    v_factor        number;
    v_id            number;
  begin
    begin
      select id_empresa into v_empresa_actor from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    exception when no_data_found then
      raise_application_error(-20260, 'El usuario que actua no existe o no esta activo');
    end;
    begin
      select d.id_empresa, d.estado, t.codigo into v_emp, v_estado, v_codigo
        from dispositivo d join tipo_dispositivo t on t.id_tipo_dispositivo = d.id_tipo_dispositivo
       where d.id_dispositivo = p_id_dispositivo for update of d.estado;
    exception when no_data_found then
      raise_application_error(-20261, 'El dispositivo no existe');
    end;
    if v_emp <> v_empresa_actor then
      raise_application_error(-20261, 'El dispositivo no es de la prestadora del usuario que actua');
    end if;
    if v_codigo <> 'CAUDALIMETRO' then
      raise_application_error(-20262, 'Solo un caudalimetro se calibra, no ' || v_codigo);
    end if;
    if v_estado = 'RETIRADO' then
      raise_application_error(-20265, 'Un caudalimetro retirado no se calibra');
    end if;
    if nvl(v_patron, 0) <= 0 or nvl(v_medido, 0) <= 0 then
      raise_application_error(-20263, 'Los volumenes patron y medido deben ser mayores que cero');
    end if;
    if v_patron > 100000 or v_medido > 100000 then
      raise_application_error(-20263, 'Los volumenes no pueden superar 100000 litros');
    end if;
    v_factor := v_patron / v_medido;
    if v_factor < c_factor_min or v_factor > c_factor_max then
      raise_application_error(-20264,
        'El factor resultante (' || to_char(round(v_factor, 4), 'FM9990.0000') ||
        ') esta fuera del rango razonable (' || c_factor_min || ' a ' || c_factor_max ||
        '): revise los volumenes y repita la prueba');
    end if;

    update calibracion set estado = 'REEMPLAZADA'
     where id_dispositivo = p_id_dispositivo and estado = 'VIGENTE';

    insert into calibracion (id_empresa, id_dispositivo, id_usuario, volumen_patron_l, volumen_medido_l, observacion)
    values (v_emp, p_id_dispositivo, p_id_actor, v_patron, v_medido, substr(trim(p_observacion), 1, 250))
    returning id_calibracion into v_id;
    return v_id;
  end;
end pkg_calibracion;
/

show errors

create or replace view v_app_calibracion (
  id_empresa, id_calibracion, id_dispositivo, numero_serie, fecha_calibracion,
  volumen_patron_l, volumen_medido_l, factor_calibracion, estado, observacion, usuario, lecturas,
  error_pct, conforme
) as
select c.id_empresa, c.id_calibracion, c.id_dispositivo, d.numero_serie, c.fecha_calibracion,
       c.volumen_patron_l, c.volumen_medido_l, c.factor_calibracion, c.estado, c.observacion, u.nombre_usuario,
       (select count(*) from lectura l where l.id_calibracion = c.id_calibracion),
       -- Error de medicion respecto del patron. El Reglamento de Calidad del ERSSAN (art. 33 de permisionarios,
       -- art. 35 de concesionarios) considera que un medidor funciona bien si no se desvia mas de 5 %.
       round((c.volumen_medido_l - c.volumen_patron_l) / c.volumen_patron_l * 100, 2),
       case when abs(c.volumen_medido_l - c.volumen_patron_l) / c.volumen_patron_l <= 0.05 then 'S' else 'N' end
  from calibracion c
  join dispositivo d on d.id_dispositivo = c.id_dispositivo
  join usuario u on u.id_usuario = c.id_usuario;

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
  from user_objects where object_name = 'PKG_CALIBRACION' group by object_type, status;
select count(*) as procedimientos_de_pkg_calibracion from user_procedures
 where object_name = 'PKG_CALIBRACION' and procedure_name is not null;
select count(*) as calibraciones_en_la_vista from v_app_calibracion;
select count(*) as calibraciones_en_la_tabla from calibracion;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
