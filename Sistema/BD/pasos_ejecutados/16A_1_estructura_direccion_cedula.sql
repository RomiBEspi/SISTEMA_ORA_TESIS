-- =====================================================================
-- AGUATERA - Paso 16A: direccion detallada de la conexion y cedula opcional
-- Ejecutar como AGUATERA en SQLcl (ya conectada). Cambios:
--   CONEXION: nuevas columnas calle, nro_casa, manzana, lote (la direccion en texto se mantiene)
--   PERSONA:  la cedula pasa a ser opcional; si existe, sigue sin repetirse dentro de la empresa
--   AUDITORIA: se vuelve a crear TRG_AUD_CONEXION para que audite las columnas nuevas
-- Termina con pruebas (una deliberadamente fallida) que se deshacen con rollback.
-- =====================================================================
set serveroutput on size unlimited
set define off
set sqlblanklines on

alter table conexion add (
  calle     varchar2(60),
  nro_casa  varchar2(10),
  manzana   varchar2(10),
  lote      varchar2(10)
);

create index ix_conexion_calle on conexion (id_empresa, calle, manzana, lote);

alter table persona modify (cedula null);
alter table persona drop constraint uq_persona_cedula;
create unique index ux_persona_cedula on persona
  (case when cedula is not null then id_empresa end, cedula);

comment on table persona is 'Persona registrada en una prestadora (tabla centralizada). La cedula es opcional (se completa despues) y, cuando existe, es unica por empresa.';
comment on column conexion.direccion is 'Direccion en texto para comprobantes y avisos. Se arma con la calle, la manzana y el lote.';
comment on column conexion.calle     is 'Calle del domicilio de la conexion (para agrupar reportes de mora por calle).';
comment on column conexion.nro_casa  is 'Numero de casa dentro de la calle. No es unico.';
comment on column conexion.manzana   is 'Manzana del domicilio.';
comment on column conexion.lote      is 'Lote del domicilio (puede llevar letra, por ejemplo 6-B).';
comment on column persona.cedula     is 'Cedula de identidad. Opcional: puede completarse despues de la carga inicial.';

