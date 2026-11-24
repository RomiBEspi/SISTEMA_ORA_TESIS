-- 13H-1: vistas de reportes (solo lectura, sin tablas nuevas).
--   V_MES_EMPRESA        calendario mensual de cada prestadora, desde su primer movimiento hasta el mes actual
--   V_ERSSAN_ANEXO_XVI   informacion comercial mensual (Reglamento de Calidad, Anexo XVI, datos comerciales)
--   V_ERSSAN_ANEXO_XVII  informacion administrativa y financiera mensual (Anexo XVII)
--   V_TASA_RETRIBUTIVA   declaracion jurada: tasa facturada, cobrada, depositada y saldo por depositar
-- Criterios (documentados para la tesis):
--   * El mes de un comprobante es el de su fecha de emision; el de un cobro, el de su fecha de pago.
--   * Las columnas NULL corresponden a datos que el sistema no registra (planta, quimicos, personal, inversion).
--   * La tasa va incluida en el total del comprobante: ventas de agua = total - tasa.

create or replace view v_mes_empresa as
select o.id_empresa, add_months(o.primer_mes, n.n) as mes
  from (select id_empresa, trunc(min(fecha), 'MM') as primer_mes
          from (select id_empresa, cast(fecha_emision as date) as fecha from comprobante
                union all select id_empresa, cast(fecha_pago as date) from pago
                union all select id_empresa, fecha_comprobante from egreso)
         group by id_empresa) o
  join (select level - 1 as n from dual connect by level <= 240) n
    on add_months(o.primer_mes, n.n) <= trunc(sysdate, 'MM');

create or replace view v_erssan_anexo_xvi as
with facturacion as (
  select id_empresa, trunc(cast(fecha_emision as date), 'MM') as mes,
         count(case when consumo_presunto = 'N' and consumo_m3 > 0  then 1 end) as con_micromedicion,
         count(case when consumo_presunto = 'S'                     then 1 end) as sin_micromedicion,
         count(case when consumo_presunto = 'N' and consumo_m3 = 0  then 1 end) as con_medidor_trancado,
         nvl(sum(consumo_m3), 0)                                                  as volumen_facturado_m3,
         nvl(sum(case when consumo_presunto = 'N' then consumo_m3 end), 0)        as volumen_micromedido_m3
    from comprobante
   where tipo = 'MENSUAL' and estado <> 'ANULADO'
   group by id_empresa, trunc(cast(fecha_emision as date), 'MM')
),
cortadas as (
  -- Conexiones cuyo ultimo evento ejecutado hasta fin de mes fue un corte y que no se facturaron ese mes
  select m.id_empresa, m.mes, count(*) as cantidad
    from v_mes_empresa m
    join conexion c on c.id_empresa = m.id_empresa
   where (select e.tipo from evento_servicio e
           where e.id_conexion = c.id_conexion and e.tipo in ('CORTE', 'REACTIVACION')
             and e.estado = 'EJECUTADO' and e.fecha_ejecucion < cast(add_months(m.mes, 1) as timestamp)
           order by e.fecha_ejecucion desc, e.id_evento desc
           fetch first 1 row only) = 'CORTE'
     and not exists (select 1 from comprobante k
                      where k.id_conexion = c.id_conexion and k.tipo = 'MENSUAL' and k.estado <> 'ANULADO'
                        and trunc(cast(k.fecha_emision as date), 'MM') = m.mes)
   group by m.id_empresa, m.mes
)
select m.id_empresa,
       extract(year from m.mes)  as anio,
       extract(month from m.mes) as mes,
       nvl(f.con_micromedicion, 0)    as conexiones_con_micromedicion,
       nvl(f.sin_micromedicion, 0)    as conexiones_directas_sin_micromedicion,
       nvl(f.con_medidor_trancado, 0) as conexiones_medidor_trancado,
       0                              as conexiones_medidor_enterrado,
       nvl(k.cantidad, 0)             as conexiones_cortadas,
       nvl(f.con_micromedicion, 0) + nvl(f.sin_micromedicion, 0) + nvl(f.con_medidor_trancado, 0)
         + nvl(k.cantidad, 0)         as total_conexiones,
       nvl(f.volumen_facturado_m3, 0)   as volumen_total_facturado_m3,
       nvl(f.volumen_micromedido_m3, 0) as volumen_total_micromedido_m3,
       cast(null as number) as conexiones_habilitadas_alcantarillado,
       cast(null as number) as conexiones_facturadas_alcantarillado
  from v_mes_empresa m
  left join facturacion f on f.id_empresa = m.id_empresa and f.mes = m.mes
  left join cortadas    k on k.id_empresa = m.id_empresa and k.mes = m.mes;

