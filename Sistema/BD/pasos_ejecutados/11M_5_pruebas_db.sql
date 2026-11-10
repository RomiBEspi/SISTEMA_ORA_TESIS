-- Auditoria de la base: cada DDL queda registrado en AUDITORIA_DB
create table tmp_aud_prueba (x number);
drop table tmp_aud_prueba purge;

select evento, objeto_afectado, usuario_db, resultado
from auditoria_db where objeto_afectado like '%TMP_AUD_PRUEBA%' order by id_auditoria_db;

-- 1. ORA-20010: modificar un registro de la auditoria de la base
update auditoria_db set resultado = 'FALLO' where objeto_afectado like '%TMP_AUD_PRUEBA%';

-- 2. ORA-20010: borrar un registro de la auditoria de la base
delete from auditoria_db where objeto_afectado like '%TMP_AUD_PRUEBA%';

rollback;
