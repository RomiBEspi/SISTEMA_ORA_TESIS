-- =====================================================================
-- AGUATERA - Paso 16C: primera corrida diaria REAL sobre los datos de Pytyvora
-- Ejecutar como AGUATERA, despues de 16B_3. Emite el comprobante de octubre de 2026
-- (el periodo anterior al mes actual), actualiza la mora y genera avisos y notificaciones.
-- Con el job pausado, esta es la unica corrida. Confirma (commit) al terminar sin errores.
-- =====================================================================
set serveroutput on size unlimited
set define off

prompt === Antes de la corrida ===
select count(*) as comprobantes, sum(case when estado = 'PAGADO' then 1 else 0 end) as pagados,
       sum(case when estado = 'EMITIDO' then 1 else 0 end) as emitidos,
       sum(case when estado = 'VENCIDO' then 1 else 0 end) as vencidos
  from comprobante where id_conexion in (select id_conexion from conexion where codigo like 'PYT-%');

declare
  v_id_empresa  number;
  v_resumen     varchar2(4000);
  v_errores     varchar2(4000);
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  pkg_proceso_diario.ejecutar_empresa(v_id_empresa, v_resumen, v_errores);
  dbms_output.put_line('Resumen: ' || v_resumen);
  if v_errores is null then
    commit;
    dbms_output.put_line('Corrida confirmada: sin errores en ningun paso.');
  else
    rollback;
    dbms_output.put_line('CON ERRORES (no se confirmo nada): ' || v_errores);
  end if;
end;
/

prompt === Despues de la corrida: comprobantes ===
select count(*) as comprobantes, sum(case when estado = 'PAGADO' then 1 else 0 end) as pagados,
       sum(case when estado = 'EMITIDO' then 1 else 0 end) as emitidos,
       sum(case when estado = 'VENCIDO' then 1 else 0 end) as vencidos
  from comprobante where id_conexion in (select id_conexion from conexion where codigo like 'PYT-%');

prompt === Octubre 2026 ===
select count(*) as comprobantes_octubre, min(monto_total_gs) as monto_min, max(monto_total_gs) as monto_max,
       to_char(min(fecha_vencimiento), 'DD/MM/YYYY') as vence_desde, to_char(max(fecha_vencimiento), 'DD/MM/YYYY') as vence_hasta
  from comprobante where periodo = date '2026-10-01' and tipo = 'MENSUAL'
   and id_conexion in (select id_conexion from conexion where codigo like 'PYT-%');

prompt === Estado de las conexiones ===
select estado, count(*) as conexiones from conexion where codigo like 'PYT-%' group by estado order by 2 desc;

prompt === Deuda total ===
select count(*) as usuarios_con_deuda, sum(saldo) as deuda_gs from (
  select cx.id_conexion, pkg_pagos.deuda_conexion(cx.id_conexion) as saldo
    from conexion cx where cx.codigo like 'PYT-%') where saldo > 0;

prompt === Eventos de servicio por tipo ===
select tipo, estado, count(*) as eventos from evento_servicio
 where id_conexion in (select id_conexion from conexion where codigo like 'PYT-%')
 group by tipo, estado order by 1, 2;

prompt === Notificaciones generadas por tipo ===
select t.codigo as tipo, count(*) as notificaciones
  from notificacion n join tipo_notificacion t on t.id_tipo_notificacion = n.id_tipo_notificacion
 group by t.codigo order by 2 desc;
