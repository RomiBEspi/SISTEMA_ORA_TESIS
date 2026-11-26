-- =====================================================================
-- AGUATERA - Paso 18B_1: vistas para las primeras pantallas de la aplicacion APEX
--   V_APP_COMPROBANTE  comprobantes de la prestadora con titular, domicilio, saldo y dias de atraso
--   V_APP_MOROSO       una fila por conexion con deuda: meses adeudados, deuda total y deuda vencida
-- Cada pantalla filtra con "id_empresa = :G_ID_EMPRESA" (la prestadora del usuario que ingreso).
-- Ejecutar como AGUATERA. Solo lectura: no modifica datos.
-- =====================================================================
set serveroutput on size unlimited
set define off

create or replace view v_app_comprobante as
select c.id_empresa,
       c.id_comprobante,
       c.numero,
       c.tipo,
       c.periodo,
       cx.id_conexion,
       cx.codigo                                  as codigo_conexion,
       p.nombre || ' ' || p.apellido              as titular,
       cx.calle,
       cx.nro_casa,
       c.monto_total_gs,
       fn_saldo_comprobante(c.id_comprobante)     as saldo_gs,
       c.estado,
       c.fecha_emision,
       c.fecha_vencimiento,
       case when c.estado in ('EMITIDO', 'VENCIDO') and c.fecha_vencimiento < trunc(sysdate)
            then trunc(sysdate) - c.fecha_vencimiento else 0 end as dias_atraso
  from comprobante c
  join conexion cx on cx.id_conexion = c.id_conexion
  join persona p   on p.id_persona = c.id_persona;

create or replace view v_app_moroso as
select cx.id_empresa,
       cx.id_conexion,
       cx.codigo                                  as codigo_conexion,
       p.nombre || ' ' || p.apellido              as titular,
       cx.calle,
       cx.nro_casa,
       cx.manzana,
       cx.lote,
       cx.estado_servicio,
       d.meses_adeudados,
       d.deuda_gs,
       pkg_mora.deuda_vencida_gs(cx.id_conexion)  as deuda_vencida_gs,
       d.mora_desde
  from conexion cx
  join persona p on p.id_persona = cx.id_persona
  join (select id_conexion,
               count(*)                  as meses_adeudados,
               sum(fn_saldo_comprobante(id_comprobante)) as deuda_gs,
               min(case when estado = 'VENCIDO' then fecha_vencimiento end) as mora_desde
          from comprobante
         where estado in ('EMITIDO', 'VENCIDO')
         group by id_conexion) d on d.id_conexion = cx.id_conexion
 where d.deuda_gs > 0;

comment on table v_app_comprobante is 'Aplicacion: comprobantes de la prestadora con titular, domicilio, saldo y dias de atraso';
comment on table v_app_moroso is 'Aplicacion: conexiones con deuda (meses adeudados, deuda total y vencida)';

prompt === Verificacion ===
select count(*) as vistas_validas from user_objects
 where object_name in ('V_APP_COMPROBANTE', 'V_APP_MOROSO') and status = 'VALID';

select count(*) as comprobantes, sum(case when estado = 'PAGADO' then 1 else 0 end) as pagados,
       sum(case when estado = 'VENCIDO' then 1 else 0 end) as vencidos,
       sum(case when estado = 'EMITIDO' then 1 else 0 end) as emitidos,
       sum(saldo_gs) as saldo_total_gs
  from v_app_comprobante where id_empresa = 1;

select count(*) as morosos, sum(deuda_gs) as deuda_gs, sum(meses_adeudados) as meses,
       sum(case when meses_adeudados > 3 then 1 else 0 end) as con_mas_de_3_meses,
       sum(case when estado_servicio = 'EN_MORA' then 1 else 0 end) as en_mora
  from v_app_moroso where id_empresa = 1;

-- Falla a proposito: otra prestadora no debe ver nada (aislamiento por prestadora)
select count(*) as filas_de_otra_prestadora from v_app_moroso where id_empresa = -1;
