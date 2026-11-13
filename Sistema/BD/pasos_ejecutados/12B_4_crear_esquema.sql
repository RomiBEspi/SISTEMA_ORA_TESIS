-- Esquema vacio donde se prueba la restauracion. Se ejecuta como ADMIN.
-- La clave es aleatoria y no se guarda: el esquema solo lo usa ADMIN para importar y se borra al terminar.
declare
  v_clave varchar2(40) := 'Rs' || dbms_random.string('x', 16) || 'z9';
begin
  execute immediate 'create user aguatera_restaurada identified by "' || v_clave
                    || '" default tablespace data quota unlimited on data';
  execute immediate 'grant create session, create table, create view, create sequence, '
                    || 'create procedure, create trigger, create job, create synonym, create type '
                    || 'to aguatera_restaurada';
  execute immediate 'grant dwrole to aguatera_restaurada';
end;
/

select username, account_status, default_tablespace from dba_users where username = 'AGUATERA_RESTAURADA';
