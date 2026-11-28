-- 24B_1: PKG_VPOS_TOKEN. Calculo y verificacion de los tokens md5 de Bancard vPOS (guia 1.25.1, seccion Token).
-- Es codigo puro: no lee ni cambia tablas y no guarda la clave privada (la recibe como parametro).
--   single_buy         md5(clave_privada + shop_process_id + monto + moneda)
--   confirm            md5(clave_privada + shop_process_id + "confirm" + monto + moneda)
--   get_confirmation   md5(clave_privada + shop_process_id + "get_confirmation")
--   rollback           md5(clave_privada + shop_process_id + "rollback" + "0.00")
-- El monto va como texto con dos decimales y punto (10330.00). Usa STANDARD_HASH, que no necesita permisos.
-- Errores propios: ORA-20140 (clave vacia), ORA-20141 (dato invalido).
-- Los valores esperados de las pruebas se calcularon aparte con md5 de Python.
-- Ejecutar como AGUATERA.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_vpos_token as
  -- 10330 -> '10330.00'
  function monto_texto(p_monto in number) return varchar2;
  function single_buy(p_clave_privada in varchar2, p_shop_process_id in number, p_monto in number,
                      p_moneda in varchar2 default 'PYG') return varchar2;
  function confirmacion(p_clave_privada in varchar2, p_shop_process_id in number, p_monto_texto in varchar2,
                        p_moneda in varchar2 default 'PYG') return varchar2;
  function get_confirmation(p_clave_privada in varchar2, p_shop_process_id in number) return varchar2;
  function rollback_pedido(p_clave_privada in varchar2, p_shop_process_id in number) return varchar2;
  -- 'S' si el token recibido de Bancard coincide con el calculado; el monto se usa tal como llego (texto)
  function token_confirmacion_valido(p_clave_privada in varchar2, p_shop_process_id in number,
                                     p_monto_texto in varchar2, p_moneda in varchar2,
                                     p_token_recibido in varchar2) return varchar2;
end pkg_vpos_token;
/

create or replace package body pkg_vpos_token as

  function md5_hex(p_texto in varchar2) return varchar2 is
    v_hash varchar2(64);
  begin
    -- STANDARD_HASH es una funcion de SQL: no se puede llamar directo desde PL/SQL
    select lower(rawtohex(standard_hash(p_texto, 'MD5'))) into v_hash from dual;
    return v_hash;
  end;

  procedure validar(p_clave in varchar2, p_shop in number) is
  begin
    if trim(p_clave) is null then
      raise_application_error(-20140, 'La clave privada del comercio esta vacia');
    end if;
    if p_shop is null or p_shop <= 0 or p_shop <> trunc(p_shop) or length(to_char(p_shop, 'TM')) > 15 then
      raise_application_error(-20141, 'shop_process_id debe ser un entero positivo de hasta 15 digitos');
    end if;
  end;

  function monto_texto(p_monto in number) return varchar2 is
  begin
    if p_monto is null or p_monto < 0 then
      raise_application_error(-20141, 'El monto debe ser un numero mayor o igual que cero');
    end if;
    return to_char(p_monto, 'FM999999999999990.00', 'NLS_NUMERIC_CHARACTERS=''.,''');
  end;

  function single_buy(p_clave_privada in varchar2, p_shop_process_id in number, p_monto in number,
                      p_moneda in varchar2 default 'PYG') return varchar2 is
  begin
    validar(p_clave_privada, p_shop_process_id);
    return md5_hex(p_clave_privada || to_char(p_shop_process_id, 'TM') || monto_texto(p_monto) || p_moneda);
  end;

  function confirmacion(p_clave_privada in varchar2, p_shop_process_id in number, p_monto_texto in varchar2,
                        p_moneda in varchar2 default 'PYG') return varchar2 is
  begin
    validar(p_clave_privada, p_shop_process_id);
    return md5_hex(p_clave_privada || to_char(p_shop_process_id, 'TM') || 'confirm' || p_monto_texto || p_moneda);
  end;

  function get_confirmation(p_clave_privada in varchar2, p_shop_process_id in number) return varchar2 is
  begin
    validar(p_clave_privada, p_shop_process_id);
    return md5_hex(p_clave_privada || to_char(p_shop_process_id, 'TM') || 'get_confirmation');
  end;

  function rollback_pedido(p_clave_privada in varchar2, p_shop_process_id in number) return varchar2 is
  begin
    validar(p_clave_privada, p_shop_process_id);
    return md5_hex(p_clave_privada || to_char(p_shop_process_id, 'TM') || 'rollback' || '0.00');
  end;

  function token_confirmacion_valido(p_clave_privada in varchar2, p_shop_process_id in number,
                                     p_monto_texto in varchar2, p_moneda in varchar2,
                                     p_token_recibido in varchar2) return varchar2 is
  begin
    if trim(p_token_recibido) is null or p_monto_texto is null or p_moneda is null then
      return 'N';
    end if;
    return case when lower(trim(p_token_recibido)) =
                     confirmacion(p_clave_privada, p_shop_process_id, p_monto_texto, p_moneda)
                then 'S' else 'N' end;
  exception
    when others then
      return 'N';
  end;
