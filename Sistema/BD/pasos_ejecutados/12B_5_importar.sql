-- Restaura el respaldo de AGUATERA dentro de AGUATERA_RESTAURADA (Data Pump). Se ejecuta como ADMIN.
-- Antes definir: region, namespace, bucket y dump (el archivo principal del respaldo, el que termina en _01.dmp).
set verify off
set serveroutput on

declare
  hdl     number;
  estado  varchar2(30);
  sello   varchar2(20)   := to_char(sysdate, 'YYYYMMDD_HH24MI');
  base    varchar2(500)  := 'https://objectstorage.&region..oraclecloud.com/n/&namespace/b/&bucket/o/';
  registro varchar2(100) := 'restaura_' || to_char(sysdate, 'YYYYMMDD_HH24MI') || '.log';
begin
  hdl := dbms_datapump.open(
           operation => 'IMPORT',
           job_mode  => 'SCHEMA',
           job_name  => 'RESTAURA_AGUATERA_' || sello);

  dbms_datapump.add_file(
    handle    => hdl,
    filename  => base || '&dump',
    directory => 'CRED_RESPALDO',
    filetype  => dbms_datapump.ku$_file_type_uridump_file);

  dbms_datapump.add_file(
    handle    => hdl,
    filename  => registro,
    directory => 'DATA_PUMP_DIR',
    filetype  => dbms_datapump.ku$_file_type_log_file);

  dbms_datapump.metadata_filter(hdl, 'SCHEMA_EXPR', 'IN (''AGUATERA'')');
  dbms_datapump.metadata_remap(hdl, 'REMAP_SCHEMA', 'AGUATERA', 'AGUATERA_RESTAURADA');
  dbms_datapump.start_job(hdl);
  dbms_datapump.wait_for_job(hdl, estado);
  dbms_output.put_line('Estado de la restauracion: ' || estado);
  begin
    dbms_datapump.detach(hdl);
  exception
    when others then null;
  end;

  -- El registro del import se guarda en el bucket y se borra del disco de la base
  begin
    dbms_cloud.put_object(
      credential_name => 'CRED_RESPALDO',
      object_uri      => base || registro,
      directory_name  => 'DATA_PUMP_DIR',
      file_name       => registro);
    dbms_cloud.delete_file('DATA_PUMP_DIR', registro);
    dbms_output.put_line('Registro guardado en el bucket: ' || registro);
  exception
    when others then
      dbms_output.put_line('Aviso: no se pudo guardar el registro (' || sqlerrm || ')');
  end;
end;
/
