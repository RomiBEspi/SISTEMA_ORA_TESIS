update parametro set descripcion = 'Plazo de la intimacion previa al corte, contado desde su notificacion, en dias habiles. Minimo 15 dias (Ley 1614, art. 54; Reglamento de Calidad, art. 81)'
 where codigo = 'DIAS_GRACIA_CORTE';

insert into tipo_cargo (codigo, nombre, unidad, sujeto_tasa) values ('CARGO_DESCONEXION', 'Cargo de desconexion por falta de pago', 'GS_UNICO', 'N');
insert into tipo_cargo (codigo, nombre, unidad, sujeto_tasa) values ('CARGO_RECONEXION', 'Cargo de reconexion del servicio', 'GS_UNICO', 'N');

insert into permiso (codigo, nombre, descripcion) values ('INTIMACION_GESTIONAR', 'Gestionar intimaciones de pago', 'Emite y registra la notificacion de las intimaciones previas al corte');
insert into permiso (codigo, nombre, descripcion) values ('INTIMACION_VER_PROPIA', 'Ver mis intimaciones', 'El usuario consulta las intimaciones de pago que recibio');
insert into permiso (codigo, nombre, descripcion) values ('FERIADO_GESTIONAR', 'Gestionar el calendario de feriados', 'Carga los dias no laborables que se excluyen del computo de los plazos en dias habiles');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (
    ('ADMINISTRADOR', 'INTIMACION_GESTIONAR'),
    ('USUARIO_FINAL', 'INTIMACION_VER_PROPIA'),
    ('ADMIN_PLATAFORMA', 'FERIADO_GESTIONAR'));
commit;

alter table evento_servicio add (
  fecha_notif_erssan  date,
  constancia_erssan   varchar2(100),
  fecha_solicitud     timestamp);
alter table evento_servicio add constraint ck_evsrv_erssan check (
  (fecha_notif_erssan is null and constancia_erssan is null)
  or (fecha_notif_erssan is not null and constancia_erssan is not null
      and tipo = 'CORTE' and estado = 'EJECUTADO'
      and fecha_notif_erssan >= trunc(fecha_ejecucion)));
alter table evento_servicio add constraint ck_evsrv_solicitud check (
  fecha_solicitud is null
  or (tipo = 'REACTIVACION' and (fecha_ejecucion is null or fecha_solicitud <= fecha_ejecucion)));

create table feriado (
  fecha           date not null
                  constraint pk_feriado primary key,
  descripcion     varchar2(100) not null,
  id_usuario      number not null
                  constraint fk_feriado_usuario references usuario (id_usuario),
  fecha_creacion  date default sysdate not null,
  constraint ck_feriado_fecha check (fecha = trunc(fecha))
);
create index ix_feriado_usuario on feriado (id_usuario);

create table intimacion (
  id_intimacion          number generated always as identity primary key,
  id_empresa             number not null,
  id_conexion            number not null,
  id_usuario             number not null
                         constraint fk_intim_usuario references usuario (id_usuario),
  medio                  varchar2(10) not null
                         constraint ck_intim_medio check (medio in ('TELEGRAMA','NOTA')),
  numero_constancia      varchar2(60) not null,
  deuda_acumulada_gs     number(14,0) not null,
  recargos_gs            number(14,0) default 0 not null,
  costo_desconexion_gs   number(14,0) default 0 not null,
  costo_reconexion_gs    number(14,0) default 0 not null,
  plazo_dias             number(3) not null,
  plazo_tipo             varchar2(8) default 'HABILES' not null
                         constraint ck_intim_plazo_tipo check (plazo_tipo in ('HABILES','CORRIDOS')),
  fecha_emision          date not null,
  fecha_notificacion     date,
  fecha_recepcion        date,
  fecha_prorroga         date,
  estado                 varchar2(12) default 'EMITIDA' not null
                         constraint ck_intim_estado
                         check (estado in ('EMITIDA','NOTIFICADA','REGULARIZADA','ANULADA')),
  motivo_cierre          varchar2(250),
  fecha_creacion         timestamp default systimestamp not null,
  constraint ck_intim_montos check (
    deuda_acumulada_gs > 0 and recargos_gs >= 0
    and costo_desconexion_gs >= 0 and costo_reconexion_gs >= 0),
  constraint ck_intim_plazo check (plazo_dias >= 1),
  constraint ck_intim_notif check (
    estado in ('EMITIDA','ANULADA') or fecha_notificacion is not null),
  constraint ck_intim_fechas check (
    (fecha_notificacion is null or fecha_notificacion >= fecha_emision)
    and (fecha_recepcion is null
         or (fecha_notificacion is not null and fecha_recepcion >= fecha_notificacion))
    and (fecha_prorroga is null
         or (fecha_notificacion is not null and fecha_prorroga >= fecha_notificacion))),
  constraint ck_intim_cierre check (
    estado not in ('REGULARIZADA','ANULADA') or motivo_cierre is not null),
  constraint fk_intim_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa)
);
create index ix_intim_conexion on intimacion (id_conexion, id_empresa);
create index ix_intim_usuario  on intimacion (id_usuario);
create index ix_intim_estado   on intimacion (estado, fecha_notificacion);
