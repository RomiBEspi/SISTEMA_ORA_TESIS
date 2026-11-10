create table proveedor_pago (
  id_proveedor  number generated always as identity primary key,
  codigo        varchar2(30) not null
                constraint uq_provpago_codigo unique,
  nombre        varchar2(100) not null,
  version_api   varchar2(40),
  estado        varchar2(8) default 'ACTIVO' not null
                constraint ck_provpago_estado check (estado in ('ACTIVO','INACTIVO')),
  observacion   varchar2(250)
);

create table config_pago_empresa (
  id_config              number generated always as identity primary key,
  id_empresa             number not null
                         constraint fk_cfgpago_empresa references empresa (id_empresa),
  id_proveedor           number not null
                         constraint fk_cfgpago_proveedor references proveedor_pago (id_proveedor),
  ambiente               varchar2(10) not null
                         constraint ck_cfgpago_ambiente check (ambiente in ('PRUEBA','PRODUCCION')),
  clave_publica          varchar2(100),
  clave_privada_cifrada  raw(512),
  url_base               varchar2(300) not null,
  url_confirmacion       varchar2(300),
  minutos_espera         number(3) default 10 not null
                         constraint ck_cfgpago_espera check (minutos_espera between 1 and 120),
  estado                 varchar2(8) default 'ACTIVA' not null
                         constraint ck_cfgpago_estado check (estado in ('ACTIVA','INACTIVA')),
  es_principal           varchar2(1) default 'N' not null
                         constraint ck_cfgpago_principal check (es_principal in ('S','N')),
  id_usuario             number not null
                         constraint fk_cfgpago_usuario references usuario (id_usuario),
  observacion            varchar2(250),
  fecha_creacion         timestamp default systimestamp not null,
  constraint ck_cfgpago_activa check (estado <> 'ACTIVA' or clave_publica is not null),
  constraint ck_cfgpago_princ_act check (es_principal = 'N' or estado = 'ACTIVA'),
  constraint uq_cfgpago_prov_amb unique (id_empresa, id_proveedor, ambiente),
  constraint uq_cfgpago_id_empresa unique (id_config, id_empresa)
);

create unique index ux_cfgpago_principal on config_pago_empresa
  (case when es_principal = 'S' then id_empresa end);
create index ix_cfgpago_proveedor on config_pago_empresa (id_proveedor);
create index ix_cfgpago_usuario   on config_pago_empresa (id_usuario);

create table pedido_pago (
  id_pedido              number generated always as identity primary key,
  id_empresa             number not null,
  id_conexion            number not null,
  id_config              number not null,
  id_usuario             number not null
                         constraint fk_pedpago_usuario references usuario (id_usuario),
  monto_gs               number(14,0) not null,
  moneda                 varchar2(3) default 'PYG' not null
                         constraint ck_pedpago_moneda check (moneda = 'PYG'),
  descripcion            varchar2(100),
  estado                 varchar2(10) default 'CREADO' not null
                         constraint ck_pedpago_estado
                         check (estado in ('CREADO','EN_PROCESO','APROBADO','RECHAZADO',
                                           'CANCELADO','EXPIRADO','FALLIDO','REVERTIDO')),
  id_externo             varchar2(100),
  fecha_creacion         timestamp default systimestamp not null,
  fecha_limite           timestamp,
  fecha_respuesta        timestamp,
  codigo_respuesta       varchar2(10),
  descripcion_respuesta  varchar2(200),
  codigo_autorizacion    varchar2(30),
  numero_ticket          varchar2(30),
  id_pago                number,
  motivo_cierre          varchar2(250),
  datos_adicionales      clob,
  constraint ck_pedpago_monto check (monto_gs > 0),
  constraint ck_pedpago_aprob check (
    estado <> 'APROBADO'
    or (id_pago is not null and fecha_respuesta is not null and codigo_respuesta is not null)),
  constraint ck_pedpago_rechazo check (
    estado <> 'RECHAZADO' or (codigo_respuesta is not null and fecha_respuesta is not null)),
  constraint ck_pedpago_pago check (
    id_pago is null or estado in ('APROBADO','REVERTIDO')),
  constraint ck_pedpago_cierre check (
    estado not in ('FALLIDO','CANCELADO','EXPIRADO','REVERTIDO') or motivo_cierre is not null),
  constraint ck_pedpago_json check (datos_adicionales is json),
  constraint uq_pedpago_id_empresa unique (id_pedido, id_empresa),
  constraint uq_pedpago_pago unique (id_pago),
  constraint fk_pedpago_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa),
  constraint fk_pedpago_config foreign key (id_config, id_empresa)
    references config_pago_empresa (id_config, id_empresa),
  constraint fk_pedpago_pago foreign key (id_pago, id_conexion)
    references pago (id_pago, id_conexion)
);

