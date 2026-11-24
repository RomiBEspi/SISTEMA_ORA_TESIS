-- =====================================================================
-- AGUATERA - Paso 17A: ajustes de la pasarela de pago segun la guia de Bancard vPOS (Single Buy 1.25.1)
-- Ejecutar como AGUATERA en SQLcl (ya conectada). Todo es aditivo: columnas nuevas opcionales, sin
-- tocar datos ni relaciones existentes.
--   CONFIG_PAGO_EMPRESA: url_retorno (return_url, obligatoria en Bancard) y url_cancelacion (cancel_url)
--   PEDIDO_PAGO: tipo_medio, origen_tarjeta, indice_riesgo (datos de seguridad de la confirmacion) y
--                tipo_reversa (ROLLBACK del mismo dia, ANULACION manual o CONTRACARGO)
--   PROVEEDOR_PAGO: version y observacion de BANCARD_VPOS
--   Se vuelven a crear los triggers de auditoria de las dos tablas.
-- Termina con pruebas (cuatro con falla deliberada) que se deshacen con rollback.
-- =====================================================================
set serveroutput on size unlimited
set define off
set sqlblanklines on

alter table config_pago_empresa add (
  url_retorno      varchar2(255),
  url_cancelacion  varchar2(255)
);

alter table pedido_pago add (
  tipo_medio       varchar2(20),
  origen_tarjeta   varchar2(1),
  indice_riesgo    number(1),
  tipo_reversa     varchar2(12)
);

alter table pedido_pago add constraint ck_pedpago_origen check (origen_tarjeta is null or origen_tarjeta in ('L','I'));
alter table pedido_pago add constraint ck_pedpago_riesgo check (indice_riesgo is null or indice_riesgo between 0 and 9);
alter table pedido_pago add constraint ck_pedpago_reversa check (
  tipo_reversa is null or (estado = 'REVERTIDO' and tipo_reversa in ('ROLLBACK','ANULACION','CONTRACARGO')));

update proveedor_pago
   set version_api = '0.3 (guia tecnica Single Buy 1.25.1)',
       observacion = 'Pasarela de pago de Bancard, red Infonet. Produccion por el 443; el ambiente de pruebas usa el puerto 8888 y requiere un relevo. Cada prestadora se afilia con su propio codigo de comercio y sus claves.'
 where codigo = 'BANCARD_VPOS';
commit;

comment on column config_pago_empresa.url_confirmacion is 'URL publica que Bancard invoca (single_buy_confirm). Es la misma que se carga en el perfil de la aplicacion del portal de comercios.';
comment on column config_pago_empresa.url_retorno      is 'return_url de single_buy: adonde vuelve el usuario al terminar el pago (tambien si la tarjeta es rechazada). Obligatoria para Bancard.';
comment on column config_pago_empresa.url_cancelacion  is 'cancel_url de single_buy: adonde vuelve el usuario si cancela. Opcional: Bancard usa la de retorno.';
comment on column pedido_pago.id_pedido                is 'Numero interno del pedido. Es el shop_process_id que se envia a Bancard (entero de hasta 15 digitos, unico).';
comment on column pedido_pago.id_externo               is 'Identificador del proceso que devuelve el proveedor (process_id de Bancard, hasta 20 caracteres).';
comment on column pedido_pago.descripcion              is 'Descripcion del pago. Bancard muestra solo los primeros 20 caracteres.';
comment on column pedido_pago.codigo_respuesta         is 'Codigo de respuesta del proveedor (response_code de Bancard: 2 caracteres, 00 = aprobada). No se muestra al usuario.';
comment on column pedido_pago.codigo_autorizacion      is 'Codigo de autorizacion (authorization_number). No se muestra al usuario.';
comment on column pedido_pago.tipo_medio               is 'Tipo de medio de pago informado por el proveedor (credit, debit, account_debit).';
comment on column pedido_pago.origen_tarjeta           is 'L = tarjeta local, I = internacional (card_source de Bancard). Dato de seguridad: no se muestra al usuario.';
comment on column pedido_pago.indice_riesgo            is 'Indice de riesgo de 0 a 9 (risk_index de Bancard; 0 = no disponible). Dato de seguridad: no se muestra al usuario.';
comment on column pedido_pago.tipo_reversa             is 'Como se revirtio un pedido aprobado: ROLLBACK (automatico del mismo dia), ANULACION (pedido manual a Bancard) o CONTRACARGO.';
comment on column pedido_pago.datos_adicionales        is 'JSON con el resto de lo que informa el proveedor (respuesta extendida, marca de la tarjeta, factura electronica). Nunca guarda datos de la tarjeta.';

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

-- Recompilar lo que haya quedado invalido por el cambio
begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW','PACKAGE','PACKAGE BODY')) loop
    begin
      execute immediate 'alter ' || replace(r_objeto.object_type, ' BODY', '') || ' ' || r_objeto.object_name || ' compile'
                        || case when r_objeto.object_type = 'PACKAGE BODY' then ' body' end;
    exception when others then null;
    end;
  end loop;
end;
/

