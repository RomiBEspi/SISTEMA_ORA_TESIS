#!/bin/bash
# Genera en ./prueba_bancard/ una copia de los scripts 15 a 18 apuntando a AGUATERA_PRUEBA y AGUA_SECRETOS_PRUEBA,
# para verificar la parte 2 sin tocar los secretos ni los permisos del esquema real.
# El 19 (servicio REST) no se prueba aqui: el esquema de prueba no esta habilitado para ORDS.
set -e
cd "$(dirname "$0")"
rm -rf prueba_bancard && mkdir prueba_bancard
for f in 15_secretos_y_red_admin 16_secretos_paquete 17_pago_online_bancard 18_secretos_restringir; do
  sed -E 's/\bAGUA_SECRETOS\b/AGUA_SECRETOS_PRUEBA/g; s/\bagua_secretos\b/agua_secretos_prueba/g; s/\bAGUATERA\b/AGUATERA_PRUEBA/g; s/\baguatera\b/aguatera_prueba/g; s/\bAguatera\b/Aguatera/g' "$f.sql" > "prueba_bancard/$f.sql"
done
cat > prueba_bancard/instalar_bancard_prueba.sql <<'EOS'
set serveroutput on size unlimited
set define off
set sqlblanklines on
whenever sqlerror exit failure
prompt ##### 15 (ADMIN)
connect admin@oracloudatp_tp
@@15_secretos_y_red_admin.sql
prompt ##### 16 (AGUA_SECRETOS_PRUEBA)
connect agua_secretos_prueba@oracloudatp_tp
@@16_secretos_paquete.sql
prompt ##### 17 (AGUATERA_PRUEBA)
connect aguatera_prueba@oracloudatp_tp
@@17_pago_online_bancard.sql
prompt ##### 18 (AGUA_SECRETOS_PRUEBA)
connect agua_secretos_prueba@oracloudatp_tp
@@18_secretos_restringir.sql
connect aguatera_prueba@oracloudatp_tp
prompt ##### Recompilar objetos invalidos por los reemplazos de 17 y 18
begin
  for r in (select object_type, object_name from user_objects where status <> 'VALID'
             order by decode(object_type, 'PACKAGE', 1, 'PACKAGE BODY', 2, 3)) loop
    begin
      execute immediate 'alter ' || replace(r.object_type, ' BODY', '') || ' ' || r.object_name
                        || ' compile' || case when r.object_type like '% BODY' then ' body' end;
    exception when others then
      dbms_output.put_line('FALLO al recompilar ' || r.object_name || ': ' || sqlerrm);
    end;
  end loop;
end;
/
select (select count(*) from user_objects where object_type='PACKAGE') paquetes,
       (select count(*) from user_objects where object_type='PACKAGE BODY') cuerpos,
       (select count(*) from user_views) vistas,
       (select count(*) from user_objects where status <> 'VALID') invalidos from dual;
prompt Esperado: 17 paquetes, 17 cuerpos, 16 vistas, 0 invalidos.
EOS
cat > prueba_bancard/limpiar_prueba.sql <<'EOS'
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
EOS
echo "Listo: prueba_bancard/"
