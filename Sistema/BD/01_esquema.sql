-- =====================================================================
-- AGUATERA - Archivo 01: tablas, indices y vista (57 tablas, 3 vistas)
-- Ejecutar conectado como AGUATERA, usando el servicio _tp:
--     connect aguatera@oracloudatp_tp
-- Orden de instalacion: 01, 02, 03, 04, 05.
-- Si algun comando falla, el script se detiene (whenever sqlerror).
-- Las columnas figuran en orden logico; en la base real algunas quedaron
-- al final por los ALTER sucesivos. El orden de las columnas no cambia el
-- comportamiento.
-- =====================================================================

set sqlblanklines on
set define off
whenever sqlerror exit failure rollback

-- ---------------------------------------------------------------------
-- 1. Empresas y catalogos de prestadoras
-- ---------------------------------------------------------------------

create table tipo_prestadora (
  id_tipo_prestadora  number generated always as identity primary key,
  codigo              varchar2(10)  not null,
  nombre              varchar2(150) not null,
  estado              varchar2(10)  default 'ACTIVO' not null
                      constraint ck_tipoprest_estado
                      check (estado in ('ACTIVO','INACTIVO')),
  constraint uq_tipoprest_codigo unique (codigo)
);

create table regimen_prestacion (
  id_regimen                  number generated always as identity primary key,
  codigo                      varchar2(20)  not null,
  nombre                      varchar2(100) not null,
  base_legal                  varchar2(100),
  instrumento_habilitante     varchar2(40),
  revision_tarifaria_anios    number,
  horizonte_evaluacion_anios  number,
  constraint uq_regimen_codigo unique (codigo)
);

create table empresa (
  id_empresa          number generated always as identity primary key,
  nombre              varchar2(150) not null,
  id_tipo_prestadora  number not null
                      constraint fk_empresa_tipoprest references tipo_prestadora (id_tipo_prestadora),
  id_regimen          number not null
                      constraint fk_empresa_regimen references regimen_prestacion (id_regimen),
  ruc                 varchar2(20),
  direccion           varchar2(250),
  telefono            varchar2(30),
  email               varchar2(120),
  estado              varchar2(10)  default 'ACTIVA' not null
                      constraint ck_empresa_estado
                      check (estado in ('ACTIVA','INACTIVA')),
  es_sistema          varchar2(1)   default 'N' not null
                      constraint ck_empresa_essist
                      check (es_sistema in ('S','N')),
  fecha_registro      date default sysdate not null,
  constraint uq_empresa_ruc unique (ruc)
);

create index ix_empresa_tipoprest on empresa (id_tipo_prestadora);
create index ix_empresa_regimen   on empresa (id_regimen);

-- ---------------------------------------------------------------------
-- 2. Personas, usuarios, roles y permisos
-- ---------------------------------------------------------------------

create table persona (
  id_persona          number generated always as identity primary key,
  id_empresa          number not null
                      constraint fk_persona_empresa references empresa (id_empresa),
  nombre              varchar2(100) not null,
  apellido            varchar2(100) not null,
  cedula              varchar2(20),
  telefono            varchar2(30),
  email               varchar2(120),
  direccion           varchar2(250),
  estado              varchar2(10) default 'ACTIVA' not null
                      constraint ck_persona_estado
                      check (estado in ('ACTIVA','INACTIVA')),
  fecha_creacion      date default sysdate not null,
  fecha_modificacion  date,
  constraint uq_persona_id_empresa unique (id_persona, id_empresa)
);

create index ix_persona_empresa on persona (id_empresa);

-- La cedula puede completarse despues de la carga inicial; cuando existe, no se repite en la empresa
create unique index ux_persona_cedula on persona
  (case when cedula is not null then id_empresa end, cedula);

create table rol (
  id_rol       number generated always as identity primary key,
  nombre       varchar2(50)  not null,
  descripcion  varchar2(250),
  constraint uq_rol_nombre unique (nombre)
);

create table permiso (
  id_permiso   number generated always as identity primary key,
  codigo       varchar2(60)  not null,
  nombre       varchar2(100) not null,
  descripcion  varchar2(250),
  constraint uq_permiso_codigo unique (codigo)
);

create table rol_permiso (
  id_rol      number not null
              constraint fk_rolperm_rol references rol (id_rol),
  id_permiso  number not null
              constraint fk_rolperm_permiso references permiso (id_permiso),
  constraint pk_rol_permiso primary key (id_rol, id_permiso)
);

create index ix_rolperm_permiso on rol_permiso (id_permiso);

create table usuario (
  id_usuario          number generated always as identity primary key,
  id_empresa          number not null,
  id_persona          number not null,
  nombre_usuario      varchar2(60)  not null,
  email               varchar2(120),
  clave_hash          varchar2(255) not null,
  estado              varchar2(12) default 'PENDIENTE' not null
                      constraint ck_usuario_estado
                      check (estado in ('PENDIENTE','ACTIVO','DESACTIVADO')),
  intentos_fallidos   number default 0 not null,
  debe_cambiar_clave  char(1) default 'N' not null
                      constraint ck_usuario_cambiar_clave check (debe_cambiar_clave in ('S','N')),
  ultimo_acceso       date,
  fecha_creacion      date default sysdate not null,
  fecha_modificacion  date,
  constraint uq_usuario_nombre  unique (nombre_usuario),
  constraint uq_usuario_persona unique (id_persona),
  constraint uq_usuario_id_empresa unique (id_usuario, id_empresa),
  constraint fk_usuario_empresa foreign key (id_empresa)
    references empresa (id_empresa),
  constraint fk_usuario_persona foreign key (id_persona, id_empresa)
    references persona (id_persona, id_empresa)
);

create index ix_usuario_empresa on usuario (id_empresa);

create table usuario_rol (
  id_usuario        number not null
                    constraint fk_usurol_usuario references usuario (id_usuario),
  id_rol            number not null
                    constraint fk_usurol_rol references rol (id_rol),
  fecha_asignacion  date default sysdate not null,
  constraint pk_usuario_rol primary key (id_usuario, id_rol)
);

create index ix_usurol_rol on usuario_rol (id_rol);

-- ---------------------------------------------------------------------
-- 3. Documentos de usuario
-- ---------------------------------------------------------------------

create table tipo_documento (
  id_tipo_documento  number generated always as identity primary key,
  id_empresa         number not null
                     constraint fk_tipodoc_empresa references empresa (id_empresa),
  codigo             varchar2(30)  not null,
  nombre             varchar2(150) not null,
  obligatorio        varchar2(1) default 'S' not null
                     constraint ck_tipodoc_oblig check (obligatorio in ('S','N')),
  estado             varchar2(10) default 'ACTIVO' not null
                     constraint ck_tipodoc_estado check (estado in ('ACTIVO','INACTIVO')),
  constraint uq_tipodoc_codigo unique (id_empresa, codigo),
  constraint uq_tipodoc_id_empresa unique (id_tipo_documento, id_empresa)
);

create index ix_tipodoc_empresa on tipo_documento (id_empresa);

