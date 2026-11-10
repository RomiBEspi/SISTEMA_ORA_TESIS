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

insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                              resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
select r.id_regimen, t.id_tipo_prestadora, 200, 2, 'Res. ERSSAN N.o 3/2009', date '2010-01-01', u.id_usuario,
       'Ultima fijacion hallada (2 %). Umbral de 200 conexiones segun practica del ERSSAN; confirmar vigencia y umbral con el ERSSAN.'
from regimen_prestacion r cross join tipo_prestadora t cross join usuario u
where u.nombre_usuario = 'proceso_sistema';
commit;
