-- =====================================================================
-- AGUATERA - Paso 16B_1: dejar vigente la tarifa de Pytyvora desde el 1/1/2024
-- Ejecutar como AGUATERA. Para emitir los periodos de 2024 a 2026 la tarifa tiene que estar
-- VIGENTE y cubrir esas fechas. El script pide el numero y la fecha de la resolucion del ERSSAN
-- que aprueba la cuota de 20.000 Gs (los dos datos salen del documento de la resolucion).
-- Vigencia: se fija el 1/1/2024 para poder emitir los periodos historicos de la carga.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define on
accept p_resolucion char prompt 'Numero de la resolucion del ERSSAN (ej. Res. N.o XX/AAAA): '
accept p_fecha_resolucion char prompt 'Fecha de la resolucion (DD/MM/AAAA): '

declare
  v_id_empresa number;
  v_id_tarifa  number;
  v_cantidad   number;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select count(*) into v_cantidad from tarifa where id_empresa = v_id_empresa;
  if v_cantidad <> 1 then
    raise_application_error(-20999, 'Se esperaba 1 tarifa de Pytyvora y hay ' || v_cantidad);
  end if;
  select id_tarifa into v_id_tarifa from tarifa where id_empresa = v_id_empresa and estado = 'PENDIENTE_APROBACION';

  update tarifa
     set fecha_vigencia_desde = date '2024-01-01',
         observacion          = 'Cuota de 20.000 Gs aprobada por resolucion del ERSSAN. Vigencia fijada al 1/1/2024 para la carga historica.'
   where id_tarifa = v_id_tarifa;
  update tarifa
     set estado = 'VIGENTE',
         resolucion_erssan = '&p_resolucion',
         fecha_aprobacion  = to_date('&p_fecha_resolucion', 'DD/MM/YYYY')
   where id_tarifa = v_id_tarifa;
  commit;
  dbms_output.put_line('Tarifa ' || v_id_tarifa || ' vigente desde 2024-01-01');
exception when others then
  dbms_output.put_line('ERROR: ' || sqlerrm);
  rollback;
end;
/

set define off
prompt === Verificacion ===
column estado format a12
column resolucion_erssan format a50
select estado, fecha_vigencia_desde, fecha_aprobacion, resolucion_erssan, consumo_base_m3, consumo_presunto_m3
  from tarifa where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora');
select tc.valor_gs as cargo_fijo_gs
  from tarifa_cargo tc join tarifa t on t.id_tarifa = tc.id_tarifa
 where t.id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora');
select case when pkg_facturacion.tarifa_vigente(id_empresa, date '2024-01-01') is not null
             and pkg_facturacion.tarifa_vigente(id_empresa, date '2026-10-01') is not null
            then 'OK tarifa cubre 2024-01 a 2026-10' else 'FALLA' end as cobertura
  from empresa where nombre = 'Pytyvora';
