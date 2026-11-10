-- =====================================================================
-- AGUATERA - Paso 11H: tarifa, tasa retributiva y limites legales
-- Consumo base de la tarifa (15 m3 para permisionarios); tasa retributiva por tramos de
-- conexiones (art. 22 de la Ley 1614 y art. 30 del Decreto 18880); limites de plazos segun la ley.
-- Orden: 11H_1 (limites y columnas), 11H_2 (tabla de tasa), 11H_3 (funcion y triggers),
--        11H_4 (pruebas y limpieza), 11H_5 (carga de la tasa del 2 % para mas de 200 conexiones).
-- RF propuestos: RF-41 (consumo base), RF-42 (tasa retributiva), RF-43 (tasa discriminada en el comprobante).
-- Ejecutar conectado como AGUATERA por el servicio _tp.
-- Este script ya se ejecuto sobre la base real; queda como registro y como
-- prueba de regresion. Los archivos 01 a 05 ya incluyen estos cambios.
-- =====================================================================

set sqlblanklines on
set define off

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

insert into permiso (codigo, nombre, descripcion) values ('TASA_RETRIBUTIVA_GESTIONAR', 'Gestionar la tasa retributiva', 'Carga la tasa del ERSSAN por regimen, tipo de prestadora y tamano (art. 22 de la Ley 1614 y art. 30 del Decreto 18880)');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
from rol r join permiso p
  on (r.nombre, p.codigo) in (('ADMIN_PLATAFORMA', 'TASA_RETRIBUTIVA_GESTIONAR'));
commit;
