-- Respaldo logico del esquema AGUATERA directo al bucket (Data Pump). Se ejecuta como ADMIN.
set serveroutput on

declare
  hdl     number;
  estado  varchar2(30);
  sello   varchar2(20)   := to_char(sysdate, 'YYYYMMDD_HH24MI');
  archivo varchar2(1000) := 'https://objectstorage.&region..oraclecloud.com/n/&namespace/b/&bucket/o/aguatera_'
                            || to_char(sysdate, 'YYYYMMDD_HH24MI') || '_%U.dmp';
begin
  hdl := dbms_datapump.open(
           operation => 'EXPORT',
           job_mode  => 'SCHEMA',
           job_name  => 'RESPALDO_AGUATERA_' || sello);

  dbms_datapump.add_file(
    handle    => hdl,
    filename  => archivo,
    directory => 'CRED_RESPALDO',
    filesize  => null,
    filetype  => dbms_datapump.ku$_file_type_uridump_file,
    reusefile => 1);

  dbms_datapump.metadata_filter(hdl, 'SCHEMA_EXPR', 'IN (''AGUATERA'')');
  dbms_datapump.start_job(hdl);
  dbms_datapump.wait_for_job(hdl, estado);
  dbms_output.put_line('Estado del respaldo: ' || estado);
  begin
    dbms_datapump.detach(hdl);
  exception
    when others then null;
  end;
end;
/