create table documento_usuario (
  id_documento          number generated always as identity primary key,
  id_empresa            number not null,
  id_usuario            number not null,
  id_tipo_documento     number not null,
  nombre_archivo        varchar2(255) not null,
  tipo_mime             varchar2(100),
  archivo               blob not null,
  estado                varchar2(12) default 'PRESENTADO' not null
                        constraint ck_docusu_estado
                        check (estado in ('PRESENTADO','APROBADO','RECHAZADO')),
  motivo_rechazo        varchar2(250),
  id_usuario_revisor    number,
  fecha_presentacion    date default sysdate not null,
  fecha_revision        date,
  constraint uq_docusu_usuario_tipo unique (id_usuario, id_tipo_documento),
  constraint ck_docusu_motivo check (estado <> 'RECHAZADO' or motivo_rechazo is not null),
  constraint fk_docusu_empresa foreign key (id_empresa)
    references empresa (id_empresa),
  constraint fk_docusu_usuario foreign key (id_usuario, id_empresa)
    references usuario (id_usuario, id_empresa),
  constraint fk_docusu_tipo foreign key (id_tipo_documento, id_empresa)
    references tipo_documento (id_tipo_documento, id_empresa),
  constraint fk_docusu_revisor foreign key (id_usuario_revisor, id_empresa)
    references usuario (id_usuario, id_empresa)
);

create index ix_docusu_empresa on documento_usuario (id_empresa);
create index ix_docusu_tipo    on documento_usuario (id_tipo_documento, id_empresa);
create index ix_docusu_revisor on documento_usuario (id_usuario_revisor, id_empresa);

-- ---------------------------------------------------------------------
-- 4. Planes de servicio y suscripcion
-- ---------------------------------------------------------------------

create table plan_servicio (
  id_plan             number generated always as identity primary key,
  codigo              varchar2(20)  not null,
  nombre              varchar2(60)  not null,
  descripcion         varchar2(250),
  incluye_medicion    varchar2(1) default 'N' not null
                      constraint ck_plan_medicion check (incluye_medicion in ('S','N')),
  incluye_dashboards  varchar2(1) default 'N' not null
                      constraint ck_plan_dash check (incluye_dashboards in ('S','N')),
  estado              varchar2(10) default 'ACTIVO' not null
                      constraint ck_plan_estado check (estado in ('ACTIVO','INACTIVO')),
  constraint uq_plan_codigo unique (codigo)
);

create table suscripcion (
  id_suscripcion  number generated always as identity primary key,
  id_empresa      number not null
                  constraint fk_susc_empresa references empresa (id_empresa),
  id_plan         number not null
                  constraint fk_susc_plan references plan_servicio (id_plan),
  id_usuario      number not null
                  constraint fk_susc_usuario references usuario (id_usuario),
  fecha_inicio    timestamp default systimestamp not null,
  fecha_fin       timestamp,
  motivo          varchar2(250),
  constraint ck_susc_fechas check (fecha_fin is null or fecha_fin >= fecha_inicio),
  constraint ck_susc_motivo check (fecha_fin is null or motivo is not null)
);

create unique index ux_susc_activa on suscripcion
  (case when fecha_fin is null then id_empresa end);
create index ix_susc_empresa on suscripcion (id_empresa, fecha_inicio);
create index ix_susc_plan    on suscripcion (id_plan);
create index ix_susc_usuario on suscripcion (id_usuario);

-- ---------------------------------------------------------------------
-- 5. Auditoria (solo insercion: ver triggers en el archivo 02)
-- ---------------------------------------------------------------------

create table auditoria_aplicativo (
  id_auditoria     number generated always as identity primary key,
  id_empresa       number not null
                   constraint fk_audapp_empresa references empresa (id_empresa),
  id_usuario       number not null
                   constraint fk_audapp_usuario references usuario (id_usuario),
  accion           varchar2(40)  not null,
  entidad          varchar2(60)  not null,
  id_registro      varchar2(60),
  valor_anterior   varchar2(4000),
  valor_nuevo      varchar2(4000),
  motivo           varchar2(250),
  fecha_hora       timestamp default systimestamp not null,
  ip               varchar2(45),
  detalle          varchar2(4000)
);

create index ix_audapp_empresa_fecha on auditoria_aplicativo (id_empresa, fecha_hora);
create index ix_audapp_usuario       on auditoria_aplicativo (id_usuario);
create index ix_audapp_entidad       on auditoria_aplicativo (entidad, id_registro);

create table auditoria_db (
  id_auditoria_db   number generated always as identity primary key,
  id_empresa        number not null
                    constraint fk_auddb_empresa references empresa (id_empresa),
  id_usuario        number not null
                    constraint fk_auddb_usuario references usuario (id_usuario),
  usuario_db        varchar2(128) not null,
  evento            varchar2(40)  not null,
  objeto_afectado   varchar2(200),
  resultado         varchar2(10) default 'EXITO' not null
                    constraint ck_auddb_resultado check (resultado in ('EXITO','FALLO')),
  fecha_hora        timestamp default systimestamp not null,
  ip                varchar2(45),
  detalle           varchar2(4000)
);

create index ix_auddb_fecha   on auditoria_db (fecha_hora);
create index ix_auddb_empresa on auditoria_db (id_empresa);
create index ix_auddb_usuario on auditoria_db (id_usuario);

-- ---------------------------------------------------------------------
-- 6. Dispositivos y pasarelas
-- ---------------------------------------------------------------------

create table tipo_dispositivo (
  id_tipo_dispositivo  number generated always as identity primary key,
  codigo               varchar2(20)  not null,
  nombre               varchar2(100) not null,
  constraint uq_tipodisp_codigo unique (codigo)
);

create table dispositivo (
  id_dispositivo       number generated always as identity primary key,
  id_empresa           number not null
                       constraint fk_disp_empresa references empresa (id_empresa),
  id_tipo_dispositivo  number not null
                       constraint fk_disp_tipo references tipo_dispositivo (id_tipo_dispositivo),
  modelo               varchar2(100),
  numero_serie         varchar2(100) not null,
  id_lora              varchar2(40),
  clave_lora           varchar2(128),
  estado               varchar2(12) default 'DISPONIBLE' not null
                       constraint ck_disp_estado
                       check (estado in ('DISPONIBLE','EN_USO','AVERIADO','RETIRADO')),
  fecha_adquisicion    date,
  fecha_creacion       date default sysdate not null,
  fecha_modificacion   date,
  constraint uq_disp_serie unique (id_empresa, id_tipo_dispositivo, numero_serie),
  constraint uq_disp_idlora unique (id_lora),
  constraint uq_disp_id_empresa unique (id_dispositivo, id_empresa),
  constraint uq_disp_id_tipo unique (id_dispositivo, id_tipo_dispositivo)
);

create index ix_disp_empresa on dispositivo (id_empresa);
create index ix_disp_tipo    on dispositivo (id_tipo_dispositivo);

