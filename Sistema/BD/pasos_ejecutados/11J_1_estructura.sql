insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('PLAN_PAGO_ENTREGA_PCT', 'Entrega inicial del plan de pago',
        'Porcentaje de la deuda que el moroso entrega para financiar el resto. Lo define cada prestadora (limites provisorios).',
        'PORCENTAJE', 30, 0, 100);
insert into parametro (codigo, nombre, descripcion, unidad, valor_defecto, valor_minimo, valor_maximo)
values ('PLAN_PAGO_CUOTAS_MAX', 'Cuotas maximas del plan de pago',
        'Cantidad maxima de cuotas mensuales en que se financia el saldo de la deuda (limites provisorios).',
        'CUOTAS', 12, 1, 60);
commit;

create table plan_pago (
  id_plan_pago          number generated always as identity primary key,
  id_empresa            number not null,
  id_conexion           number not null,
  id_usuario            number not null
                        constraint fk_plan_usuario references usuario (id_usuario),
  deuda_total_gs        number(14,0) not null,
  entrega_pct           number(5,2) not null,
  entrega_gs            number(14,0) not null,
  saldo_financiado_gs   number(14,0) not null,
  cantidad_cuotas       number(3) not null,
  interes_anual_pct     number(5,2) default 0 not null,
  estado                varchar2(12) default 'BORRADOR' not null
                        constraint ck_planpago_estado
                        check (estado in ('BORRADOR','PENDIENTE','VIGENTE','CUMPLIDO','INCUMPLIDO','ANULADO')),
  fecha_creacion        timestamp default systimestamp not null,
  fecha_confirmacion    timestamp,
  fecha_inicio          timestamp,
  fecha_cierre          timestamp,
  motivo_cierre         varchar2(250),
  id_usuario_cierre     number
                        constraint fk_plan_usucierre references usuario (id_usuario),
  constraint ck_plan_deuda check (deuda_total_gs > 0),
  constraint ck_plan_entrega_pct check (entrega_pct >= 0 and entrega_pct <= 100),
  constraint ck_plan_entrega check (entrega_gs >= 0 and entrega_gs <= deuda_total_gs),
  constraint ck_plan_saldo check (saldo_financiado_gs = deuda_total_gs - entrega_gs),
  constraint ck_plan_cuotas check (cantidad_cuotas >= 1),
  constraint ck_plan_interes check (interes_anual_pct >= 0),
  constraint ck_plan_conf check (estado in ('BORRADOR','ANULADO') or fecha_confirmacion is not null),
  constraint ck_plan_inicio check (
    estado not in ('VIGENTE','CUMPLIDO','INCUMPLIDO') or fecha_inicio is not null),
  constraint ck_plan_cierre check (
    estado not in ('CUMPLIDO','INCUMPLIDO','ANULADO') or fecha_cierre is not null),
  constraint ck_plan_motivo check (
    estado not in ('INCUMPLIDO','ANULADO')
    or (motivo_cierre is not null and id_usuario_cierre is not null)),
  constraint uq_plan_id_conexion unique (id_plan_pago, id_conexion),
  constraint uq_plan_id_empresa unique (id_plan_pago, id_empresa),
  constraint fk_plan_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa)
);

create unique index ux_plan_activo on plan_pago
  (case when estado in ('BORRADOR','PENDIENTE','VIGENTE') then id_conexion end);
create index ix_plan_conexion  on plan_pago (id_conexion, id_empresa);
create index ix_plan_usuario   on plan_pago (id_usuario);
create index ix_plan_usucierre on plan_pago (id_usuario_cierre);

create table plan_pago_comprobante (
  id_plan_pago       number not null,
  id_comprobante     number not null,
  id_empresa         number not null,
  id_conexion        number not null,
  saldo_incluido_gs  number(14,0) not null,
  plan_activo        varchar2(1) default 'S' not null
                     constraint ck_plancomp_activo check (plan_activo in ('S','N')),
  constraint pk_plancomp primary key (id_plan_pago, id_comprobante),
  constraint ck_plancomp_saldo check (saldo_incluido_gs > 0),
  constraint fk_plancomp_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa),
  constraint fk_plancomp_plan foreign key (id_plan_pago, id_conexion)
    references plan_pago (id_plan_pago, id_conexion),
  constraint fk_plancomp_comp foreign key (id_comprobante, id_conexion)
    references comprobante (id_comprobante, id_conexion)
);

create unique index ux_plancomp_activo on plan_pago_comprobante
  (case when plan_activo = 'S' then id_comprobante end);
create index ix_plancomp_comp     on plan_pago_comprobante (id_comprobante, id_conexion);
create index ix_plancomp_conexion on plan_pago_comprobante (id_conexion, id_empresa);

create table plan_pago_cuota (
  id_cuota_plan      number generated always as identity primary key,
  id_empresa         number not null,
  id_conexion        number not null,
  id_plan_pago       number not null,
  nro_cuota          number(3) not null,
  tipo               varchar2(7) not null
                     constraint ck_plancuota_tipo check (tipo in ('ENTREGA','CUOTA')),
  fecha_vencimiento  date not null,
  monto_gs           number(14,0) not null,
  estado             varchar2(10) default 'PENDIENTE' not null
                     constraint ck_plancuota_estado check (estado in ('PENDIENTE','PAGADA','ANULADA')),
  fecha_pago         date,
  id_pago            number,
  constraint ck_plancuota_nro check (
    (tipo = 'ENTREGA' and nro_cuota = 0) or (tipo = 'CUOTA' and nro_cuota >= 1)),
  constraint ck_plancuota_monto check (monto_gs > 0),
  constraint ck_plancuota_pago check (
    estado <> 'PAGADA' or (fecha_pago is not null and id_pago is not null)),
  constraint uq_plancuota_nro unique (id_plan_pago, nro_cuota),
  constraint fk_plancuota_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa),
  constraint fk_plancuota_plan foreign key (id_plan_pago, id_conexion)
    references plan_pago (id_plan_pago, id_conexion),
  constraint fk_plancuota_pago foreign key (id_pago, id_conexion)
    references pago (id_pago, id_conexion)
);

create index ix_plancuota_plan     on plan_pago_cuota (id_plan_pago, id_conexion);
create index ix_plancuota_conexion on plan_pago_cuota (id_conexion, id_empresa);
create index ix_plancuota_pago     on plan_pago_cuota (id_pago, id_conexion);
create index ix_plancuota_venc     on plan_pago_cuota (estado, fecha_vencimiento);

insert into permiso (codigo, nombre, descripcion) values ('PLAN_PAGO_GESTIONAR', 'Gestionar planes de pago', 'Crea, confirma y cierra planes de pago para usuarios morosos');
insert into permiso (codigo, nombre, descripcion) values ('PLAN_PAGO_VER', 'Ver planes de pago', 'Consulta los planes de pago de la prestadora y su cumplimiento');
insert into permiso (codigo, nombre, descripcion) values ('PLAN_PAGO_VER_PROPIO', 'Ver mi plan de pago', 'El usuario consulta su propio plan de pago y sus cuotas');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (
    ('ADMINISTRADOR', 'PLAN_PAGO_GESTIONAR'),
    ('ADMINISTRADOR', 'PLAN_PAGO_VER'),
    ('USUARIO_FINAL', 'PLAN_PAGO_VER_PROPIO'));
commit;
