-- =====================================================================
-- AGUATERA - Paso 11F: egresos de la prestadora
-- Tablas: CATEGORIA_EGRESO, BENEFICIARIO, EGRESO, EGRESO_CUOTA, DETALLE_EGRESO.
-- Orden: 11F_1 (estructura), 11F_2 (triggers), 11F_3 (pruebas y limpieza).
-- RF propuestos: RF-35 (registrar egresos), RF-36 (cuotas y su pago), RF-37 (consulta y balance).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

alter table parametro drop constraint ck_parametro_unidad;
alter table parametro add constraint ck_parametro_unidad
  check (unidad in ('DIAS','PORCENTAJE','GUARANIES','CUOTAS'));

insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('EGRESO_CUOTAS_MAX', 'Cuotas maximas de un egreso',
        'Cantidad maxima de cuotas en que puede registrarse un egreso', 'CUOTAS', 24, 1, 60);
commit;

create table categoria_egreso (
  id_categoria_egreso  number generated always as identity primary key,
  codigo               varchar2(30)  not null,
  nombre               varchar2(120) not null,
  estado               varchar2(10) default 'ACTIVA' not null
                       constraint ck_categeg_estado check (estado in ('ACTIVA','INACTIVA')),
  constraint uq_categeg_codigo unique (codigo)
);

insert into categoria_egreso (codigo, nombre) values ('ENERGIA_ANDE',     'Energia electrica (ANDE)');
insert into categoria_egreso (codigo, nombre) values ('MANO_OBRA',        'Mano de obra (plomero, electricista)');
insert into categoria_egreso (codigo, nombre) values ('INSUMOS_OFICINA',  'Insumos de oficina');
insert into categoria_egreso (codigo, nombre) values ('INSUMOS_PLOMERIA', 'Insumos de plomeria (canos y accesorios)');
insert into categoria_egreso (codigo, nombre) values ('TASA_ERSSAN',      'Tasa retributiva (ERSSAN)');
insert into categoria_egreso (codigo, nombre) values ('OTROS',            'Otros egresos');
commit;

create table beneficiario (
  id_beneficiario  number generated always as identity primary key,
  id_empresa       number not null
                   constraint fk_benef_empresa references empresa (id_empresa),
  nombre           varchar2(150) not null,
  documento        varchar2(20)  not null,
  tipo             varchar2(12)  not null
                   constraint ck_benef_tipo check (tipo in ('ENTE','PROFESIONAL','COMERCIO','OTRO')),
  telefono         varchar2(30),
  email            varchar2(120),
  estado           varchar2(10) default 'ACTIVO' not null
                   constraint ck_benef_estado check (estado in ('ACTIVO','INACTIVO')),
  fecha_creacion   date default sysdate not null,
  constraint uq_benef_documento unique (id_empresa, documento),
  constraint uq_benef_id_empresa unique (id_beneficiario, id_empresa)
);

create table egreso (
  id_egreso             number generated always as identity primary key,
  id_empresa            number not null,
  id_categoria_egreso   number not null
                        constraint fk_egreso_categ references categoria_egreso (id_categoria_egreso),
  id_beneficiario       number not null,
  id_conexion           number,
  id_usuario            number not null
                        constraint fk_egreso_usuario references usuario (id_usuario),
  numero_comprobante    varchar2(40)  not null,
  fecha_comprobante     date not null,
  descripcion           varchar2(250) not null,
  monto_total_gs        number(14,0) not null,
  cantidad_cuotas       number(3) default 1 not null,
  estado                varchar2(10) default 'BORRADOR' not null
                        constraint ck_egreso_estado
                        check (estado in ('BORRADOR','PENDIENTE','PAGADO','ANULADO')),
  motivo_anulacion      varchar2(250),
  id_usuario_anulacion  number
                        constraint fk_egreso_usuanul references usuario (id_usuario),
  fecha_anulacion       timestamp,
  fecha_creacion        timestamp default systimestamp not null,
  constraint ck_egreso_monto check (monto_total_gs > 0),
  constraint ck_egreso_cuotas check (cantidad_cuotas >= 1),
  constraint ck_egreso_anul check (estado <> 'ANULADO'
    or (motivo_anulacion is not null and id_usuario_anulacion is not null
        and fecha_anulacion is not null)),
  constraint uq_egreso_id_empresa unique (id_egreso, id_empresa),
  constraint fk_egreso_benef foreign key (id_beneficiario, id_empresa)
    references beneficiario (id_beneficiario, id_empresa),
  constraint fk_egreso_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa)
);

