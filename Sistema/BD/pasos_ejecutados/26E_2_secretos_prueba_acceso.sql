-- 26E_2: comprueba desde AGUATERA que descifrar ya no se puede llamar directamente y que el adaptador sigue compilando.
-- Ejecutar como AGUATERA:  connect aguatera@oracloudatp_tp
set serveroutput on size unlimited
set verify off
set define off

declare
  v_cifrado raw(512);
  v_texto   varchar2(400);
  v_n       number;
begin
  -- 1. cifrar sigue disponible
  v_cifrado := agua_secretos.pkg_secreto.cifrar('ClavePrivadaDePrueba0123456789ABCDEFGH');
  dbms_output.put_line('OK     cifrar sigue disponible desde AGUATERA (' || utl_raw.length(v_cifrado) || ' bytes)');

  -- 2. descifrar directo debe fallar al compilar (PLS-00904)
  begin
    execute immediate 'declare v_x varchar2(100); begin v_x := agua_secretos.pkg_secreto.descifrar(hextoraw(''00'')); end;';
    dbms_output.put_line('FALLO  descifrar se pudo llamar directamente');
  exception
    when others then
      v_texto := sqlerrm;
      dbms_output.put_line(case when v_texto like '%PLS-00904%' then 'OK     ' else 'FALLO  ' end
                           || 'descifrar directo rechazado: ' || substr(v_texto, 1, 150));
  end;

  -- 3. el adaptador recompila sin errores
  execute immediate 'alter package pkg_vpos_adaptador compile body';
  select count(*) into v_n from user_errors where name = 'PKG_VPOS_ADAPTADOR';
  dbms_output.put_line(case when v_n = 0 then 'OK     el adaptador compila (puede llamar a descifrar)' else 'FALLO  el adaptador tiene errores' end);
end;
/