create or replace view v_erssan_anexo_xvii as
with facturacion as (
  select id_empresa, trunc(cast(fecha_emision as date), 'MM') as mes,
         sum(monto_total_gs) as facturado_gs,
         sum(case when tipo = 'MENSUAL'  then monto_total_gs - tasa_retributiva_gs else 0 end) as ventas_agua_gs,
         sum(case when tipo = 'CONEXION' then monto_total_gs - tasa_retributiva_gs else 0 end) as otros_ingresos_gs
    from comprobante
   where estado <> 'ANULADO'
   group by id_empresa, trunc(cast(fecha_emision as date), 'MM')
),
cobranza as (
  select id_empresa, trunc(cast(fecha_pago as date), 'MM') as mes, sum(monto_gs) as cobrado_gs
    from pago
   where estado = 'CONFIRMADO'
   group by id_empresa, trunc(cast(fecha_pago as date), 'MM')
),
gastos as (
  select g.id_empresa, trunc(g.fecha_comprobante, 'MM') as mes,
         sum(case when c.codigo = 'ENERGIA_ANDE'                      then g.monto_total_gs else 0 end) as energia_gs,
         sum(case when c.codigo in ('MANO_OBRA', 'INSUMOS_PLOMERIA')  then g.monto_total_gs else 0 end) as conservacion_gs,
         sum(case when c.codigo in ('INSUMOS_OFICINA', 'OTROS')       then g.monto_total_gs else 0 end) as generales_gs
    from egreso g
    join categoria_egreso c on c.id_categoria_egreso = g.id_categoria_egreso
   where g.estado in ('PENDIENTE', 'PAGADO')
   group by g.id_empresa, trunc(g.fecha_comprobante, 'MM')
)
select m.id_empresa,
       extract(year from m.mes)  as anio,
       extract(month from m.mes) as mes,
       cast(null as number) as numero_total_empleados,
       cast(null as number) as servicios_personales_administrativo_gs,
       cast(null as number) as costos_totales_comercializacion_gs,
       nvl(g.conservacion_gs, 0) + nvl(g.energia_gs, 0) + nvl(g.generales_gs, 0) as total_gastos_operaciones_gs,
       cast(null as number) as remuneraciones_ordinarias_gs,
       cast(null as number) as remuneraciones_extraordinarias_gs,
       cast(null as number) as cargas_sociales_gs,
       cast(null as number) as combustibles_lubricantes_gs,
       nvl(g.conservacion_gs, 0) as gastos_conservacion_reparacion_gs,
       cast(null as number) as depreciacion_gs,
       cast(null as number) as productos_quimicos_gs,
       nvl(g.energia_gs, 0)  as energia_electrica_gs,
       nvl(g.generales_gs, 0) as gastos_generales_gs,
       nvl(f.ventas_agua_gs, 0) + nvl(f.otros_ingresos_gs, 0) as total_ingresos_operaciones_gs,
       nvl(f.ventas_agua_gs, 0)    as ventas_de_agua_gs,
       0                           as tasa_alcantarillado_gs,
       nvl(f.otros_ingresos_gs, 0) as otros_ingresos_explotacion_gs,
       nvl(f.facturado_gs, 0)      as cuentas_facturadas_gs,
       nvl(b.cobrado_gs, 0)        as cuentas_cobradas_gs,
       -- Saldo a fin de mes: lo facturado hasta ese mes menos lo aplicado hasta ese mes
       (select nvl(sum(c.monto_total_gs), 0) from comprobante c
         where c.id_empresa = m.id_empresa and c.estado <> 'ANULADO'
           and c.fecha_emision < cast(add_months(m.mes, 1) as timestamp))
       - (select nvl(sum(a.monto_aplicado_gs), 0) from pago_aplicacion a
            join comprobante c on c.id_comprobante = a.id_comprobante
           where a.id_empresa = m.id_empresa and a.estado = 'VIGENTE' and c.estado <> 'ANULADO'
             and a.fecha_aplicacion < cast(add_months(m.mes, 1) as timestamp)) as cuentas_por_cobrar_acumuladas_gs,
       cast(null as number) as inversion_presupuestada_gs,
       cast(null as number) as inversion_realizada_gs
  from v_mes_empresa m
  left join facturacion f on f.id_empresa = m.id_empresa and f.mes = m.mes
  left join cobranza    b on b.id_empresa = m.id_empresa and b.mes = m.mes
  left join gastos      g on g.id_empresa = m.id_empresa and g.mes = m.mes;

create or replace view v_tasa_retributiva as
with facturada as (
  select id_empresa, trunc(cast(fecha_emision as date), 'MM') as mes, sum(tasa_retributiva_gs) as tasa_gs
    from comprobante where estado <> 'ANULADO'
   group by id_empresa, trunc(cast(fecha_emision as date), 'MM')
),
cobrada as (
  select id_empresa, trunc(cast(fecha_aplicacion as date), 'MM') as mes, sum(monto_tasa_gs) as tasa_gs
    from pago_aplicacion where estado = 'VIGENTE'
   group by id_empresa, trunc(cast(fecha_aplicacion as date), 'MM')
),
depositada as (
  select g.id_empresa, trunc(q.fecha_pago, 'MM') as mes, sum(q.monto_gs) as tasa_gs
    from egreso_cuota q
    join egreso g on g.id_egreso = q.id_egreso
    join categoria_egreso c on c.id_categoria_egreso = g.id_categoria_egreso
   where q.estado = 'PAGADA' and c.codigo = 'TASA_ERSSAN'
   group by g.id_empresa, trunc(q.fecha_pago, 'MM')
),
mensual as (
  select m.id_empresa, m.mes,
         nvl(f.tasa_gs, 0) as tasa_facturada_gs,
         nvl(c.tasa_gs, 0) as tasa_cobrada_gs,
         nvl(d.tasa_gs, 0) as tasa_depositada_gs
    from v_mes_empresa m
    left join facturada  f on f.id_empresa = m.id_empresa and f.mes = m.mes
    left join cobrada    c on c.id_empresa = m.id_empresa and c.mes = m.mes
    left join depositada d on d.id_empresa = m.id_empresa and d.mes = m.mes
)
select id_empresa, extract(year from mes) as anio, extract(month from mes) as mes,
       tasa_facturada_gs, tasa_cobrada_gs, tasa_depositada_gs,
       sum(tasa_cobrada_gs - tasa_depositada_gs) over (partition by id_empresa order by mes) as saldo_por_depositar_gs
  from mensual;
