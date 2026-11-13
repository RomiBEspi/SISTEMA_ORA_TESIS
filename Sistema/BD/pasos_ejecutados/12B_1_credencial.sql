-- Se ejecuta como ADMIN. Antes definir una sola vez: region, namespace y bucket (sin comillas ni espacios).
-- define region    = sa-saopaulo-1
-- define namespace = su_namespace
-- define bucket    = respaldos-aguatera

accept usr char prompt 'Usuario de OCI (el de tu perfil): '
accept tok char prompt 'Token de autenticacion (no se muestra): ' hide

begin
  begin
    dbms_cloud.drop_credential('CRED_RESPALDO');
  exception
    when others then null;
  end;
  dbms_cloud.create_credential(
    credential_name => 'CRED_RESPALDO',
    username        => '&usr',
    password        => '&tok');
end;
/

select credential_name, username, enabled from user_credentials where credential_name = 'CRED_RESPALDO';

-- Prueba de acceso al bucket: debe responder sin error (aunque no devuelva ninguna fila)
select object_name, bytes from dbms_cloud.list_objects(
  'CRED_RESPALDO', 'https://objectstorage.&region..oraclecloud.com/n/&namespace/b/&bucket/o/');
