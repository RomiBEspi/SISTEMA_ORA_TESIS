-- =====================================================================
-- AGUATERA - Archivo 11: pruebas de los procesos de negocio (Paso 13)
-- Ejecutar como AGUATERA despues del 09. Cada prueba arma sus datos en Pytyvora y los deshace con rollback.
-- Esperado (cada una debe decir "N de N pruebas correctas"):
--   13A nodo 13 | 13B facturacion 15 | 13C pagos 19 | 13D mora 15 | 13D corte 24 | 13E plan de pago 32
--   13F notificaciones 24 | 13G pago online 22 | 13H reportes 13 | 13I proceso diario 16   (total 193)
-- =====================================================================
set serveroutput on size unlimited
prompt
prompt ##### 13A_pruebas_nodo.sql
@@pruebas_procesos/13A_pruebas_nodo.sql
prompt
prompt ##### 13B_pruebas_facturacion.sql
@@pruebas_procesos/13B_pruebas_facturacion.sql
prompt
prompt ##### 13C_pruebas_pagos.sql
@@pruebas_procesos/13C_pruebas_pagos.sql
prompt
prompt ##### 13D_pruebas_mora.sql
@@pruebas_procesos/13D_pruebas_mora.sql
prompt
prompt ##### 13D_pruebas_corte.sql
@@pruebas_procesos/13D_pruebas_corte.sql
prompt
prompt ##### 13E_pruebas_plan_pago.sql
@@pruebas_procesos/13E_pruebas_plan_pago.sql
prompt
prompt ##### 13F_pruebas_notificacion.sql
@@pruebas_procesos/13F_pruebas_notificacion.sql
prompt
prompt ##### 13G_pruebas_pago_online.sql
@@pruebas_procesos/13G_pruebas_pago_online.sql
prompt
prompt ##### 13H_pruebas_reportes.sql
@@pruebas_procesos/13H_pruebas_reportes.sql
prompt
prompt ##### 13I_pruebas_proceso_diario.sql
@@pruebas_procesos/13I_pruebas_proceso_diario.sql