create table pasarela (
  id_pasarela         number generated always as identity primary key,
  id_empresa          number not null
                      constraint fk_pasarela_empresa references empresa (id_empresa),
  nombre              varchar2(100) not null,
  ubicacion           varchar2(250),
  latitud             number(9,6),
  longitud            number(9,6),
  estado              varchar2(10) default 'ACTIVA' not null
                      constraint ck_pasarela_estado
                      check (estado in ('ACTIVA','INACTIVA','EN_FALLA')),
  ultimo_contacto     timestamp,
  fecha_creacion      date default sysdate not null,
  fecha_modificacion  date,
  constraint uq_pasarela_nombre unique (id_empresa, nombre),
  constraint uq_pasarela_id_empresa unique (id_pasarela, id_empresa)
);

create index ix_pasarela_empresa on pasarela (id_empresa);

create table pasarela_dispositivo (
  id_pasarela_dispositivo  number generated always as identity primary key,
  id_empresa               number not null,
  id_pasarela              number not null,
  id_dispositivo           number not null,
  id_tipo_dispositivo      number not null,
  fecha_inicio             timestamp default systimestamp not null,
  fecha_fin                timestamp,
  motivo                   varchar2(250),
  id_usuario               number not null
                           constraint fk_pasdisp_usuario references usuario (id_usuario),
  constraint ck_pasdisp_fechas check (fecha_fin is null or fecha_fin >= fecha_inicio),
  constraint ck_pasdisp_motivo check (fecha_fin is null or motivo is not null),
  constraint fk_pasdisp_pasarela foreign key (id_pasarela, id_empresa)
    references pasarela (id_pasarela, id_empresa),
  constraint fk_pasdisp_disp foreign key (id_dispositivo, id_empresa)
    references dispositivo (id_dispositivo, id_empresa),
  constraint fk_pasdisp_tipo foreign key (id_dispositivo, id_tipo_dispositivo)
    references dispositivo (id_dispositivo, id_tipo_dispositivo)
);

create unique index ux_pasdisp_disp_activo on pasarela_dispositivo
  (case when fecha_fin is null then id_dispositivo end);
create unique index ux_pasdisp_slot_activo on pasarela_dispositivo
  (case when fecha_fin is null then id_pasarela end,
   case when fecha_fin is null then id_tipo_dispositivo end);
create index ix_pasdisp_pasarela on pasarela_dispositivo (id_pasarela, id_empresa);
create index ix_pasdisp_disp     on pasarela_dispositivo (id_dispositivo, id_empresa);
create index ix_pasdisp_usuario  on pasarela_dispositivo (id_usuario);

-- ---------------------------------------------------------------------
-- 7. Conexiones y nodos
-- ---------------------------------------------------------------------

create table conexion (
  id_conexion         number generated always as identity primary key,
  id_empresa          number not null,
  id_persona          number not null,
  codigo              varchar2(30)  not null,
  direccion           varchar2(250) not null,
  calle               varchar2(60),
  nro_casa            varchar2(10),
  manzana             varchar2(10),
  lote                varchar2(10),
  estado_servicio     varchar2(10) default 'ACTIVO' not null
                      constraint ck_conexion_estserv
                      check (estado_servicio in ('ACTIVO','EN_MORA','CORTADO')),
  estado              varchar2(10) default 'PENDIENTE' not null
                      constraint ck_conexion_estado
                      check (estado in ('PENDIENTE','ACTIVA','INACTIVA')),
  fecha_creacion      date default sysdate not null,
  fecha_modificacion  date,
  constraint uq_conexion_codigo unique (id_empresa, codigo),
  constraint uq_conexion_id_empresa unique (id_conexion, id_empresa),
  constraint fk_conexion_persona foreign key (id_persona, id_empresa)
    references persona (id_persona, id_empresa)
);

create index ix_conexion_empresa on conexion (id_empresa);
create index ix_conexion_persona on conexion (id_persona, id_empresa);
create index ix_conexion_calle on conexion (id_empresa, calle, manzana, lote);

create table nodo (
  id_nodo             number generated always as identity primary key,
  id_empresa          number not null,
  id_conexion         number not null,
  id_pasarela         number not null,
  codigo              varchar2(30)  not null,
  latitud             number(9,6),
  longitud            number(9,6),
  estado              varchar2(10) default 'PENDIENTE' not null
                      constraint ck_nodo_estado
                      check (estado in ('PENDIENTE','ACTIVO','INACTIVO','EN_FALLA')),
  ultimo_contador_orden number(10) default 0 not null,
  fecha_instalacion   date,
  fecha_creacion      date default sysdate not null,
  fecha_modificacion  date,
  constraint ck_nodo_contorden check (ultimo_contador_orden >= 0),
  constraint uq_nodo_codigo unique (id_empresa, codigo),
  constraint uq_nodo_id_empresa unique (id_nodo, id_empresa),
  constraint uq_nodo_id_conexion unique (id_nodo, id_conexion),
  constraint fk_nodo_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa),
  constraint fk_nodo_pasarela foreign key (id_pasarela, id_empresa)
    references pasarela (id_pasarela, id_empresa)
);

create index ix_nodo_empresa  on nodo (id_empresa);
create index ix_nodo_pasarela on nodo (id_pasarela, id_empresa);
create index ix_nodo_conexion on nodo (id_conexion, id_empresa);
create unique index ux_nodo_conexion_activa on nodo
  (case when estado <> 'INACTIVO' then id_conexion end);

create table nodo_dispositivo (
  id_nodo_dispositivo  number generated always as identity primary key,
  id_empresa           number not null,
  id_nodo              number not null,
  id_dispositivo       number not null,
  id_tipo_dispositivo  number not null,
  fecha_inicio         timestamp default systimestamp not null,
  fecha_fin            timestamp,
  motivo               varchar2(250),
  id_usuario           number not null
                       constraint fk_nododisp_usuario references usuario (id_usuario),
  constraint ck_nododisp_fechas check (fecha_fin is null or fecha_fin >= fecha_inicio),
  constraint ck_nododisp_motivo check (fecha_fin is null or motivo is not null),
  constraint fk_nododisp_nodo foreign key (id_nodo, id_empresa)
    references nodo (id_nodo, id_empresa),
  constraint fk_nododisp_disp foreign key (id_dispositivo, id_empresa)
    references dispositivo (id_dispositivo, id_empresa),
  constraint fk_nododisp_tipo foreign key (id_dispositivo, id_tipo_dispositivo)
    references dispositivo (id_dispositivo, id_tipo_dispositivo)
);

create unique index ux_nododisp_disp_activo on nodo_dispositivo
  (case when fecha_fin is null then id_dispositivo end);
create unique index ux_nododisp_slot_activo on nodo_dispositivo
  (case when fecha_fin is null then id_nodo end,
   case when fecha_fin is null then id_tipo_dispositivo end);
create index ix_nododisp_nodo    on nodo_dispositivo (id_nodo, id_empresa);
create index ix_nododisp_disp    on nodo_dispositivo (id_dispositivo, id_empresa);
create index ix_nododisp_usuario on nodo_dispositivo (id_usuario);

-- ---------------------------------------------------------------------
-- 8. Calibracion, lecturas y alertas
-- ---------------------------------------------------------------------

