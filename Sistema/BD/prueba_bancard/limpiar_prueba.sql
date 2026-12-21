-- Ejecutar como ADMIN: borra los dos esquemas de prueba y el permiso de red de AGUATERA_PRUEBA.
begin
  dbms_network_acl_admin.remove_host_ace(host => 'vpos.infonet.com.py',
    ace => xs$ace_type(privilege_list => xs$name_list('http','connect','resolve'),
                       principal_name => 'AGUATERA_PRUEBA', principal_type => xs_acl.ptype_db));
exception when others then dbms_output.put_line('ACE: '||sqlerrm);
end;
/
drop user aguatera_prueba cascade;
drop user agua_secretos_prueba cascade;