end pkg_vpos_token;
/

show errors

declare
  c_clave constant varchar2(40) := 'AbCdEfGhIjKlMnOpQrStUvWxYz0123456789T1ab';
  v_total number := 0;
  v_bien  number := 0;
  v_texto varchar2(300);

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_bien := v_bien + 1;
      dbms_output.put_line('OK     ' || rpad(p_nombre, 70) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    else
      dbms_output.put_line('FALLO  ' || rpad(p_nombre, 70) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    end if;
  end;

  function error_de(p_bloque varchar2) return varchar2 is
  begin
    execute immediate p_bloque;
    return 'SIN ERROR';
  exception
    when others then
      return sqlerrm;
  end;
begin
  verificar('T1 monto 10330 -> 10330.00', pkg_vpos_token.monto_texto(10330) = '10330.00', pkg_vpos_token.monto_texto(10330));
  verificar('T1 monto 0 -> 0.00 y 5 -> 5.00',
            pkg_vpos_token.monto_texto(0) = '0.00' and pkg_vpos_token.monto_texto(5) = '5.00');
  v_texto := pkg_vpos_token.single_buy(c_clave, 54322, 10330);
  verificar('T2 token single_buy', v_texto = 'bb068a41351e36cc99146612f6a86fd6', v_texto);
  v_texto := pkg_vpos_token.confirmacion(c_clave, 54322, '10330.00', 'PYG');
  verificar('T3 token de confirmacion', v_texto = 'b344ae523da7b15ba7996c9a1bbc100f', v_texto);
  v_texto := pkg_vpos_token.get_confirmation(c_clave, 54322);
  verificar('T4 token get_confirmation', v_texto = '03e2460d6ed54d49dcef459e2d560231', v_texto);
  v_texto := pkg_vpos_token.rollback_pedido(c_clave, 54322);
  verificar('T5 token rollback (monto fijo 0.00)', v_texto = '772daec4e279350fbfee7c2628a49a13', v_texto);
  verificar('T6 token recibido correcto, en mayusculas, es valido',
            pkg_vpos_token.token_confirmacion_valido(c_clave, 54322, '10330.00', 'PYG', upper('b344ae523da7b15ba7996c9a1bbc100f')) = 'S');
  verificar('T7 token con otro monto es invalido',
            pkg_vpos_token.token_confirmacion_valido(c_clave, 54322, '10331.00', 'PYG', 'b344ae523da7b15ba7996c9a1bbc100f') = 'N');
  verificar('T7 token con otra clave es invalido',
            pkg_vpos_token.token_confirmacion_valido('OTRA' || substr(c_clave, 5), 54322, '10330.00', 'PYG', 'b344ae523da7b15ba7996c9a1bbc100f') = 'N');
  verificar('T7 token vacio es invalido',
            pkg_vpos_token.token_confirmacion_valido(c_clave, 54322, '10330.00', 'PYG', null) = 'N');
  v_texto := error_de('declare v varchar2(40); begin v := pkg_vpos_token.single_buy(null, 1, 100); end;');
  verificar('T8 clave vacia rechazada (20140)', v_texto like '%ORA-20140%', v_texto);
  v_texto := error_de('declare v varchar2(40); begin v := pkg_vpos_token.single_buy(''x'', 0, 100); end;');
  verificar('T8 shop_process_id invalido rechazado (20141)', v_texto like '%ORA-20141%', v_texto);
  v_texto := error_de('declare v varchar2(40); begin v := pkg_vpos_token.single_buy(''x'', 1, -5); end;');
  verificar('T8 monto negativo rechazado (20141)', v_texto like '%ORA-20141%', v_texto);
  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
end;
/
