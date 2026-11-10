-- =====================================================================
-- AGUATERA - Paso 11I: seguimiento del nodo y ordenes de cierre y apertura
-- Estado que reporta el nodo en cada lectura; ORDEN_NODO con contador anti-repeticion asignado por la base;
-- un corte o reactivacion por nodo solo se ejecuta con la orden confirmada; vista V_NODO_SEGUIMIENTO.
-- Orden: 11I_1 (estructura y permisos), 11I_2 (triggers, vista y recompilacion), 11I_3 (pruebas y limpieza).
-- RF propuestos: RF-44 (estado del nodo), RF-45 (ordenes al nodo), RF-46 (seguimiento actual de cada nodo).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

alter table lectura add (
  estado_valvula    varchar2(11) default 'DESCONOCIDA' not null,
  rssi_dbm          number(5),
  snr_db            number(5,2),
  bateria_mv        number(5),
  version_firmware  varchar2(20));
alter table lectura add constraint ck_lect_valvula
  check (estado_valvula in ('ABIERTA','CERRADA','DESCONOCIDA'));
alter table lectura add constraint ck_lect_rssi
  check (rssi_dbm is null or (rssi_dbm >= -200 and rssi_dbm <= 0));
alter table lectura add constraint ck_lect_snr
  check (snr_db is null or (snr_db >= -50 and snr_db <= 50));
alter table lectura add constraint ck_lect_bateria
  check (bateria_mv is null or (bateria_mv >= 0 and bateria_mv <= 10000));

alter table nodo add (ultimo_contador_orden number(10) default 0 not null);
alter table nodo add constraint ck_nodo_contorden check (ultimo_contador_orden >= 0);

alter table evento_servicio add constraint uq_evsrv_evento_nodo unique (id_evento, id_nodo);

create table orden_nodo (
  id_orden                   number generated always as identity primary key,
  id_empresa                 number not null,
  id_nodo                    number not null,
  id_evento                  number,
  id_usuario                 number not null
                             constraint fk_orden_usuario references usuario (id_usuario),
  tipo                       varchar2(6) not null
                             constraint ck_orden_tipo check (tipo in ('CERRAR','ABRIR')),
  origen                     varchar2(10) default 'AUTOMATICA' not null
                             constraint ck_orden_origen check (origen in ('AUTOMATICA','MANUAL')),
  contador_orden             number(10) not null,
  estado                     varchar2(10) default 'PENDIENTE' not null
                             constraint ck_orden_estado
                             check (estado in ('PENDIENTE','ENVIADA','CONFIRMADA','FALLIDA','EXPIRADA')),
  intentos                   number(3) default 0 not null,
  fecha_creacion             timestamp default systimestamp not null,
  fecha_envio                timestamp,
  fecha_confirmacion         timestamp,
  estado_valvula_confirmado  varchar2(11)
                             constraint ck_orden_valvula
                             check (estado_valvula_confirmado in ('ABIERTA','CERRADA')),
  id_lectura_confirmacion    number
                             constraint fk_orden_lectura references lectura (id_lectura),
  motivo_falla               varchar2(250),
  constraint ck_orden_intentos check (intentos >= 0),
  constraint ck_orden_evento check (
    (origen = 'AUTOMATICA' and id_evento is not null)
    or (origen = 'MANUAL' and id_evento is null)),
  constraint ck_orden_envio check (
    estado not in ('ENVIADA','CONFIRMADA') or fecha_envio is not null),
  constraint ck_orden_confirma check (
    estado <> 'CONFIRMADA'
    or (fecha_confirmacion is not null
        and ((tipo = 'CERRAR' and estado_valvula_confirmado = 'CERRADA')
             or (tipo = 'ABRIR' and estado_valvula_confirmado = 'ABIERTA')))),
  constraint ck_orden_falla check (
    estado not in ('FALLIDA','EXPIRADA') or motivo_falla is not null),
  constraint uq_orden_contador unique (id_nodo, contador_orden),
  constraint fk_orden_nodo foreign key (id_nodo, id_empresa)
    references nodo (id_nodo, id_empresa),
  constraint fk_orden_evento foreign key (id_evento, id_nodo)
    references evento_servicio (id_evento, id_nodo)
);

create unique index ux_orden_abierta on orden_nodo
  (case when estado in ('PENDIENTE','ENVIADA') then id_nodo end);
create index ix_orden_nodo    on orden_nodo (id_nodo, id_empresa);
create index ix_orden_evento  on orden_nodo (id_evento, id_nodo);
create index ix_orden_usuario on orden_nodo (id_usuario);
create index ix_orden_lectura on orden_nodo (id_lectura_confirmacion);
create index ix_orden_estado  on orden_nodo (estado, fecha_creacion);

insert into permiso (codigo, nombre, descripcion) values ('NODO_MONITOREAR', 'Monitorear los nodos', 'Consulta el seguimiento de cada nodo: ultimo estado, senal, bateria, alertas y ordenes');
insert into permiso (codigo, nombre, descripcion) values ('SERVICIO_MANUAL_REGISTRAR', 'Registrar cortes y reconexiones manuales', 'Registra cortes y reconexiones sin nodo y envia ordenes manuales de cierre y apertura');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (
    ('ADMINISTRADOR', 'NODO_MONITOREAR'),
    ('ADMINISTRADOR', 'SERVICIO_MANUAL_REGISTRAR'));
commit;