create or replace trigger trg_aud_conexion
after insert or update or delete on conexion
for each row
begin
  if inserting then
    pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'INSERT', 'Alta del registro', null,
      'id_conexion=' || fn_aud_num(:new.id_conexion) || '; ' ||
        'id_empresa=' || fn_aud_num(:new.id_empresa) || '; ' ||
        'id_persona=' || fn_aud_num(:new.id_persona) || '; ' ||
        'codigo=' || :new.codigo || '; ' ||
        'direccion=' || :new.direccion || '; ' ||
        'calle=' || :new.calle || '; ' ||
        'nro_casa=' || :new.nro_casa || '; ' ||
        'manzana=' || :new.manzana || '; ' ||
        'lote=' || :new.lote || '; ' ||
        'estado_servicio=' || :new.estado_servicio || '; ' ||
        'estado=' || :new.estado,
      null, null);
  elsif deleting then
    pr_auditar(:old.id_empresa, 'CONEXION', fn_aud_num(:old.id_conexion), 'DELETE', 'Baja del registro',
      'id_conexion=' || fn_aud_num(:old.id_conexion) || '; ' ||
        'id_empresa=' || fn_aud_num(:old.id_empresa) || '; ' ||
        'id_persona=' || fn_aud_num(:old.id_persona) || '; ' ||
        'codigo=' || :old.codigo || '; ' ||
        'direccion=' || :old.direccion || '; ' ||
        'calle=' || :old.calle || '; ' ||
        'nro_casa=' || :old.nro_casa || '; ' ||
        'manzana=' || :old.manzana || '; ' ||
        'lote=' || :old.lote || '; ' ||
        'estado_servicio=' || :old.estado_servicio || '; ' ||
        'estado=' || :old.estado,
      null, null, null);
  else
    if (:old.id_conexion <> :new.id_conexion or (:old.id_conexion is null and :new.id_conexion is not null) or (:old.id_conexion is not null and :new.id_conexion is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'id_conexion',
        fn_aud_num(:old.id_conexion), fn_aud_num(:new.id_conexion), null, null);
    end if;
    if (:old.id_empresa <> :new.id_empresa or (:old.id_empresa is null and :new.id_empresa is not null) or (:old.id_empresa is not null and :new.id_empresa is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'id_empresa',
        fn_aud_num(:old.id_empresa), fn_aud_num(:new.id_empresa), null, null);
    end if;
    if (:old.id_persona <> :new.id_persona or (:old.id_persona is null and :new.id_persona is not null) or (:old.id_persona is not null and :new.id_persona is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'id_persona',
        fn_aud_num(:old.id_persona), fn_aud_num(:new.id_persona), null, null);
    end if;
    if (:old.codigo <> :new.codigo or (:old.codigo is null and :new.codigo is not null) or (:old.codigo is not null and :new.codigo is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'codigo',
        :old.codigo, :new.codigo, null, null);
    end if;
    if (:old.direccion <> :new.direccion or (:old.direccion is null and :new.direccion is not null) or (:old.direccion is not null and :new.direccion is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'direccion',
        :old.direccion, :new.direccion, null, null);
    end if;
    if (:old.calle <> :new.calle or (:old.calle is null and :new.calle is not null) or (:old.calle is not null and :new.calle is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'calle',
        :old.calle, :new.calle, null, null);
    end if;
    if (:old.nro_casa <> :new.nro_casa or (:old.nro_casa is null and :new.nro_casa is not null) or (:old.nro_casa is not null and :new.nro_casa is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'nro_casa',
        :old.nro_casa, :new.nro_casa, null, null);
    end if;
    if (:old.manzana <> :new.manzana or (:old.manzana is null and :new.manzana is not null) or (:old.manzana is not null and :new.manzana is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'manzana',
        :old.manzana, :new.manzana, null, null);
    end if;
    if (:old.lote <> :new.lote or (:old.lote is null and :new.lote is not null) or (:old.lote is not null and :new.lote is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'lote',
        :old.lote, :new.lote, null, null);
    end if;
    if (:old.estado_servicio <> :new.estado_servicio or (:old.estado_servicio is null and :new.estado_servicio is not null) or (:old.estado_servicio is not null and :new.estado_servicio is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'estado_servicio',
        :old.estado_servicio, :new.estado_servicio, null, null);
    end if;
    if (:old.estado <> :new.estado or (:old.estado is null and :new.estado is not null) or (:old.estado is not null and :new.estado is null)) then
      pr_auditar(:new.id_empresa, 'CONEXION', fn_aud_num(:new.id_conexion), 'UPDATE', 'estado',
        :old.estado, :new.estado, null, null);
    end if;
  end if;
end;
/

-- Recompilar lo que haya quedado invalido por el cambio
begin
  for r_objeto in (select object_type, object_name from user_objects
                    where status <> 'VALID' and object_type in ('TRIGGER','FUNCTION','PROCEDURE','VIEW','PACKAGE','PACKAGE BODY')) loop
    begin
      execute immediate 'alter ' || replace(r_objeto.object_type, ' BODY', '') || ' ' || r_objeto.object_name || ' compile'
                        || case when r_objeto.object_type = 'PACKAGE BODY' then ' body' end;
    exception when others then null;
    end;
  end loop;
end;
/

prompt
prompt === Pruebas 16A (se deshacen al final) ===
declare
  v_id_empresa  number;
  v_id_persona  number;
  v_id_conexion number;
  v_cantidad    number;
  v_resultado   varchar2(300);

  procedure resultado(p_prueba varchar2, p_correcto boolean, p_detalle varchar2 default null) is
  begin
    dbms_output.put_line(case when p_correcto then 'OK   ' else 'FALLA' end || ' ' || p_prueba || nvl2(p_detalle, ' -> ' || p_detalle, ''));
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';

  -- 1 dos personas sin cedula conviven
  begin
    insert into persona (id_empresa, nombre, apellido) values (v_id_empresa, 'Sin', 'Cedula16A1');
    insert into persona (id_empresa, nombre, apellido) values (v_id_empresa, 'Sin', 'Cedula16A2');
    resultado('1 dos personas sin cedula se pueden registrar', true);
  exception when others then resultado('1 dos personas sin cedula se pueden registrar', false, sqlerrm);
  end;

  -- 2 la misma cedula dos veces en la misma empresa debe fallar
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Con', 'Cedula16A', '9999961');
  begin
    insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Repetida', 'Cedula16A', '9999961');
    resultado('2 cedula repetida en la misma empresa (debe fallar)', false, 'no fallo');
  exception when dup_val_on_index then resultado('2 cedula repetida en la misma empresa (debe fallar)', true);
            when others then resultado('2 cedula repetida en la misma empresa (debe fallar)', false, sqlerrm);
  end;

  -- 3 la cedula se puede completar despues
  begin
    update persona set cedula = '9999962' where id_empresa = v_id_empresa and apellido = 'Cedula16A1';
    resultado('3 completar la cedula despues del alta', sql%rowcount = 1);
  exception when others then resultado('3 completar la cedula despues del alta', false, sqlerrm);
  end;

  -- 4 completarla con una cedula ya usada debe fallar
  begin
    update persona set cedula = '9999961' where id_empresa = v_id_empresa and apellido = 'Cedula16A2';
    resultado('4 completar con una cedula ya usada (debe fallar)', false, 'no fallo');
  exception when dup_val_on_index then resultado('4 completar con una cedula ya usada (debe fallar)', true);
            when others then resultado('4 completar con una cedula ya usada (debe fallar)', false, sqlerrm);
  end;

  -- 5 conexion con calle, casa, manzana y lote; queda auditada
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and apellido = 'Cedula16A1';
  insert into conexion (id_empresa, id_persona, codigo, direccion, calle, nro_casa, manzana, lote)
    values (v_id_empresa, v_id_persona, 'CON-16A', 'CALLE PRINCIPAL Mza. 1 Lote 9', 'CALLE PRINCIPAL', '4', '1', '9');
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'CON-16A';
  select count(*) into v_cantidad from auditoria_aplicativo
   where entidad = 'CONEXION' and id_registro = to_char(v_id_conexion) and accion = 'INSERT'
     and valor_nuevo like '%calle=CALLE PRINCIPAL%' and valor_nuevo like '%nro_casa=4%'
     and valor_nuevo like '%manzana=1%' and valor_nuevo like '%lote=9%';
  resultado('5 conexion con direccion detallada, auditada en el alta', v_cantidad = 1);

  -- 6 cambiar la calle queda auditado
  update conexion set calle = 'MARTILLO' where id_conexion = v_id_conexion;
  select count(*) into v_cantidad from auditoria_aplicativo
   where entidad = 'CONEXION' and id_registro = to_char(v_id_conexion) and accion = 'UPDATE'
     and valor_anterior = 'CALLE PRINCIPAL' and valor_nuevo = 'MARTILLO';
  resultado('6 cambio de calle auditado', v_cantidad = 1);

  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de las pruebas.');
exception when others then
  dbms_output.put_line('ERROR INESPERADO: ' || sqlerrm);
  rollback;
end;
/

prompt
prompt === Verificacion ===
column column_name format a12
select column_name, nullable from user_tab_columns
 where (table_name = 'CONEXION' and column_name in ('CALLE','NRO_CASA','MANZANA','LOTE'))
    or (table_name = 'PERSONA' and column_name = 'CEDULA')
 order by table_name, column_name;
select index_name, uniqueness from user_indexes where index_name in ('UX_PERSONA_CEDULA','IX_CONEXION_CALLE');
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