create table calibracion (
  id_calibracion       number generated always as identity primary key,
  id_empresa           number not null,
  id_dispositivo       number not null,
  id_usuario           number not null
                       constraint fk_calib_usuario references usuario (id_usuario),
  fecha_calibracion    timestamp default systimestamp not null,
  volumen_patron_l     number(10,3) not null,
  volumen_medido_l     number(10,3) not null,
  factor_calibracion   number generated always as (volumen_patron_l / volumen_medido_l) virtual,
  estado               varchar2(12) default 'VIGENTE' not null
                       constraint ck_calib_estado check (estado in ('VIGENTE','REEMPLAZADA')),
  observacion          varchar2(250),
  constraint ck_calib_patron check (volumen_patron_l > 0),
  constraint ck_calib_medido check (volumen_medido_l > 0),
  constraint fk_calib_disp foreign key (id_dispositivo, id_empresa)
    references dispositivo (id_dispositivo, id_empresa)
);

create unique index ux_calib_vigente on calibracion
  (case when estado = 'VIGENTE' then id_dispositivo end);
create index ix_calib_disp    on calibracion (id_dispositivo, id_empresa);
create index ix_calib_usuario on calibracion (id_usuario);

create table lectura (
  id_lectura            number generated always as identity primary key,
  id_empresa            number not null,
  id_nodo               number not null,
  id_dispositivo        number not null,
  id_calibracion        number
                        constraint fk_lect_calib references calibracion (id_calibracion),
  contador_mensaje      number not null,
  litros_acumulados     number(14,3) not null,
  consumo_intervalo_l   number(12,3),
  consumo_corregido_l   number(12,3),
  reinicio_contador     varchar2(1) default 'N' not null
                        constraint ck_lect_reinicio check (reinicio_contador in ('S','N')),
  estado_valvula        varchar2(11) default 'DESCONOCIDA' not null,
  rssi_dbm              number(5),
  snr_db                number(5,2),
  bateria_mv            number(5),
  version_firmware      varchar2(20),
  fecha_medicion        timestamp not null,
  fecha_recepcion       timestamp default systimestamp not null,
  motivo_correccion     varchar2(250),
  id_usuario_correccion number
                        constraint fk_lect_usuario references usuario (id_usuario),
  fecha_correccion      timestamp,
  constraint ck_lect_acum check (litros_acumulados >= 0),
  constraint ck_lect_consumo check (consumo_intervalo_l is null or consumo_intervalo_l >= 0),
  constraint ck_lect_correccion check (
    consumo_corregido_l is null
    or (motivo_correccion is not null and id_usuario_correccion is not null
        and fecha_correccion is not null)),
  constraint ck_lect_valvula check (estado_valvula in ('ABIERTA','CERRADA','DESCONOCIDA')),
  constraint ck_lect_rssi check (rssi_dbm is null or (rssi_dbm >= -200 and rssi_dbm <= 0)),
  constraint ck_lect_snr check (snr_db is null or (snr_db >= -50 and snr_db <= 50)),
  constraint ck_lect_bateria check (bateria_mv is null or (bateria_mv >= 0 and bateria_mv <= 10000)),
  constraint uq_lect_contador unique (id_nodo, contador_mensaje),
  constraint fk_lect_nodo foreign key (id_nodo, id_empresa)
    references nodo (id_nodo, id_empresa),
  constraint fk_lect_disp foreign key (id_dispositivo, id_empresa)
    references dispositivo (id_dispositivo, id_empresa)
);

create index ix_lect_nodo_fecha on lectura (id_nodo, fecha_medicion);
create index ix_lect_disp       on lectura (id_dispositivo, id_empresa);
create index ix_lect_empresa    on lectura (id_empresa, fecha_medicion);
create index ix_lect_calib      on lectura (id_calibracion);

create table tipo_alerta (
  id_tipo_alerta  number generated always as identity primary key,
  codigo          varchar2(30)  not null,
  nombre          varchar2(120) not null,
  severidad       varchar2(12)  not null
                  constraint ck_tipoalerta_sev
                  check (severidad in ('INFO','ADVERTENCIA','CRITICA')),
  constraint uq_tipoalerta_codigo unique (codigo)
);

create table alerta_nodo (
  id_alerta             number generated always as identity primary key,
  id_empresa            number not null,
  id_nodo               number not null,
  id_tipo_alerta        number not null
                        constraint fk_alerta_tipo references tipo_alerta (id_tipo_alerta),
  id_lectura            number
                        constraint fk_alerta_lectura references lectura (id_lectura),
  estado                varchar2(12) default 'ABIERTA' not null
                        constraint ck_alerta_estado
                        check (estado in ('ABIERTA','RECONOCIDA','RESUELTA')),
  ocurrencias           number default 1 not null,
  detalle               varchar2(1000),
  fecha_deteccion       timestamp default systimestamp not null,
  fecha_ultima          timestamp default systimestamp not null,
  id_usuario_atencion   number
                        constraint fk_alerta_usuario references usuario (id_usuario),
  fecha_resolucion      timestamp,
  observacion           varchar2(250),
  constraint ck_alerta_ocurr check (ocurrencias >= 1),
  constraint ck_alerta_atencion check (estado = 'ABIERTA' or id_usuario_atencion is not null),
  constraint ck_alerta_resol check (estado <> 'RESUELTA' or fecha_resolucion is not null),
  constraint fk_alerta_nodo foreign key (id_nodo, id_empresa)
    references nodo (id_nodo, id_empresa)
);

create unique index ux_alerta_abierta on alerta_nodo
  (case when estado <> 'RESUELTA' then id_nodo end,
   case when estado <> 'RESUELTA' then id_tipo_alerta end);
create index ix_alerta_nodo    on alerta_nodo (id_nodo, id_empresa);
create index ix_alerta_empresa on alerta_nodo (id_empresa, fecha_deteccion);
create index ix_alerta_tipo    on alerta_nodo (id_tipo_alerta);
create index ix_alerta_lectura on alerta_nodo (id_lectura);
create index ix_alerta_usuario on alerta_nodo (id_usuario_atencion);

-- ---------------------------------------------------------------------
-- 9. Tarifas por cargos
-- ---------------------------------------------------------------------

create table tipo_cargo (
  id_tipo_cargo  number generated always as identity primary key,
  codigo         varchar2(30)  not null,
  nombre         varchar2(120) not null,
  unidad         varchar2(10)  not null
                 constraint ck_tipocargo_unidad check (unidad in ('GS_MES','GS_M3','GS_UNICO')),
  sujeto_tasa    varchar2(1) not null
                 constraint ck_tipocargo_sujeto check (sujeto_tasa in ('S','N')),
  estado         varchar2(10) default 'ACTIVO' not null
                 constraint ck_tipocargo_estado check (estado in ('ACTIVO','INACTIVO')),
  constraint uq_tipocargo_codigo unique (codigo)
);

