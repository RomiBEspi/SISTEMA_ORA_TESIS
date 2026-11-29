-- =====================================================================
-- AGUATERA - Migracion M01: quitar SMS como canal de notificacion
-- Ejecutar como AGUATERA, SOLO sobre una base ya instalada antes de este cambio.
-- Las instalaciones nuevas ya salen sin SMS (01_esquema.sql y 04_caso_pytyvora.sql).
-- Probar primero en AGUATERA_PRUEBA. Si algun paso falla, se detiene sin dejar cambios a medias.
-- =====================================================================
set serveroutput on size unlimited
set define off
whenever sqlerror exit failure

prompt === Antes: canales usados ===
select 'PLANTILLA' as tabla, canal, count(*) as filas from plantilla_notificacion group by canal
union all
select 'ENVIO', canal, count(*) from notificacion_envio group by canal
order by 1, 2;

-- 1. Precondicion: ningun envio historico por SMS (si hubiera, habria que decidir que hacer con el historial)
declare
  v_n number;
begin
  select count(*) into v_n from notificacion_envio where canal = 'SMS';
  if v_n > 0 then
    raise_application_error(-20999, 'Hay ' || v_n || ' envios por SMS en el historial: no se migra');
  end if;
end;
/

-- 2. Se borran las plantillas SMS (ningun proceso las usa)
delete from plantilla_notificacion where canal = 'SMS';

-- 3. Se reemplazan las dos restricciones de canal
alter table plantilla_notificacion drop constraint ck_plant_canal;
alter table plantilla_notificacion add constraint ck_plant_canal check (canal in ('CORREO','WHATSAPP'));
alter table notificacion_envio drop constraint ck_envio_canal;
alter table notificacion_envio add constraint ck_envio_canal check (canal in ('CORREO','WHATSAPP'));

comment on table plantilla_notificacion is 'Texto de cada notificacion por prestadora, tipo y canal (correo y WhatsApp).';
commit;

-- Cambiar restricciones puede invalidar paquetes que dependen de las tablas: se recompilan antes de verificar
begin
  for r in (select object_type, object_name from user_objects
             where status <> 'VALID' and object_type in ('PACKAGE','PACKAGE BODY','VIEW','TRIGGER','FUNCTION','PROCEDURE')
             order by case object_type when 'PACKAGE' then 1 when 'VIEW' then 2 when 'FUNCTION' then 3
                                       when 'PROCEDURE' then 4 when 'PACKAGE BODY' then 5 else 6 end) loop
    begin
      if r.object_type = 'PACKAGE BODY' then
        execute immediate 'alter package ' || r.object_name || ' compile body';
      else
        execute immediate 'alter ' || r.object_type || ' ' || r.object_name || ' compile';
      end if;
    exception when others then
      dbms_output.put_line('No compila ' || r.object_type || ' ' || r.object_name || ': ' || sqlerrm);
    end;
  end loop;
end;
/

-- 4. Verificacion
prompt === Despues: canales usados ===
select 'PLANTILLA' as tabla, canal, count(*) as filas from plantilla_notificacion group by canal
union all
select 'ENVIO', canal, count(*) from notificacion_envio group by canal
order by 1, 2;

declare
  v_sms   number;
  v_check number;
  v_inval number;
begin
  select count(*) into v_sms from plantilla_notificacion where canal = 'SMS';
  select count(*) into v_check from user_constraints
   where constraint_name in ('CK_PLANT_CANAL','CK_ENVIO_CANAL') and search_condition_vc not like '%SMS%';
  select count(*) into v_inval from user_objects where status <> 'VALID';
  dbms_output.put_line(case when v_sms = 0   then 'OK     sin plantillas SMS' else 'FALLO  quedan plantillas SMS' end);
  dbms_output.put_line(case when v_check = 2 then 'OK     las dos restricciones sin SMS' else 'FALLO  alguna restriccion conserva SMS' end);
  dbms_output.put_line(case when v_inval = 0 then 'OK     0 objetos invalidos' else 'FALLO  hay objetos invalidos' end);
end;
/
prompt Ahora ejecutar pruebas_procesos/13F_pruebas_notificacion.sql: deben pasar las 24 pruebas.
