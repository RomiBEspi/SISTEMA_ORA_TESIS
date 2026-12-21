-- Paso 18: restringe PKG_SECRETO.DESCIFRAR al adaptador de Bancard (paso 26E_1). Ejecutar como AGUA_SECRETOS_PRUEBA, despues del 17.
-- 26E_1 (corregido): restringe PKG_SECRETO.DESCIFRAR para que solo el adaptador de Bancard (AGUATERA_PRUEBA.PKG_VPOS_ADAPTADOR) pueda llamarlo.
-- Cualquier otro codigo de AGUATERA_PRUEBA recibe PLS-00904 al compilar. CIFRAR queda abierto (no revela nada y hace falta para cargar claves).
-- La clausula ACCESSIBLE BY debe estar igual en la especificacion y en el cuerpo: por eso se recrean los dos (el cuerpo no cambia).
-- Ejecutar como AGUA_SECRETOS_PRUEBA:  connect agua_secretos_prueba@oracloudatp_tp
-- Si algo saliera mal, volver al estado anterior ejecutando 24C_2_secretos_paquete.sql (es repetible: no cambia la llave maestra).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_secreto as
  -- Cifra un texto (por ejemplo la clave privada de Bancard). Devuelve vector inicial + texto cifrado
  function cifrar(p_texto in varchar2) return raw;
  -- Descifra lo que devolvio cifrar. Solo lo puede llamar el adaptador de Bancard
  function descifrar(p_cifrado in raw) return varchar2
    accessible by (aguatera_prueba.pkg_vpos_adaptador);
end pkg_secreto;
/
show errors

create or replace package body pkg_secreto as
  c_tipo constant pls_integer := dbms_crypto.encrypt_aes256 + dbms_crypto.chain_cbc + dbms_crypto.pad_pkcs5;

  function llave return raw is
    v_llave raw(32);
  begin
    select llave into v_llave from llave_maestra where id = 1;
    return v_llave;
  exception
    when no_data_found then
      raise_application_error(-20150, 'La llave maestra no existe');
  end;

  function cifrar(p_texto in varchar2) return raw is
    v_iv raw(16) := dbms_crypto.randombytes(16);
  begin
    if p_texto is null then
      raise_application_error(-20151, 'No hay texto para cifrar');
    end if;
    return utl_raw.concat(v_iv,
             dbms_crypto.encrypt(utl_i18n.string_to_raw(p_texto, 'AL32UTF8'), c_tipo, llave, v_iv));
  end;

  function descifrar(p_cifrado in raw) return varchar2
    accessible by (aguatera_prueba.pkg_vpos_adaptador) is
    v_largo pls_integer := nvl(utl_raw.length(p_cifrado), 0);
    v_iv    raw(16);
  begin
    if v_largo < 32 or mod(v_largo, 16) <> 0 then
      raise_application_error(-20152, 'El dato cifrado no es valido');
    end if;
    v_iv := utl_raw.substr(p_cifrado, 1, 16);
    return utl_i18n.raw_to_char(
             dbms_crypto.decrypt(utl_raw.substr(p_cifrado, 17), c_tipo, llave, v_iv), 'AL32UTF8');
  exception
    when others then
      if sqlcode = -20152 or sqlcode = -20150 then
        raise;
      end if;
      raise_application_error(-20152, 'El dato cifrado no es valido o la llave no corresponde');
  end;
end pkg_secreto;
/
show errors

grant execute on pkg_secreto to aguatera_prueba;

prompt === Verificacion: ambas unidades VALID ===
select object_type, object_name, status from user_objects where object_name = 'PKG_SECRETO' order by object_type;

declare
  v_n number;
begin
  select count(*) into v_n from user_objects where object_name = 'PKG_SECRETO' and status = 'VALID';
  dbms_output.put_line(case when v_n = 2 then 'OK     especificacion y cuerpo validos' else 'FALLO  hay unidades invalidas: ver "show errors" arriba' end);
  select count(*) into v_n from user_tab_privs where table_name = 'PKG_SECRETO' and grantee = 'AGUATERA_PRUEBA' and privilege = 'EXECUTE';
  dbms_output.put_line(case when v_n = 1 then 'OK     AGUATERA_PRUEBA conserva EXECUTE sobre el paquete (cifrar)' else 'FALLO  se perdio el permiso de AGUATERA_PRUEBA' end);
end;
/

