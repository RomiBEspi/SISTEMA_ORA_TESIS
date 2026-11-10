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

update parametro set valor_defecto = 15, valor_minimo = 15 where codigo = 'DIAS_GRACIA_CORTE';
update parametro set valor_minimo = 92 where codigo = 'DIAS_MORA_CORTE';
update parametro set valor_minimo = 10, valor_maximo = 30 where codigo = 'DIAS_VENCIMIENTO';
commit;

alter table tarifa add (consumo_base_m3 number(8,2));
update tarifa set consumo_base_m3 = 15 where consumo_base_m3 is null;
commit;
alter table tarifa modify (consumo_base_m3 not null);
alter table tarifa add constraint ck_tarifa_base check (consumo_base_m3 >= 0);

alter table tipo_cargo add (sujeto_tasa varchar2(1));
update tipo_cargo set sujeto_tasa = case when codigo = 'CARGO_CONEXION' then 'N' else 'S' end;
commit;
alter table tipo_cargo modify (sujeto_tasa not null);
alter table tipo_cargo add constraint ck_tipocargo_sujeto check (sujeto_tasa in ('S','N'));

alter table comprobante add (tasa_retributiva_pct number(5,2) default 0 not null,
                             tasa_retributiva_gs number(14,0) default 0 not null);
alter table comprobante add constraint ck_comp_tasa check (
  tasa_retributiva_pct >= 0 and tasa_retributiva_pct <= 2
  and tasa_retributiva_gs >= 0 and tasa_retributiva_gs <= monto_total_gs
  and (tasa_retributiva_pct > 0 or tasa_retributiva_gs = 0));

alter table pago_aplicacion add (monto_tasa_gs number(14,0) default 0 not null);
alter table pago_aplicacion add constraint ck_pagoaplic_tasa check (
  monto_tasa_gs >= 0 and monto_tasa_gs <= monto_aplicado_gs);
