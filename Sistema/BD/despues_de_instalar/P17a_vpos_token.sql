-- Pruebas del paso 24B (extraidas de 24B_1_pkg_vpos_token.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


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

