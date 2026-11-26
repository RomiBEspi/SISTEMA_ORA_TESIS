-- 19A_1: verifica el pago hecho desde la pantalla de APEX (recibo REC202611-00600, PYT-034)
--        y lo anula con pkg_pagos.anular_pago para dejar los datos reales como estaban.
-- Pruebas: A1 el pago esta registrado a nombre de admin_pytyvora, A2 la anulacion deja
--          la base como antes (65 morosos, 19.780.000 Gs, 989 meses),
--          A3 anular dos veces falla (fallo a proposito).
-- Ejecutar conectada como AGUATERA.

set serveroutput on
set verify off
set linesize 200
set pagesize 100
column recibo format a18
column codigo_conexion format a10
column registrado_por format a18
column estado format a12
column numero format a16

prompt
prompt === ANTES: el pago registrado desde la pantalla ===
select p.id_pago, p.referencia_externa recibo, c.codigo codigo_conexion, p.monto_gs,
       p.medio_pago, p.estado, u.nombre_usuario registrado_por
  from pago p
  join conexion c on c.id_conexion = p.id_conexion
  join usuario u on u.id_usuario = p.id_usuario
 where p.referencia_externa = 'REC202611-00600';

prompt
prompt === ANTES: aplicaciones del pago ===
select count(*) aplicaciones, nvl(sum(pa.monto_aplicado_gs), 0) aplicado_gs
  from pago_aplicacion pa
  join pago p on p.id_pago = pa.id_pago
 where p.referencia_externa = 'REC202611-00600' and pa.estado = 'VIGENTE';

prompt
prompt === ANTES: comprobantes de PYT-034 (el mas reciente primero) ===
select numero, periodo, monto_total_gs, saldo_gs, estado
  from v_app_comprobante
 where codigo_conexion = 'PYT-034'
 order by periodo desc
 fetch first 2 rows only;

prompt
prompt === ANTES: morosos (esperado 64 / 19.760.000 / 988) ===
select count(*) morosos, sum(deuda_gs) deuda_gs, sum(meses_adeudados) meses
  from v_app_moroso where id_empresa = 1;

prompt
prompt === ANULANDO el pago ===
declare
  v_id_pago pago.id_pago%type;
begin
  select id_pago into v_id_pago from pago where referencia_externa = 'REC202611-00600';
  pkg_pagos.anular_pago(v_id_pago, 'Prueba de la pantalla APEX de pago en efectivo');
  dbms_output.put_line('A2 pago ' || v_id_pago || ' anulado');
end;
/

prompt
prompt === A3 (fallo a proposito): anular el mismo pago otra vez ===
declare
  v_id_pago pago.id_pago%type;
begin
  select id_pago into v_id_pago from pago where referencia_externa = 'REC202611-00600';
  pkg_pagos.anular_pago(v_id_pago, 'Segundo intento, debe fallar');
  dbms_output.put_line('A3 FALLO: dejo anular dos veces');
exception
  when others then
    dbms_output.put_line('A3 OK, rechazado: ' || sqlerrm);
end;
/

commit;

prompt
prompt === DESPUES: el pago ===
select p.referencia_externa recibo, p.monto_gs, p.estado
  from pago p where p.referencia_externa = 'REC202611-00600';

prompt
prompt === DESPUES: comprobantes de PYT-034 ===
select numero, periodo, monto_total_gs, saldo_gs, estado
  from v_app_comprobante
 where codigo_conexion = 'PYT-034'
 order by periodo desc
 fetch first 2 rows only;

prompt
prompt === DESPUES: morosos (esperado 65 / 19.780.000 / 989) ===
select count(*) morosos, sum(deuda_gs) deuda_gs, sum(meses_adeudados) meses
  from v_app_moroso where id_empresa = 1;