create unique index ux_egreso_comprobante on egreso
  (case when estado <> 'ANULADO' then id_empresa end,
   case when estado <> 'ANULADO' then id_beneficiario end,
   case when estado <> 'ANULADO' then numero_comprobante end);
create index ix_egreso_empresa_fecha on egreso (id_empresa, fecha_comprobante);
create index ix_egreso_categ    on egreso (id_categoria_egreso);
create index ix_egreso_benef    on egreso (id_beneficiario, id_empresa);
create index ix_egreso_conexion on egreso (id_conexion, id_empresa);
create index ix_egreso_usuario  on egreso (id_usuario);
create index ix_egreso_usuanul  on egreso (id_usuario_anulacion);

create table egreso_cuota (
  id_cuota           number generated always as identity primary key,
  id_empresa         number not null,
  id_egreso          number not null,
  nro_cuota          number(3) not null,
  fecha_vencimiento  date not null,
  monto_gs           number(14,0) not null,
  estado             varchar2(10) default 'PENDIENTE' not null
                     constraint ck_egcuota_estado check (estado in ('PENDIENTE','PAGADA','ANULADA')),
  fecha_pago         date,
  medio_pago         varchar2(15)
                     constraint ck_egcuota_medio check (medio_pago in ('EFECTIVO','TRANSFERENCIA','OTRO')),
  numero_recibo      varchar2(40),
  id_usuario_pago    number
                     constraint fk_egcuota_usuario references usuario (id_usuario),
  constraint ck_egcuota_nro check (nro_cuota >= 1),
  constraint ck_egcuota_monto check (monto_gs > 0),
  constraint ck_egcuota_pago check (estado <> 'PAGADA'
    or (fecha_pago is not null and medio_pago is not null and id_usuario_pago is not null)),
  constraint uq_egcuota_nro unique (id_egreso, nro_cuota),
  constraint fk_egcuota_egreso foreign key (id_egreso, id_empresa)
    references egreso (id_egreso, id_empresa)
);

create index ix_egcuota_egreso  on egreso_cuota (id_egreso, id_empresa);
create index ix_egcuota_venc    on egreso_cuota (estado, fecha_vencimiento);
create index ix_egcuota_usuario on egreso_cuota (id_usuario_pago);

create table detalle_egreso (
  id_detalle_egreso   number generated always as identity primary key,
  id_empresa          number not null,
  id_egreso           number not null,
  descripcion         varchar2(150) not null,
  cantidad            number(14,3)  not null,
  precio_unitario_gs  number(12,2)  not null,
  subtotal_gs         number(14,0)  not null,
  constraint ck_deteg_cantidad check (cantidad > 0),
  constraint ck_deteg_precio check (precio_unitario_gs >= 0),
  constraint ck_deteg_subtotal check (subtotal_gs = round(cantidad * precio_unitario_gs, 0)),
  constraint fk_deteg_egreso foreign key (id_egreso, id_empresa)
    references egreso (id_egreso, id_empresa)
);

create index ix_deteg_egreso on detalle_egreso (id_egreso, id_empresa);

insert into permiso (codigo, nombre, descripcion) values ('EGRESO_VER', 'Ver egresos', 'Consulta los egresos pagados y por vencer y el balance de ingresos y egresos');
insert into permiso (codigo, nombre, descripcion) values ('EGRESO_GESTIONAR', 'Gestionar egresos', 'Registra, modifica y anula egresos y sus cuotas');
insert into permiso (codigo, nombre, descripcion) values ('EGRESO_PAGAR', 'Registrar el pago de cuotas de egresos', 'Registra el pago de cada cuota de un egreso');
insert into permiso (codigo, nombre, descripcion) values ('BENEFICIARIO_GESTIONAR', 'Gestionar beneficiarios', 'Registra a quienes la prestadora les paga');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (
    ('ADMINISTRADOR', 'EGRESO_VER'),
    ('ADMINISTRADOR', 'EGRESO_GESTIONAR'),
    ('ADMINISTRADOR', 'EGRESO_PAGAR'),
    ('ADMINISTRADOR', 'BENEFICIARIO_GESTIONAR'));
commit;
