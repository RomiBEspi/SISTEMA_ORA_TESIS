-- =====================================================================
-- AGUATERA - M14: PKG_ALERTA_NODO (CU-025: atencion de alertas de los nodos)
-- Ejecutar como AGUATERA. Repetible. No cambia tablas. Requiere M13.
-- Codigos de error: -20270 a -20279.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_alerta_nodo as
  -- Registra la atencion de una alerta: ABIERTA -> RECONOCIDA -> RESUELTA (tambien ABIERTA -> RESUELTA).
  -- Resolver exige una observacion de al menos 10 caracteres. Una alerta RESUELTA no vuelve a abrirse:
  -- si el problema reaparece, el nodo genera una alerta nueva.
  procedure atender_alerta(
    p_id_alerta    in number,
    p_nuevo_estado in varchar2,
    p_observacion  in varchar2,
    p_id_actor     in number);
end pkg_alerta_nodo;
/

create or replace package body pkg_alerta_nodo as

  procedure atender_alerta(
    p_id_alerta    in number,
    p_nuevo_estado in varchar2,
    p_observacion  in varchar2,
    p_id_actor     in number) is
    v_empresa_actor number;
    v_emp           number;
    v_estado        alerta_nodo.estado%type;
    v_nuevo         varchar2(20) := nvl(upper(trim(p_nuevo_estado)), '?');
    v_obs           varchar2(250) := substrb(trim(p_observacion), 1, 250);
  begin
    begin
      select id_empresa into v_empresa_actor from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    exception when no_data_found then
      raise_application_error(-20270, 'El usuario que actua no existe o no esta activo');
    end;
    begin
      select id_empresa, estado into v_emp, v_estado
        from alerta_nodo where id_alerta = p_id_alerta for update;
    exception when no_data_found then
      raise_application_error(-20271, 'La alerta no existe');
    end;
    if v_emp <> v_empresa_actor then
      raise_application_error(-20271, 'La alerta no es de la prestadora del usuario que actua');
    end if;
    if v_nuevo not in ('RECONOCIDA', 'RESUELTA') then
      raise_application_error(-20273, 'El nuevo estado debe ser Reconocida o Resuelta');
    end if;
    if v_estado = 'RESUELTA' then
      raise_application_error(-20272, 'La alerta ya esta resuelta y no se modifica');
    end if;
    if v_estado = 'RECONOCIDA' and v_nuevo = 'RECONOCIDA' then
      raise_application_error(-20272, 'La alerta ya esta reconocida: ahora solo puede resolverse');
    end if;
    if v_nuevo = 'RESUELTA' and nvl(length(v_obs), 0) < 10 then
      raise_application_error(-20274, 'Para resolver la alerta indique que se hizo (al menos 10 caracteres)');
    end if;

    update alerta_nodo
       set estado              = v_nuevo,
           id_usuario_atencion = p_id_actor,
           observacion         = v_obs,
           fecha_resolucion    = case when v_nuevo = 'RESUELTA' then systimestamp end
     where id_alerta = p_id_alerta;
  end atender_alerta;

end pkg_alerta_nodo;
/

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
select object_type, status, count(*) cantidad from user_objects
 where object_name = 'PKG_ALERTA_NODO' group by object_type, status;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