create table tarifa (
  id_tarifa              number generated always as identity primary key,
  id_empresa             number not null
                         constraint fk_tarifa_empresa references empresa (id_empresa),
  id_usuario             number not null
                         constraint fk_tarifa_usuario references usuario (id_usuario),
  consumo_presunto_m3    number(8,2) default 15 not null,
  consumo_base_m3        number(8,2) not null,
  estado                 varchar2(20) default 'PENDIENTE_APROBACION' not null
                         constraint ck_tarifa_estado
                         check (estado in ('PENDIENTE_APROBACION','VIGENTE','REEMPLAZADA')),
  resolucion_erssan      varchar2(100),
  fecha_aprobacion       date,
  fecha_vigencia_desde   date not null,
  fecha_vigencia_hasta   date,
  observacion            varchar2(250),
  fecha_creacion         date default sysdate not null,
  constraint ck_tarifa_presunto check (consumo_presunto_m3 > 0),
  constraint ck_tarifa_base check (consumo_base_m3 >= 0),
  constraint ck_tarifa_fechas check (fecha_vigencia_hasta is null or fecha_vigencia_hasta >= fecha_vigencia_desde),
  constraint ck_tarifa_aprob check (estado <> 'VIGENTE'
    or (resolucion_erssan is not null and fecha_aprobacion is not null)),
  constraint uq_tarifa_id_empresa unique (id_tarifa, id_empresa)
);

create unique index ux_tarifa_vigente on tarifa
  (case when estado = 'VIGENTE' then id_empresa end);
create index ix_tarifa_empresa on tarifa (id_empresa, fecha_vigencia_desde);
create index ix_tarifa_usuario on tarifa (id_usuario);

create table tarifa_cargo (
  id_tarifa      number not null,
  id_tipo_cargo  number not null
                 constraint fk_tarcargo_tipo references tipo_cargo (id_tipo_cargo),
  id_empresa     number not null,
  valor_gs       number(12,2) not null,
  constraint pk_tarifa_cargo primary key (id_tarifa, id_tipo_cargo),
  constraint ck_tarcargo_valor check (valor_gs > 0),
  constraint fk_tarcargo_tarifa foreign key (id_tarifa, id_empresa)
    references tarifa (id_tarifa, id_empresa)
);

create index ix_tarcargo_tipo    on tarifa_cargo (id_tipo_cargo);
create index ix_tarcargo_empresa on tarifa_cargo (id_empresa);

-- ---------------------------------------------------------------------
-- 10. Comprobantes, pagos y conciliacion
-- ---------------------------------------------------------------------

create table comprobante (
  id_comprobante         number generated always as identity primary key,
  id_empresa             number not null,
  id_conexion            number not null,
  id_persona             number not null,
  id_tarifa              number not null,
  id_usuario             number not null
                         constraint fk_comp_usuario references usuario (id_usuario),
  numero                 varchar2(30) not null,
  tipo                   varchar2(10) default 'MENSUAL' not null
                         constraint ck_comp_tipo check (tipo in ('MENSUAL','CONEXION')),
  periodo                date not null,
  consumo_m3             number(12,3) not null,
  consumo_presunto       varchar2(1) default 'N' not null
                         constraint ck_comp_presunto check (consumo_presunto in ('S','N')),
  monto_total_gs         number(14,0) not null,
  tasa_retributiva_pct   number(5,2) default 0 not null,
  tasa_retributiva_gs    number(14,0) default 0 not null,
  estado                 varchar2(10) default 'EMITIDO' not null
                         constraint ck_comp_estado
                         check (estado in ('EMITIDO','PAGADO','VENCIDO','ANULADO')),
  fecha_emision          timestamp not null,
  fecha_vencimiento      date not null,
  motivo_anulacion       varchar2(250),
  id_usuario_anulacion   number
                         constraint fk_comp_usuanul references usuario (id_usuario),
  fecha_anulacion        timestamp,
  fecha_creacion         date default sysdate not null,
  constraint ck_comp_periodo check (periodo = trunc(periodo, 'MM')),
  constraint ck_comp_venc check (
    (tipo = 'MENSUAL'  and fecha_vencimiento >= add_months(periodo, 1))
    or (tipo = 'CONEXION' and fecha_vencimiento >= trunc(fecha_emision))),
  constraint ck_comp_consumo check (consumo_m3 >= 0),
  constraint ck_comp_monto check (monto_total_gs >= 0),
  constraint ck_comp_tasa check (
    tasa_retributiva_pct >= 0 and tasa_retributiva_pct <= 2
    and tasa_retributiva_gs >= 0 and tasa_retributiva_gs <= monto_total_gs
    and (tasa_retributiva_pct > 0 or tasa_retributiva_gs = 0)),
  constraint ck_comp_anul check (estado <> 'ANULADO'
    or (motivo_anulacion is not null and id_usuario_anulacion is not null
        and fecha_anulacion is not null)),
  constraint uq_comp_numero unique (id_empresa, numero),
  constraint uq_comp_id_empresa unique (id_comprobante, id_empresa),
  constraint uq_comp_id_conexion unique (id_comprobante, id_conexion),
  constraint fk_comp_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa),
  constraint fk_comp_persona foreign key (id_persona, id_empresa)
    references persona (id_persona, id_empresa),
  constraint fk_comp_tarifa foreign key (id_tarifa, id_empresa)
    references tarifa (id_tarifa, id_empresa)
);

create unique index ux_comp_periodo on comprobante
  (case when estado <> 'ANULADO' and tipo = 'MENSUAL' then id_conexion end,
   case when estado <> 'ANULADO' and tipo = 'MENSUAL' then periodo end);
create unique index ux_comp_conexion on comprobante
  (case when estado <> 'ANULADO' and tipo = 'CONEXION' then id_conexion end);
create index ix_comp_empresa_periodo on comprobante (id_empresa, periodo);
create index ix_comp_conexion on comprobante (id_conexion, id_empresa);
create index ix_comp_persona  on comprobante (id_persona, id_empresa);
create index ix_comp_tarifa   on comprobante (id_tarifa, id_empresa);
create index ix_comp_venc     on comprobante (estado, fecha_vencimiento);
create index ix_comp_usuario  on comprobante (id_usuario);
create index ix_comp_usuanul  on comprobante (id_usuario_anulacion);

create table detalle_comprobante (
  id_detalle           number generated always as identity primary key,
  id_empresa           number not null,
  id_comprobante       number not null,
  concepto             varchar2(30)  not null,
  descripcion          varchar2(150) not null,
  cantidad             number(14,3)  not null,
  precio_unitario_gs   number(12,2)  not null,
  subtotal_gs          number(14,0)  not null,
  constraint ck_det_cantidad check (cantidad >= 0),
  constraint ck_det_precio check (precio_unitario_gs >= 0),
  constraint ck_det_subtotal check (subtotal_gs = round(cantidad * precio_unitario_gs, 0)),
  constraint fk_det_comp foreign key (id_comprobante, id_empresa)
    references comprobante (id_comprobante, id_empresa)
);

create index ix_det_comp on detalle_comprobante (id_comprobante, id_empresa);

