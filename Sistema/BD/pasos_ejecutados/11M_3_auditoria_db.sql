create or replace procedure pr_auditar_db(p_evento varchar2, p_objeto varchar2, p_detalle varchar2)
is
  pragma autonomous_transaction;
  v_empresa  number;
  v_usuario  number;
begin
  v_empresa := fn_empresa_sistema;
  v_usuario := fn_actor_auditoria(v_empresa, null);

  insert into auditoria_db
    (id_empresa, id_usuario, usuario_db, evento, objeto_afectado, resultado, ip, detalle)
  values
    (v_empresa, v_usuario, substrb(sys_context('USERENV', 'SESSION_USER'), 1, 120),
     substrb(p_evento, 1, 38), substrb(p_objeto, 1, 190), 'EXITO',
     substrb(sys_context('USERENV', 'IP_ADDRESS'), 1, 44), substrb(p_detalle, 1, 3990));
  commit;
exception
  when others then
    rollback;
end;
/

create or replace trigger trg_audit_ddl
after ddl on schema
begin
  pr_auditar_db(ora_sysevent, ora_dict_obj_type || ' ' || ora_dict_obj_name,
                'Sentencia DDL ejecutada en el esquema');
end;
/
