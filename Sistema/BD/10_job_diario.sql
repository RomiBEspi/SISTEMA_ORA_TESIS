-- =====================================================================
-- AGUATERA - Archivo 10: job diario. Ejecutar como AGUATERA despues del 09 y de las pruebas (11).
-- =====================================================================
-- 13I-2: job diario (DBMS_SCHEDULER). Corre todos los dias a las 02:00 hora de Asuncion.
-- Para volver a crearlo: se elimina si existe y se crea de nuevo.
begin
  begin
    dbms_scheduler.drop_job('JOB_PROCESO_DIARIO', force => true);
  exception
    when others then
      if sqlcode <> -27475 then raise; end if;   -- ORA-27475: el job no existe
  end;

  dbms_scheduler.create_job(
    job_name        => 'JOB_PROCESO_DIARIO',
    job_type        => 'STORED_PROCEDURE',
    job_action      => 'PKG_PROCESO_DIARIO.EJECUTAR_TODAS',
    start_date      => systimestamp at time zone 'America/Asuncion',
    repeat_interval => 'FREQ=DAILY;BYHOUR=2;BYMINUTE=0;BYSECOND=0',
    enabled         => true,
    comments        => 'Proceso diario: emision, mora, cortes, planes de pago y notificaciones');
end;
/

select job_name, enabled, state, to_char(next_run_date, 'YYYY-MM-DD HH24:MI TZR') as proxima_corrida
  from user_scheduler_jobs where job_name = 'JOB_PROCESO_DIARIO';
