create or replace trigger trg_config_pago_valida
before insert or update on config_pago_empresa
for each row
declare
  v_codigo  proveedor_pago.codigo%type;
begin
  select codigo into v_codigo from proveedor_pago where id_proveedor = :new.id_proveedor;

  if v_codigo = 'SIMULADOR' and :new.ambiente = 'PRODUCCION' then
    raise_application_error(-20063, 'El simulador solo puede usarse en el ambiente de pruebas');
  end if;

  if updating
     and (:new.id_empresa <> :old.id_empresa
          or :new.id_proveedor <> :old.id_proveedor
          or :new.ambiente <> :old.ambiente) then
    raise_application_error(-20063,
      'La configuracion no cambia de empresa, proveedor ni ambiente: cree otra');
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_pedido_pago_valida
before insert or update on pedido_pago
for each row
declare
  v_estado_cfg   config_pago_empresa.estado%type;
  v_estado_prov  proveedor_pago.estado%type;
  v_minutos      config_pago_empresa.minutos_espera%type;
  v_estado_pago  pago.estado%type;
  v_monto_pago   pago.monto_gs%type;
  v_medio_pago   pago.medio_pago%type;
begin
  if inserting then
    if :new.estado <> 'CREADO' then
      raise_application_error(-20066, 'Un pedido de pago nace creado');
    end if;

    select c.estado, p.estado, c.minutos_espera
      into v_estado_cfg, v_estado_prov, v_minutos
      from config_pago_empresa c
      join proveedor_pago p on p.id_proveedor = c.id_proveedor
     where c.id_config = :new.id_config;

    if v_estado_cfg <> 'ACTIVA' or v_estado_prov <> 'ACTIVO' then
      raise_application_error(-20064,
        'La configuracion de pago o su proveedor no estan activos');
    end if;

    if :new.fecha_limite is null then
      :new.fecha_limite := systimestamp + numtodsinterval(v_minutos, 'MINUTE');
    end if;
  end if;

  if updating then
    if :new.id_empresa <> :old.id_empresa
       or :new.id_conexion <> :old.id_conexion
       or :new.id_config <> :old.id_config
       or :new.monto_gs <> :old.monto_gs
       or :new.moneda <> :old.moneda then
      raise_application_error(-20066, 'Los datos del pedido de pago no se modifican');
    end if;

    if :old.estado in ('RECHAZADO','CANCELADO','EXPIRADO','FALLIDO','REVERTIDO')
       and :new.estado <> :old.estado then
      raise_application_error(-20066, 'Un pedido de pago cerrado no cambia de estado');
    end if;

    if (:old.estado = 'CREADO'
        and :new.estado not in ('CREADO','EN_PROCESO','FALLIDO','CANCELADO'))
       or (:old.estado = 'EN_PROCESO'
           and :new.estado not in ('EN_PROCESO','APROBADO','RECHAZADO','CANCELADO','EXPIRADO'))
       or (:old.estado = 'APROBADO'
           and :new.estado not in ('APROBADO','REVERTIDO')) then
      raise_application_error(-20066, 'Transicion de estado no permitida para el pedido de pago');
    end if;

    if :new.estado = 'APROBADO' and :old.estado <> 'APROBADO' then
      if :new.id_pago is null then
        raise_application_error(-20067, 'Un pedido aprobado debe tener su pago confirmado');
      end if;
      select estado, monto_gs, medio_pago into v_estado_pago, v_monto_pago, v_medio_pago
        from pago where id_pago = :new.id_pago;
      if v_estado_pago <> 'CONFIRMADO'
         or v_monto_pago <> :new.monto_gs
         or v_medio_pago <> 'PASARELA' then
        raise_application_error(-20067,
          'El pago asociado debe estar confirmado, por pasarela y por el mismo monto del pedido');
      end if;
    end if;

    if :new.estado = 'REVERTIDO' and :old.estado <> 'REVERTIDO' then
      select estado into v_estado_pago from pago where id_pago = :new.id_pago;
      if v_estado_pago <> 'ANULADO' then
        raise_application_error(-20067,
          'El pago asociado debe estar anulado para revertir el pedido');
      end if;
    end if;
  end if;
exception
  when no_data_found then null;
end;
/

create or replace trigger trg_evpago_inmutable
before update or delete on evento_pago
for each row
begin
  raise_application_error(-20065, 'La traza de pagos online no se modifica ni se borra');
end;
/

begin
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','VIEW')) loop
    execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
  end loop;
end;
/
