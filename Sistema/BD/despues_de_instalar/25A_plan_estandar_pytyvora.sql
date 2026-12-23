-- =====================================================================
-- AGUATERA - 25A: pasa a Pytyvora del plan BASICO al plan ESTANDAR (habilita medicion y nodos)
-- Cierra la suscripcion vigente (con motivo) y abre una nueva. Ejecutar como AGUATERA. NO es repetible:
-- si ya esta en ESTANDAR no hace nada.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off

declare
  v_emp      number;
  v_susc     number;
  v_usuario  number;
  v_codigo   plan_servicio.codigo%type;
  v_estandar number;
begin
  select id_empresa into v_emp from usuario where nombre_usuario = 'admin_pytyvora';

  select s.id_suscripcion, s.id_usuario, p.codigo into v_susc, v_usuario, v_codigo
    from suscripcion s join plan_servicio p on p.id_plan = s.id_plan
   where s.id_empresa = v_emp and s.fecha_fin is null;

  if v_codigo = 'ESTANDAR' then
    dbms_output.put_line('Pytyvora ya esta en el plan ESTANDAR: no se hizo ningun cambio.');
    return;
  end if;

  select id_plan into v_estandar from plan_servicio where codigo = 'ESTANDAR';

  update suscripcion
     set fecha_fin = systimestamp,
         motivo = 'Cambio al plan ESTANDAR: habilitar medicion y nodos'
   where id_suscripcion = v_susc;

  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
  values (v_emp, v_estandar, v_usuario, 'Alta del plan ESTANDAR (medicion, nodos y dashboards)');

  commit;
  dbms_output.put_line('Listo: Pytyvora paso de ' || v_codigo || ' a ESTANDAR.');
end;
/

prompt === Verificacion (esperado: BASICO cerrado con motivo, ESTANDAR vigente con medicion S) ===
select p.codigo, p.incluye_medicion, to_char(s.fecha_inicio, 'DD/MM/YYYY HH24:MI') as inicio,
       to_char(s.fecha_fin, 'DD/MM/YYYY HH24:MI') as fin, s.motivo
  from suscripcion s join plan_servicio p on p.id_plan = s.id_plan
 where s.id_empresa = (select id_empresa from usuario where nombre_usuario = 'admin_pytyvora')
 order by s.fecha_inicio;
select fn_plan_incluye((select id_empresa from usuario where nombre_usuario = 'admin_pytyvora'), 'MEDICION') as incluye_medicion
  from dual;
