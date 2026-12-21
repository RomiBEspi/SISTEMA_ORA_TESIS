-- =====================================================================
-- M02: actualiza el cuerpo de PKG_ANULACION a la version consolidada del script 14 (paso 23A).
-- Motivo: la comparacion 07 mostro que la base real tenia una version anterior, sin el bloqueo ORA-20225
-- (un pago por pasarela real no se anula solo en la base: el cliente seguiria cobrado en su tarjeta).
-- Solo cambia el CUERPO; la especificacion es igual, asi que no invalida otros objetos.
-- Ejecutar como AGUATERA. Despues correr despues_de_instalar/P14e_anulacion.sql (se deshace solo).
-- =====================================================================
set serveroutput on size unlimited
set define off
set sqlblanklines on

create or replace package body pkg_anulacion as

  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception
    when no_data_found then
      raise_application_error(-20220, 'El usuario que actua no existe o no esta activo');
  end;

  procedure anular_pago(p_id_pago in number, p_motivo in varchar2, p_id_actor in number) is
    v_empresa_actor number;
    v_id_empresa    number;
    v_id_pedido     number;
    v_pasarela_real number;
  begin
    v_empresa_actor := empresa_del_actor(p_id_actor);
    begin
      select id_empresa into v_id_empresa from pago where id_pago = p_id_pago;
    exception
      when no_data_found then
        raise_application_error(-20221, 'El pago no existe');
    end;
    if v_id_empresa <> v_empresa_actor then
      raise_application_error(-20222, 'El pago no es de la prestadora del usuario que actua');
    end if;

    -- Un pago de una pasarela real (Bancard) no se anula solo en la base: el cliente seguiria cobrado en su
    -- tarjeta. Su reversa (rollback del mismo dia o anulacion manual por el portal) se hace con el adaptador.
    select count(*) into v_pasarela_real
      from pago pg
     where pg.id_pago = p_id_pago and pg.medio_pago = 'PASARELA'
       and not exists (select 1 from pedido_pago pe
                         join config_pago_empresa c on c.id_config = pe.id_config
                         join proveedor_pago pr on pr.id_proveedor = c.id_proveedor
                        where pe.id_pago = pg.id_pago and pr.codigo = 'SIMULADOR');
    if v_pasarela_real > 0 then
      raise_application_error(-20225, 'Un pago por pasarela real no se anula aqui: requiere la reversa en Bancard (rollback del mismo dia o anulacion por el portal de comercios)');
    end if;

    select max(id_pedido) into v_id_pedido from pedido_pago
     where id_pago = p_id_pago and estado = 'APROBADO';
    if v_id_pedido is not null then
      pkg_pago_online.revertir_pedido(v_id_pedido, p_motivo);
    else
      pkg_pagos.anular_pago(p_id_pago, p_motivo);
    end if;
  end;

  procedure anular_plan(p_id_plan_pago in number, p_motivo in varchar2, p_id_actor in number) is
    v_empresa_actor number;
    v_id_empresa    number;
  begin
    v_empresa_actor := empresa_del_actor(p_id_actor);
    begin
      select id_empresa into v_id_empresa from plan_pago where id_plan_pago = p_id_plan_pago;
    exception
      when no_data_found then
        raise_application_error(-20223, 'El plan de pago no existe');
    end;
    if v_id_empresa <> v_empresa_actor then
      raise_application_error(-20224, 'El plan de pago no es de la prestadora del usuario que actua');
    end if;
    pkg_plan_pago.anular_plan(p_id_plan_pago, p_motivo);
  end;
end pkg_anulacion;
/

show errors

prompt === Verificacion ===
select object_type, object_name, status from user_objects where object_name = 'PKG_ANULACION' order by 1;
select count(*) as lineas_cuerpo, (case when count(*) = 68 then 'OK     version consolidada' else 'FALLO  version distinta' end) as resultado
  from user_source where name = 'PKG_ANULACION' and type = 'PACKAGE BODY';
select count(*) as invalidos from user_objects where status <> 'VALID';
