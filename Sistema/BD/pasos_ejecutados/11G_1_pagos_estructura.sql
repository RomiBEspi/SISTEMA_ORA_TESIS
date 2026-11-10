-- =====================================================================
-- AGUATERA - Paso 11G: pagos y aplicacion a comprobantes
-- PAGO pasa a ser la transaccion de una conexion; PAGO_APLICACION dice a que comprobante se aplico cuanto.
-- El excedente queda como saldo a favor (FN_SALDO_A_FAVOR) y se aplica al siguiente comprobante.
-- Requisito: PAGO y PAGO_CONCILIACION vacias (la estructura de PAGO cambia).
-- Orden: 11G_1 (estructura), 11G_2 (funciones y triggers), 11G_3 (pruebas y limpieza).
-- RF propuestos: RF-38 (pago a varios comprobantes), RF-39 (saldo a favor), RF-40 (reversion de pagos).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

alter table pago drop constraint fk_pago_comp;
drop index ix_pago_comp;
alter table pago drop column id_comprobante;
alter table pago add (id_conexion number not null);
alter table pago add constraint fk_pago_conexion foreign key (id_conexion, id_empresa)
  references conexion (id_conexion, id_empresa);
alter table pago add constraint uq_pago_id_conexion unique (id_pago, id_conexion);
create index ix_pago_conexion on pago (id_conexion, id_empresa);

alter table pago_conciliacion drop constraint ck_pagconc_motivo;
alter table pago_conciliacion add constraint ck_pagconc_motivo
  check (motivo in ('COMPROBANTE_INEXISTENTE','COMPROBANTE_ANULADO','PAGO_NO_INICIADO'));

create table pago_aplicacion (
  id_aplicacion         number generated always as identity primary key,
  id_empresa            number not null,
  id_conexion           number not null,
  id_pago               number not null,
  id_comprobante        number not null,
  monto_aplicado_gs     number(14,0) not null,
  origen                varchar2(12) default 'DIRECTA' not null
                        constraint ck_pagoaplic_origen check (origen in ('DIRECTA','SALDO_FAVOR')),
  estado                varchar2(10) default 'VIGENTE' not null
                        constraint ck_pagoaplic_estado check (estado in ('VIGENTE','REVERTIDA')),
  fecha_aplicacion      timestamp default systimestamp not null,
  id_usuario            number not null
                        constraint fk_pagoaplic_usuario references usuario (id_usuario),
  fecha_reversion       timestamp,
  motivo_reversion      varchar2(250),
  id_usuario_reversion  number
                        constraint fk_pagoaplic_usurev references usuario (id_usuario),
  constraint ck_pagoaplic_monto check (monto_aplicado_gs > 0),
  constraint ck_pagoaplic_rev check (estado <> 'REVERTIDA'
    or (fecha_reversion is not null and motivo_reversion is not null
        and id_usuario_reversion is not null)),
  constraint uq_pagoaplic unique (id_pago, id_comprobante),
  constraint fk_pagoaplic_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa),
  constraint fk_pagoaplic_pago foreign key (id_pago, id_conexion)
    references pago (id_pago, id_conexion),
  constraint fk_pagoaplic_comp foreign key (id_comprobante, id_conexion)
    references comprobante (id_comprobante, id_conexion)
);

create index ix_pagoaplic_pago     on pago_aplicacion (id_pago, id_conexion);
create index ix_pagoaplic_comp     on pago_aplicacion (id_comprobante, id_conexion);
create index ix_pagoaplic_conexion on pago_aplicacion (id_conexion, id_empresa);
create index ix_pagoaplic_usuario  on pago_aplicacion (id_usuario);
create index ix_pagoaplic_usurev   on pago_aplicacion (id_usuario_reversion);

insert into permiso (codigo, nombre, descripcion) values ('PAGO_ANULAR', 'Anular un pago', 'Anula o revierte un pago registrado, con motivo');
insert into permiso (codigo, nombre, descripcion) values ('CONCILIACION_GESTIONAR', 'Resolver pagos por conciliar', 'Resuelve los pagos recibidos que no calzan con un comprobante');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (
    ('ADMINISTRADOR', 'PAGO_ANULAR'),
    ('ADMINISTRADOR', 'CONCILIACION_GESTIONAR'));
commit;
