-- Lista los respaldos del bucket, del mas nuevo al mas viejo. Se ejecuta como ADMIN.
select object_name, bytes, created
  from dbms_cloud.list_objects(
         'CRED_RESPALDO', 'https://objectstorage.&region..oraclecloud.com/n/&namespace/b/&bucket/o/')
 order by created desc;
