-- Paso 16: llave maestra y paquete PKG_SECRETO (paso 24C_2). Ejecutar como AGUA_SECRETOS_PRUEBA.
-- Va despues del 15. La llave se crea una sola vez; el acceso a DESCIFRAR se restringe en el 18.
-- 24C_2: llave maestra y funciones de cifrado (AES-256, modo CBC, con vector inicial aleatorio por cada cifrado).
-- Ejecutar como AGUA_SECRETOS_PRUEBA (connect agua_secretos_prueba@oracloudatp_tp). Es repetible: la llave se crea una sola vez
-- y NO se vuelve a generar (si se perdiera o cambiara, las claves ya cifradas no se podrian leer).
-- AGUATERA_PRUEBA solo recibe EXECUTE sobre el paquete: no puede leer la tabla de la llave.
-- Salida del cifrado: 16 bytes de vector inicial + texto cifrado. Errores propios: ORA-20150 .. ORA-20152.
-- Mas adelante se restringira con ACCESSIBLE BY para que solo el adaptador de Bancard pueda descifrar.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_existe number;
begin
  select count(*) into v_existe from user_tables where table_name = 'LLAVE_MAESTRA';
  if v_existe = 0 then
    execute immediate 'create table llave_maestra (
                         id     number(1) primary key check (id = 1),
                         llave  raw(32) not null,
                         fecha  timestamp default systimestamp not null)';
  end if;
  execute immediate 'insert into llave_maestra (id, llave) select 1, dbms_crypto.randombytes(32) from dual
                      where not exists (select 1 from llave_maestra where id = 1)';
  commit;
end;
/

create or replace package pkg_secreto as
  -- Cifra un texto (por ejemplo la clave privada de Bancard). Devuelve vector inicial + texto cifrado
  function cifrar(p_texto in varchar2) return raw;
  -- Descifra lo que devolvio cifrar
  function descifrar(p_cifrado in raw) return varchar2;
end pkg_secreto;
/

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

  function descifrar(p_cifrado in raw) return varchar2 is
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

declare
  c_texto constant varchar2(40) := 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789T1ab';
  v_total number := 0;
  v_bien  number := 0;
  v_a     raw(512);
  v_b     raw(512);
  v_texto varchar2(300);
  v_n     number;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_bien := v_bien + 1;
      dbms_output.put_line('OK     ' || rpad(p_nombre, 66) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    else
      dbms_output.put_line('FALLO  ' || rpad(p_nombre, 66) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    end if;
  end;
begin
  select count(*) into v_n from llave_maestra where id = 1 and utl_raw.length(llave) = 32;
  verificar('S1 la llave maestra existe y mide 32 bytes', v_n = 1, to_char(v_n));
  v_a := pkg_secreto.cifrar(c_texto);
  verificar('S2 cifrar cabe en RAW(512) y no deja el texto a la vista',
            utl_raw.length(v_a) = 64 and rawtohex(v_a) not like '%'||rawtohex(utl_raw.cast_to_raw('AbCdEf'))||'%',
            utl_raw.length(v_a) || ' bytes');
  verificar('S3 descifrar devuelve el texto original', pkg_secreto.descifrar(v_a) = c_texto);
  v_b := pkg_secreto.cifrar(c_texto);
  verificar('S4 cifrar dos veces el mismo texto da resultados distintos', v_a <> v_b);
  verificar('S4 los dos se descifran igual', pkg_secreto.descifrar(v_b) = c_texto);
  verificar('S5 texto con tildes y simbolos vuelve igual',
            pkg_secreto.descifrar(pkg_secreto.cifrar('clave-ñandú_ÁÉ#9')) = 'clave-ñandú_ÁÉ#9');
  begin
    v_a := pkg_secreto.cifrar(null);
    verificar('S6 cifrar vacio rechazado (20151)', false, 'no fallo');
  exception when others then
    verificar('S6 cifrar vacio rechazado (20151)', sqlcode = -20151, sqlerrm);
  end;
  begin
    v_texto := pkg_secreto.descifrar(utl_raw.substr(pkg_secreto.cifrar(c_texto), 1, 40));
    verificar('S7 dato cifrado cortado rechazado (20152)', false, 'no fallo');
  exception when others then
    verificar('S7 dato cifrado cortado rechazado (20152)', sqlcode = -20152, sqlerrm);
  end;
  begin
    v_texto := pkg_secreto.descifrar(null);
    verificar('S7 dato nulo rechazado (20152)', false, 'no fallo');
  exception when others then
    verificar('S7 dato nulo rechazado (20152)', sqlcode = -20152, sqlerrm);
  end;
  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
end;
/

prompt === Verificacion: AGUATERA_PRUEBA recibio EXECUTE sobre el paquete ===
select table_name, grantee, privilege from user_tab_privs_made where grantee = 'AGUATERA_PRUEBA';