prompt
prompt === Pruebas 17A (se deshacen al final) ===
declare
  v_id_empresa        number;
  v_id_usuario        number;
  v_id_proveedor_banc number;
  v_id_proveedor_sim  number;
  v_id_config_banc    number;
  v_id_config_sim     number;
  v_id_conexion       number;
  v_id_pedido         number;
  v_cantidad          number;
  v_codigo_error      number;

  procedure resultado(p_prueba varchar2, p_correcto boolean, p_detalle varchar2 default null) is
  begin
    dbms_output.put_line(case when p_correcto then 'OK   ' else 'FALLA' end || ' ' || p_prueba || nvl2(p_detalle, ' -> ' || p_detalle, ''));
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_proveedor_banc from proveedor_pago where codigo = 'BANCARD_VPOS';
  select id_proveedor into v_id_proveedor_sim  from proveedor_pago where codigo = 'SIMULADOR';
  select min(id_conexion) into v_id_conexion from conexion where id_empresa = v_id_empresa;

  -- 1 la configuracion de Bancard guarda las URL nuevas y queda auditada
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, url_base, url_confirmacion, url_retorno,
                                   url_cancelacion, estado, id_usuario)
    values (v_id_empresa, v_id_proveedor_banc, 'PRUEBA', 'https://vpos.infonet.com.py:8888',
            'https://ejemplo.invalid/confirmacion', 'https://ejemplo.invalid/retorno', 'https://ejemplo.invalid/cancelacion',
            'INACTIVA', v_id_usuario);
  select id_config into v_id_config_banc from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_banc and ambiente = 'PRUEBA';
  select count(*) into v_cantidad from auditoria_aplicativo
   where entidad = 'CONFIG_PAGO_EMPRESA' and id_registro = to_char(v_id_config_banc) and accion = 'INSERT'
     and valor_nuevo like '%url_retorno=https://ejemplo.invalid/retorno%';
  resultado('1 configuracion Bancard con return_url y cancel_url, auditada', v_cantidad = 1);

  -- configuracion activa del simulador para poder crear pedidos
  select count(*) into v_cantidad from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_sim and ambiente = 'PRUEBA';
  if v_cantidad = 0 then
    insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, id_usuario)
      values (v_id_empresa, v_id_proveedor_sim, 'PRUEBA', 'SIM-17A', 'https://simulador.local', 'ACTIVA', v_id_usuario);
  end if;
  select id_config into v_id_config_sim from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_sim and ambiente = 'PRUEBA';

  -- 2 un pedido guarda los datos de seguridad y queda auditado
  insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, descripcion,
                           tipo_medio, origen_tarjeta, indice_riesgo)
    values (v_id_empresa, v_id_conexion, v_id_config_sim, v_id_usuario, 20000, 'Prueba 17A', 'credit', 'L', 3);
  select max(id_pedido) into v_id_pedido from pedido_pago where id_config = v_id_config_sim and descripcion = 'Prueba 17A';
  select count(*) into v_cantidad from auditoria_aplicativo
   where entidad = 'PEDIDO_PAGO' and id_registro = to_char(v_id_pedido) and accion = 'INSERT'
     and valor_nuevo like '%indice_riesgo=3%' and valor_nuevo like '%origen_tarjeta=L%';
  resultado('2 pedido con tipo de medio, origen e indice de riesgo, auditado', v_cantidad = 1);

  -- 3 origen de tarjeta invalido (debe fallar)
  v_codigo_error := 0;
  begin
    update pedido_pago set origen_tarjeta = 'X' where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('3 origen de tarjeta distinto de L o I (debe fallar con ORA-02290)', v_codigo_error = -2290, 'codigo=' || v_codigo_error);

  -- 4 indice de riesgo fuera de 0 a 9 (debe fallar)
  v_codigo_error := 0;
  begin
    update pedido_pago set indice_riesgo = 10 where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('4 indice de riesgo 10 (debe fallar con ORA-02290)', v_codigo_error = -2290, 'codigo=' || v_codigo_error);

  -- 5 tipo de reversa en un pedido que no esta revertido (debe fallar)
  v_codigo_error := 0;
  begin
    update pedido_pago set tipo_reversa = 'ROLLBACK' where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('5 tipo de reversa en un pedido no revertido (debe fallar con ORA-02290)', v_codigo_error = -2290, 'codigo=' || v_codigo_error);

  -- 6 tipo de reversa con valor desconocido (debe fallar)
  v_codigo_error := 0;
  begin
    update pedido_pago set estado = 'REVERTIDO', motivo_cierre = 'prueba', tipo_reversa = 'OTRO' where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('6 revertir con un tipo de reversa desconocido (debe fallar)', v_codigo_error <> 0, 'codigo=' || v_codigo_error);

  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de las pruebas.');
exception when others then
  dbms_output.put_line('ERROR INESPERADO: ' || sqlerrm);
  rollback;
end;
/

prompt
prompt === Verificacion ===
column column_name format a18
select table_name, column_name, nullable from user_tab_columns
 where (table_name = 'CONFIG_PAGO_EMPRESA' and column_name in ('URL_RETORNO','URL_CANCELACION'))
    or (table_name = 'PEDIDO_PAGO' and column_name in ('TIPO_MEDIO','ORIGEN_TARJETA','INDICE_RIESGO','TIPO_REVERSA'))
 order by table_name, column_name;
select constraint_name, status from user_constraints
 where constraint_name in ('CK_PEDPAGO_ORIGEN','CK_PEDPAGO_RIESGO','CK_PEDPAGO_REVERSA') order by 1;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
select count(*) as indices from user_indexes;
select count(*) as pedidos_de_prueba_restantes from pedido_pago where descripcion = 'Prueba 17A';