create table pago (
  id_pago               number generated always as identity primary key,
  id_empresa            number not null,
  id_conexion           number not null,
  id_usuario            number not null
                        constraint fk_pago_usuario references usuario (id_usuario),
  monto_gs              number(14,0) not null,
  medio_pago            varchar2(10) not null
                        constraint ck_pago_medio check (medio_pago in ('EFECTIVO','PASARELA')),
  referencia_externa    varchar2(100),
  estado                varchar2(10) default 'PENDIENTE' not null
                        constraint ck_pago_estado
                        check (estado in ('PENDIENTE','CONFIRMADO','RECHAZADO','ANULADO')),
  fecha_pago            timestamp default systimestamp not null,
  fecha_confirmacion    timestamp,
  motivo_anulacion      varchar2(250),
  id_usuario_anulacion  number
                        constraint fk_pago_usuanul references usuario (id_usuario),
  fecha_anulacion       timestamp,
  observacion           varchar2(250),
  constraint ck_pago_monto check (monto_gs > 0),
  constraint ck_pago_ref_oblig check (referencia_externa is not null),
  constraint ck_pago_conf check (estado <> 'CONFIRMADO' or fecha_confirmacion is not null),
  constraint ck_pago_anul check (estado <> 'ANULADO'
    or (motivo_anulacion is not null and id_usuario_anulacion is not null
        and fecha_anulacion is not null)),
  constraint uq_pago_id_conexion unique (id_pago, id_conexion),
  constraint fk_pago_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa)
);

create unique index ux_pago_referencia on pago
  (case when referencia_externa is not null then id_empresa end,
   case when referencia_externa is not null then referencia_externa end);
create index ix_pago_conexion on pago (id_conexion, id_empresa);
create index ix_pago_empresa  on pago (id_empresa, fecha_pago);
create index ix_pago_usuario  on pago (id_usuario);
create index ix_pago_usuanul  on pago (id_usuario_anulacion);

create table pago_conciliacion (
  id_conciliacion        number generated always as identity primary key,
  id_empresa             number not null
                         constraint fk_pagconc_empresa references empresa (id_empresa),
  referencia_externa     varchar2(100) not null,
  monto_gs               number(14,0) not null,
  motivo                 varchar2(25) not null
                         constraint ck_pagconc_motivo
                         check (motivo in ('COMPROBANTE_INEXISTENTE','COMPROBANTE_ANULADO','PAGO_NO_INICIADO')),
  estado                 varchar2(12) default 'PENDIENTE' not null
                         constraint ck_pagconc_estado
                         check (estado in ('PENDIENTE','CONCILIADO','DEVUELTO','DESCARTADO')),
  detalle                varchar2(1000),
  fecha_recepcion        timestamp default systimestamp not null,
  id_usuario_resolucion  number
                         constraint fk_pagconc_usuario references usuario (id_usuario),
  fecha_resolucion       timestamp,
  observacion            varchar2(250),
  id_pago                number
                         constraint fk_pagconc_pago references pago (id_pago),
  constraint ck_pagconc_monto check (monto_gs > 0),
  constraint ck_pagconc_resol check (estado = 'PENDIENTE'
    or (id_usuario_resolucion is not null and fecha_resolucion is not null and observacion is not null)),
  constraint ck_pagconc_pago check (estado <> 'CONCILIADO' or id_pago is not null),
  constraint uq_pagconc_ref unique (id_empresa, referencia_externa)
);

create index ix_pagconc_estado  on pago_conciliacion (id_empresa, estado);
create index ix_pagconc_usuario on pago_conciliacion (id_usuario_resolucion);
create index ix_pagconc_pago    on pago_conciliacion (id_pago);