create unique index ux_pedpago_abierto on pedido_pago
  (case when estado in ('CREADO','EN_PROCESO') then id_conexion end);
create index ix_pedpago_conexion on pedido_pago (id_conexion, id_empresa);
create index ix_pedpago_config   on pedido_pago (id_config, id_empresa);
create index ix_pedpago_usuario  on pedido_pago (id_usuario);
create index ix_pedpago_pago     on pedido_pago (id_pago, id_conexion);
create index ix_pedpago_estado   on pedido_pago (estado, fecha_limite);

create table evento_pago (
  id_evento_pago  number generated always as identity primary key,
  id_empresa      number not null
                  constraint fk_evpago_empresa references empresa (id_empresa),
  id_pedido       number,
  id_config       number,
  direccion       varchar2(9) not null
                  constraint ck_evpago_direccion check (direccion in ('SALIENTE','ENTRANTE')),
  operacion       varchar2(40) not null,
  http_status     number(3),
  token_valido    varchar2(1)
                  constraint ck_evpago_token check (token_valido in ('S','N')),
  cuerpo          clob,
  respuesta       clob,
  resultado       varchar2(10) default 'OK' not null
                  constraint ck_evpago_resultado check (resultado in ('OK','ERROR','IGNORADO')),
  detalle         varchar2(500),
  fecha_evento    timestamp default systimestamp not null,
  constraint fk_evpago_pedido foreign key (id_pedido, id_empresa)
    references pedido_pago (id_pedido, id_empresa),
  constraint fk_evpago_config foreign key (id_config, id_empresa)
    references config_pago_empresa (id_config, id_empresa)
);
create index ix_evpago_pedido  on evento_pago (id_pedido, id_empresa);
create index ix_evpago_config  on evento_pago (id_config, id_empresa);
create index ix_evpago_empresa on evento_pago (id_empresa, fecha_evento);

insert into proveedor_pago (codigo, nombre, version_api, observacion)
values ('BANCARD_VPOS', 'Bancard vPOS 2.0', '0.3 (guia publica); pendiente la 1.22',
        'Pasarela de pago de Bancard, red Infonet. El ambiente de pruebas usa el puerto 8888: requiere un relevo por el 443.');
insert into proveedor_pago (codigo, nombre, version_api, observacion)
values ('SIMULADOR', 'Simulador de pasarela de pago', '0.3',
        'Solo para desarrollo y pruebas. No se puede configurar en produccion.');

insert into permiso (codigo, nombre, descripcion) values ('PAGO_ONLINE_CONFIGURAR', 'Configurar el pago online', 'Configura el proveedor de pago online de la prestadora, sus claves y su ambiente');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_ONLINE_VER', 'Ver pagos online', 'Consulta los pedidos de pago online y su traza');
insert into permiso (codigo, nombre, descripcion) values ('PAGO_ONLINE_REALIZAR', 'Pagar online', 'El usuario inicia un pago online de sus comprobantes');
insert into permiso (codigo, nombre, descripcion) values ('PROVEEDOR_PAGO_GESTIONAR', 'Gestionar proveedores de pago', 'Administra el catalogo de proveedores de pago de la plataforma');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (
    ('ADMINISTRADOR', 'PAGO_ONLINE_CONFIGURAR'),
    ('ADMINISTRADOR', 'PAGO_ONLINE_VER'),
    ('USUARIO_FINAL', 'PAGO_ONLINE_REALIZAR'),
    ('ADMIN_PLATAFORMA', 'PROVEEDOR_PAGO_GESTIONAR'));
commit;
