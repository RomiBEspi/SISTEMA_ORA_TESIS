-- Compara AGUATERA con AGUATERA_RESTAURADA tabla por tabla. Se ejecuta como ADMIN.
-- No cargar ni cambiar datos en AGUATERA entre el respaldo y esta comparacion.
set serveroutput on size unlimited
set linesize 200
set feedback off

begin
  dbms_utility.compile_schema(schema => 'AGUATERA_RESTAURADA', compile_all => false);
end;
/

prompt === Objetos por tipo (origen y restaurada deben coincidir) ===
select object_type,
       sum(case when owner = 'AGUATERA' then 1 else 0 end) as origen,
       sum(case when owner = 'AGUATERA_RESTAURADA' then 1 else 0 end) as restaurada
  from dba_objects
 where owner in ('AGUATERA', 'AGUATERA_RESTAURADA')
   and object_type in ('TABLE','INDEX','TRIGGER','FUNCTION','PROCEDURE','VIEW','SEQUENCE')
 group by object_type
 order by object_type;

prompt === Objetos invalidos en la restaurada (debe dar ninguna fila) ===
select object_type, object_name from dba_objects
 where owner = 'AGUATERA_RESTAURADA' and status <> 'VALID';

prompt === Filas de cada tabla ===
declare
  v_o      constant varchar2(30) := 'AGUATERA';
  v_r      constant varchar2(30) := 'AGUATERA_RESTAURADA';
  n1       number;
  n2       number;
  d1       number;
  d2       number;
  v_lob    number;
  v_tablas number := 0;
  v_malas  number := 0;
  v_res    varchar2(60);
begin
  dbms_output.put_line(rpad('TABLA', 26) || lpad('ORIGEN', 9) || lpad('RESTAURADA', 12)
                       || lpad('SOLO_ORIGEN', 13) || lpad('SOLO_REST', 11) || '  RESULTADO');
  for t in (select table_name from dba_tables where owner = v_o order by table_name) loop
    v_tablas := v_tablas + 1;
    execute immediate 'select count(*) from ' || v_o || '."' || t.table_name || '"' into n1;
    begin
      execute immediate 'select count(*) from ' || v_r || '."' || t.table_name || '"' into n2;
    exception
      when others then n2 := null;
    end;
    d1 := null;
    d2 := null;
    select count(*) into v_lob
      from dba_tab_columns
     where owner = v_o and table_name = t.table_name
       and data_type in ('CLOB', 'NCLOB', 'BLOB', 'LONG', 'LONG RAW', 'BFILE');
    if n2 is not null and v_lob = 0 then
      execute immediate 'select count(*) from (select * from ' || v_o || '."' || t.table_name
                        || '" minus select * from ' || v_r || '."' || t.table_name || '")' into d1;
      execute immediate 'select count(*) from (select * from ' || v_r || '."' || t.table_name
                        || '" minus select * from ' || v_o || '."' || t.table_name || '")' into d2;
    end if;
    if n2 is null then
      v_res := 'FALTA LA TABLA';
    elsif t.table_name = 'AUDITORIA_DB' then
      v_res := case when n2 >= n1 and nvl(d1, 0) = 0 then 'OK (puede tener filas de mas)' else 'DIFERENCIA' end;
    elsif n1 = n2 and nvl(d1, 0) = 0 and nvl(d2, 0) = 0 then
      v_res := case when v_lob = 0 then 'OK' else 'OK (solo conteo: tiene LOB)' end;
    else
      v_res := 'DIFERENCIA';
    end if;
    if v_res like 'DIFERENCIA%' or v_res like 'FALTA%' then
      v_malas := v_malas + 1;
    end if;
    dbms_output.put_line(rpad(t.table_name, 26) || lpad(to_char(n1), 9) || lpad(nvl(to_char(n2), '-'), 12)
                         || lpad(nvl(to_char(d1), '-'), 13) || lpad(nvl(to_char(d2), '-'), 11) || '  ' || v_res);
  end loop;
  dbms_output.put_line('Tablas comparadas: ' || v_tablas || ' | con diferencias: ' || v_malas);
end;
/