create table pago_aplicacion (
  id_aplicacion         number generated always as identity primary key,
  id_empresa            number not null,
  id_conexion           number not null,
  id_pago               number not null,
  id_comprobante        number not null,
  monto_aplicado_gs     number(14,0) not null,
  monto_tasa_gs         number(14,0) default 0 not null,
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
  constraint ck_pagoaplic_tasa check (monto_tasa_gs >= 0 and monto_tasa_gs <= monto_aplicado_gs),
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

-- ---------------------------------------------------------------------
-- 11. Mora, corte y reactivacion
-- ---------------------------------------------------------------------

create table evento_servicio (
  id_evento             number generated always as identity primary key,
  id_empresa            number not null,
  id_conexion           number not null,
  id_comprobante        number not null,
  id_nodo               number,
  id_usuario            number not null
                        constraint fk_evsrv_usuario references usuario (id_usuario),
  tipo                  varchar2(15) not null
                        constraint ck_evsrv_tipo
                        check (tipo in ('MORA','AVISO_CORTE','CORTE','REACTIVACION')),
  estado                varchar2(10) default 'PENDIENTE' not null
                        constraint ck_evsrv_estado
                        check (estado in ('PENDIENTE','EJECUTADO','FALLIDO','ANULADO')),
  medio                 varchar2(10) default 'AUTOMATICO' not null
                        constraint ck_evsrv_medio check (medio in ('AUTOMATICO','MANUAL')),
  dias_mora             number(5) default 0 not null,
  intentos              number(3) default 0 not null,
  fecha_evento          timestamp default systimestamp not null,
  fecha_programada      timestamp,
  fecha_ejecucion       timestamp,
  motivo_anulacion      varchar2(250),
  id_usuario_anulacion  number
                        constraint fk_evsrv_usuanul references usuario (id_usuario),
  fecha_anulacion       timestamp,
  detalle               varchar2(250),
  fecha_notif_erssan    date,
  constancia_erssan     varchar2(100),
  fecha_solicitud       timestamp,
  constraint ck_evsrv_dias check (dias_mora >= 0),
  constraint ck_evsrv_intentos check (intentos >= 0),
  constraint ck_evsrv_prog check (tipo <> 'CORTE' or fecha_programada is not null),
  constraint ck_evsrv_ejec check (estado <> 'EJECUTADO' or fecha_ejecucion is not null),
  constraint ck_evsrv_anul check (estado <> 'ANULADO'
    or (motivo_anulacion is not null and id_usuario_anulacion is not null
        and fecha_anulacion is not null)),
  constraint ck_evsrv_anul_tipo check (estado <> 'ANULADO' or tipo = 'CORTE'),
  constraint ck_evsrv_nodo_tipo check (id_nodo is null or tipo in ('CORTE','REACTIVACION')),
  constraint ck_evsrv_nodo_medio check (id_nodo is null or medio = 'AUTOMATICO'),
  constraint ck_evsrv_nodo_oblig check (id_nodo is not null
    or not (tipo in ('CORTE','REACTIVACION') and estado = 'EJECUTADO' and medio = 'AUTOMATICO')),
  constraint ck_evsrv_erssan check (
    (fecha_notif_erssan is null and constancia_erssan is null)
    or (fecha_notif_erssan is not null and constancia_erssan is not null
        and tipo = 'CORTE' and estado = 'EJECUTADO'
        and fecha_notif_erssan >= trunc(fecha_ejecucion))),
  constraint ck_evsrv_solicitud check (
    fecha_solicitud is null
    or (tipo = 'REACTIVACION' and (fecha_ejecucion is null or fecha_solicitud <= fecha_ejecucion))),
  constraint uq_evsrv_evento_nodo unique (id_evento, id_nodo),
  constraint fk_evsrv_conexion foreign key (id_conexion, id_empresa)
    references conexion (id_conexion, id_empresa),
  constraint fk_evsrv_comp foreign key (id_comprobante, id_conexion)
    references comprobante (id_comprobante, id_conexion),
  constraint fk_evsrv_nodo foreign key (id_nodo, id_conexion)
    references nodo (id_nodo, id_conexion)
);

create unique index ux_evsrv_unico on evento_servicio
  (case when tipo in ('MORA','AVISO_CORTE') then id_comprobante end,
   case when tipo in ('MORA','AVISO_CORTE') then tipo end);
create unique index ux_evsrv_pendiente on evento_servicio
  (case when estado = 'PENDIENTE' then id_conexion end,
   case when estado = 'PENDIENTE' then tipo end);
create index ix_evsrv_conexion on evento_servicio (id_conexion, id_empresa);
create index ix_evsrv_comp     on evento_servicio (id_comprobante, id_conexion);
create index ix_evsrv_empresa  on evento_servicio (id_empresa, fecha_evento);
create index ix_evsrv_pend     on evento_servicio (estado, fecha_programada);
create index ix_evsrv_usuario  on evento_servicio (id_usuario);
create index ix_evsrv_usuanul  on evento_servicio (id_usuario_anulacion);
create index ix_evsrv_nodo     on evento_servicio (id_nodo, id_conexion);

-- ---------------------------------------------------------------------
-- 12. Parametros por prestadora
-- ---------------------------------------------------------------------

create table parametro (
  id_parametro   number generated always as identity primary key,
  codigo         varchar2(40)  not null,
  nombre         varchar2(120) not null,
  descripcion    varchar2(250),
  unidad         varchar2(15)  not null
                 constraint ck_parametro_unidad check (unidad in ('DIAS','PORCENTAJE','GUARANIES','CUOTAS','MINUTOS','HORAS')),
  valor_defecto  number(12,2) not null,
  valor_minimo   number(12,2) not null,
  valor_maximo   number(12,2) not null,
  constraint uq_parametro_codigo unique (codigo),
  constraint ck_parametro_rango check (valor_minimo <= valor_defecto and valor_defecto <= valor_maximo)
);

create table parametro_empresa (
  id_empresa          number not null
                      constraint fk_parem_empresa references empresa (id_empresa),
  id_parametro        number not null
                      constraint fk_parem_parametro references parametro (id_parametro),
  valor               number(12,2) not null,
  id_usuario          number not null
                      constraint fk_parem_usuario references usuario (id_usuario),
  fecha_modificacion  timestamp default systimestamp not null,
  constraint pk_parametro_empresa primary key (id_empresa, id_parametro)
);

create index ix_parem_parametro on parametro_empresa (id_parametro);
create index ix_parem_usuario   on parametro_empresa (id_usuario);

-- ---------------------------------------------------------------------
-- 13. Notificaciones
-- ---------------------------------------------------------------------

create table tipo_notificacion (
  id_tipo_notificacion  number generated always as identity primary key,
  codigo                varchar2(30)  not null,
  nombre                varchar2(120) not null,
  estado                varchar2(10) default 'ACTIVO' not null
                        constraint ck_tiponotif_estado check (estado in ('ACTIVO','INACTIVO')),
  constraint uq_tiponotif_codigo unique (codigo)
);

create table plantilla_notificacion (
  id_plantilla          number generated always as identity primary key,
  id_empresa            number not null
                        constraint fk_plant_empresa references empresa (id_empresa),
  id_tipo_notificacion  number not null
                        constraint fk_plant_tipo references tipo_notificacion (id_tipo_notificacion),
  canal                 varchar2(10) not null
                        constraint ck_plant_canal check (canal in ('CORREO','WHATSAPP')),
  asunto                varchar2(150),
  cuerpo                varchar2(2000) not null,
  estado                varchar2(10) default 'ACTIVA' not null
                        constraint ck_plant_estado check (estado in ('ACTIVA','INACTIVA')),
  fecha_modificacion    date default sysdate not null,
  constraint ck_plant_asunto check (canal <> 'CORREO' or asunto is not null),
  constraint uq_plantilla unique (id_empresa, id_tipo_notificacion, canal)
);

create index ix_plant_tipo on plantilla_notificacion (id_tipo_notificacion);

create table notificacion (
  id_notificacion       number generated always as identity primary key,
  id_empresa            number not null,
  id_persona            number not null,
  id_tipo_notificacion  number not null
                        constraint fk_notif_tipo references tipo_notificacion (id_tipo_notificacion),
  id_usuario            number not null
                        constraint fk_notif_usuario references usuario (id_usuario),
  entidad_origen        varchar2(20) not null
                        constraint ck_notif_entidad
                        check (entidad_origen in ('COMPROBANTE','PAGO','EVENTO_SERVICIO','USUARIO')),
  id_origen             number not null,
  fecha_creacion        timestamp default systimestamp not null,
  constraint uq_notif_id_empresa unique (id_notificacion, id_empresa),
  constraint fk_notif_persona foreign key (id_persona, id_empresa)
    references persona (id_persona, id_empresa)
);

create index ix_notif_empresa on notificacion (id_empresa, fecha_creacion);
create index ix_notif_persona on notificacion (id_persona, id_empresa);
create index ix_notif_tipo    on notificacion (id_tipo_notificacion);
create index ix_notif_origen  on notificacion (entidad_origen, id_origen);
create index ix_notif_usuario on notificacion (id_usuario);

create table notificacion_envio (
  id_envio         number generated always as identity primary key,
  id_empresa       number not null,
  id_notificacion  number not null,
  canal            varchar2(10) not null
                   constraint ck_envio_canal check (canal in ('CORREO','WHATSAPP')),
  destino          varchar2(150),
  mensaje          varchar2(2000) not null,
  estado           varchar2(10) default 'PENDIENTE' not null
                   constraint ck_envio_estado
                   check (estado in ('PENDIENTE','ENVIADO','ENTREGADO','FALLIDO','OMITIDO')),
  intentos         number(3) default 0 not null,
  id_proveedor     varchar2(100),
  error            varchar2(250),
  fecha_creacion   timestamp default systimestamp not null,
  fecha_envio      timestamp,
  fecha_entrega    timestamp,
  constraint ck_envio_intentos check (intentos >= 0),
  constraint ck_envio_destino check (estado = 'OMITIDO' or destino is not null),
  constraint ck_envio_enviado check (estado not in ('ENVIADO','ENTREGADO') or fecha_envio is not null),
  constraint ck_envio_entrega check (estado <> 'ENTREGADO' or fecha_entrega is not null),
  constraint ck_envio_error check (estado <> 'FALLIDO' or error is not null),
  constraint uq_envio_canal unique (id_notificacion, canal),
  constraint fk_envio_notif foreign key (id_notificacion, id_empresa)
    references notificacion (id_notificacion, id_empresa)
);

create index ix_envio_notif   on notificacion_envio (id_notificacion, id_empresa);
create index ix_envio_empresa on notificacion_envio (id_empresa, fecha_creacion);
create index ix_envio_estado  on notificacion_envio (estado, fecha_creacion);

-- ---------------------------------------------------------------------
-- 14. Egresos de la prestadora
-- ---------------------------------------------------------------------

create table categoria_egreso (
  id_categoria_egreso  number generated always as identity primary key,
  codigo               varchar2(30)  not null,
  nombre               varchar2(120) not null,
  estado               varchar2(10) default 'ACTIVA' not null
                       constraint ck_categeg_estado check (estado in ('ACTIVA','INACTIVA')),
  constraint uq_categeg_codigo unique (codigo)
);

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

-- ---------------------------------------------------------------------
-- 15. Tasa retributiva del ERSSAN (art. 22 de la Ley 1614; art. 30 del Decreto 18880)
-- ---------------------------------------------------------------------

create table tasa_retributiva (
  id_tasa               number generated always as identity primary key,
  id_regimen            number not null
                        constraint fk_tasaret_regimen references regimen_prestacion (id_regimen),
  id_tipo_prestadora    number not null
                        constraint fk_tasaret_tipo references tipo_prestadora (id_tipo_prestadora),
  conexiones_umbral     number(8) default 0 not null,
  porcentaje            number(5,2) not null,
  resolucion_erssan     varchar2(100) not null,
  estado                varchar2(12) default 'VIGENTE' not null
                        constraint ck_tasaret_estado check (estado in ('VIGENTE','REEMPLAZADA')),
  fecha_vigencia_desde  date not null,
  fecha_vigencia_hasta  date,
  id_usuario            number not null
                        constraint fk_tasaret_usuario references usuario (id_usuario),
  observacion           varchar2(250),
  fecha_creacion        date default sysdate not null,
  constraint ck_tasaret_umbral check (conexiones_umbral >= 0),
  constraint ck_tasaret_porcentaje check (porcentaje >= 0 and porcentaje <= 2),
  constraint ck_tasaret_fechas check (fecha_vigencia_hasta is null
    or fecha_vigencia_hasta >= fecha_vigencia_desde),
  constraint ck_tasaret_reemp check (estado <> 'REEMPLAZADA' or fecha_vigencia_hasta is not null)
);

create unique index ux_tasaret_vigente on tasa_retributiva
  (case when estado = 'VIGENTE' then id_regimen end,
   case when estado = 'VIGENTE' then id_tipo_prestadora end,
   case when estado = 'VIGENTE' then conexiones_umbral end);
create index ix_tasaret_regimen on tasa_retributiva (id_regimen);
create index ix_tasaret_tipo    on tasa_retributiva (id_tipo_prestadora);
create index ix_tasaret_usuario on tasa_retributiva (id_usuario);

-- ---------------------------------------------------------------------
-- 16. Ordenes de cierre y apertura enviadas a los nodos
-- ---------------------------------------------------------------------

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

-- ---------------------------------------------------------------------
-- 17. Planes de pago, intimaciones, feriados y pago online
-- ---------------------------------------------------------------------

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

create table feriado (
  fecha           date not null
                  constraint pk_feriado primary key,
  descripcion     varchar2(100) not null,
  fuente          varchar2(200) not null,
  confirmado      varchar2(1) default 'S' not null
                  constraint ck_feriado_conf check (confirmado in ('S','N')),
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
                         constraint ck_intim_plazo_tipo check (plazo_tipo = 'HABILES'),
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
  url_retorno            varchar2(255),
  url_cancelacion        varchar2(255),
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
  tipo_medio             varchar2(20),
  origen_tarjeta         varchar2(1),
  indice_riesgo          number(1),
  tipo_reversa           varchar2(12),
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
  constraint ck_pedpago_origen check (origen_tarjeta is null or origen_tarjeta in ('L','I')),
  constraint ck_pedpago_riesgo check (indice_riesgo is null or indice_riesgo between 0 and 9),
  constraint ck_pedpago_reversa check (
    tipo_reversa is null or (estado = 'REVERTIDO' and tipo_reversa in ('ROLLBACK','ANULACION','CONTRACARGO'))),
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

create or replace view v_notificacion_resumen as
select n.id_notificacion, n.id_empresa, n.id_persona, n.id_tipo_notificacion,
       n.entidad_origen, n.id_origen, n.fecha_creacion,
       count(e.id_envio) as canales,
       count(case when e.estado in ('ENVIADO','ENTREGADO') then 1 end) as enviados,
       count(case when e.estado = 'ENTREGADO'
                    or (e.canal = 'CORREO' and e.estado = 'ENVIADO') then 1 end) as confirmados,
       count(case when e.estado = 'FALLIDO' then 1 end) as fallidos,
       count(case when e.estado = 'OMITIDO' then 1 end) as omitidos,
       case when count(case when e.estado = 'ENTREGADO'
                              or (e.canal = 'CORREO' and e.estado = 'ENVIADO') then 1 end) > 0
            then 'S' else 'N' end as recibida
  from notificacion n
  left join notificacion_envio e on e.id_notificacion = n.id_notificacion
 group by n.id_notificacion, n.id_empresa, n.id_persona, n.id_tipo_notificacion,
          n.entidad_origen, n.id_origen, n.fecha_creacion;


create or replace view v_nodo_seguimiento as
select n.id_nodo,
       n.id_empresa,
       n.id_conexion,
       n.codigo,
       n.estado as estado_nodo,
       l.fecha_medicion as ultima_medicion,
       l.fecha_recepcion as ultima_recepcion,
       round((cast(systimestamp as date) - cast(l.fecha_recepcion as date)) * 1440) as minutos_sin_datos,
       l.litros_acumulados,
       l.estado_valvula,
       l.rssi_dbm,
       l.snr_db,
       l.bateria_mv,
       l.version_firmware,
       (select count(*) from alerta_nodo a
         where a.id_nodo = n.id_nodo and a.estado <> 'RESUELTA') as alertas_abiertas,
       o.tipo as ultima_orden_tipo,
       o.estado as ultima_orden_estado,
       o.fecha_creacion as ultima_orden_fecha
  from nodo n
  left join (select x.*, row_number() over (partition by x.id_nodo
                                            order by x.fecha_recepcion desc, x.id_lectura desc) as rn
               from lectura x) l
         on l.id_nodo = n.id_nodo and l.rn = 1
  left join (select y.*, row_number() over (partition by y.id_nodo
                                            order by y.contador_orden desc) as rn
               from orden_nodo y) o
         on o.id_nodo = n.id_nodo and o.rn = 1;

create or replace view v_auditoria as
select a.id_auditoria,
       a.id_empresa,
       a.fecha_hora,
       a.id_usuario,
       u.nombre_usuario as usuario,
       a.accion,
       a.entidad,
       a.id_registro,
       a.detalle as columna,
       a.valor_anterior,
       a.valor_nuevo,
       a.motivo,
       a.ip
  from auditoria_aplicativo a
  join usuario u on u.id_usuario = a.id_usuario;

prompt 01_esquema.sql terminado
