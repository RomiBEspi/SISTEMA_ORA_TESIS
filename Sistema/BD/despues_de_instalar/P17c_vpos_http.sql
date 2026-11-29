-- Pruebas del paso 26B (extraidas de 26B_1_pkg_vpos_http.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


-- ---------------------------------------------------------------------
-- Pruebas (no tocan datos). La ultima hace un GET real a la raiz del servidor de Bancard.
-- ---------------------------------------------------------------------
declare
  v_st    number;
  v_resp  clob;
  v_txt   varchar2(400);
  v_total number := 0;
  v_bien  number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_bien := v_bien + 1;
      dbms_output.put_line('OK     ' || rpad(p_nombre, 78) || nvl2(p_detalle, ' [' || substr(p_detalle, 1, 80) || ']', ''));
    else
      dbms_output.put_line('FALLO  ' || rpad(p_nombre, 78) || nvl2(p_detalle, ' [' || substr(p_detalle, 1, 200) || ']', ''));
    end if;
  end;

  function intentar(p_metodo varchar2, p_url varchar2) return varchar2 is
    v_s number; v_r clob;
  begin
    pkg_vpos_http.enviar(p_metodo, p_url, null, v_s, v_r);
    return 'SIN ERROR';
  exception
    when others then
      return sqlerrm;
  end;
begin
  pkg_vpos_http.apagar_simulacion;
  verificar('H1 sin simulacion el modo es real', pkg_vpos_http.simulacion_activa = 'N');

  -- H2: respuesta simulada y registro de lo enviado
  pkg_vpos_http.simular_respuesta(200, '{"status":"success"}');
  pkg_vpos_http.enviar('post', 'https://bancard.invalid/vpos/api/0.3/single_buy', '{"a":"b"}', v_st, v_resp);
  verificar('H2 devuelve el codigo y el cuerpo simulados', v_st = 200 and v_resp = '{"status":"success"}', v_st || ' ' || v_resp);
  verificar('H2 registra metodo, url y cuerpo enviados',
            pkg_vpos_http.ultimo_metodo = 'POST'
            and pkg_vpos_http.ultima_url = 'https://bancard.invalid/vpos/api/0.3/single_buy'
            and pkg_vpos_http.ultimo_cuerpo = '{"a":"b"}');

  -- H3: orden de la cola y codigos de error HTTP con cuerpo
  pkg_vpos_http.simular_respuesta(200, 'uno');
  pkg_vpos_http.simular_respuesta(403, '{"status":"error"}');
  pkg_vpos_http.enviar('GET', 'https://bancard.invalid/a', null, v_st, v_resp);
  verificar('H3 la primera respuesta encolada sale primero', v_st = 200 and v_resp = 'uno', v_st || ' ' || v_resp);
  pkg_vpos_http.enviar('GET', 'https://bancard.invalid/b', null, v_st, v_resp);
  verificar('H3 un 403 llega con su cuerpo, sin excepcion', v_st = 403 and v_resp = '{"status":"error"}', v_st || ' ' || v_resp);

  -- H4: cola vacia con simulacion activa
  v_txt := intentar('GET', 'https://bancard.invalid/c');
  verificar('H4 simulacion sin respuestas en cola rechazada (20143)', v_txt like '%ORA-20143%', v_txt);

  -- H5: error de transporte simulado
  pkg_vpos_http.simular_error('timeout');
  v_txt := intentar('POST', 'https://bancard.invalid/d');
  verificar('H5 error de transporte simulado (20142)', v_txt like '%ORA-20142%timeout%', v_txt);

  -- H6: validaciones (aplican tambien en modo real)
  v_txt := intentar('POST', 'http://vpos.infonet.com.py/x');
  verificar('H6 una direccion http:// se rechaza (20143)', v_txt like '%ORA-20143%', v_txt);
  v_txt := intentar('DELETE', 'https://bancard.invalid/x');
  verificar('H6 un metodo distinto de GET/POST se rechaza (20143)', v_txt like '%ORA-20143%', v_txt);
  v_txt := intentar('GET', null);
  verificar('H6 sin direccion se rechaza (20143)', v_txt like '%ORA-20143%', v_txt);

  -- H7: apagar y comprobar con una llamada real inofensiva
  pkg_vpos_http.apagar_simulacion;
  verificar('H7 al apagar vuelve al modo real y se borra lo registrado',
            pkg_vpos_http.simulacion_activa = 'N' and pkg_vpos_http.ultima_url is null);
  pkg_vpos_http.enviar('GET', 'https://vpos.infonet.com.py/', null, v_st, v_resp);
  verificar('H7 GET real a vpos.infonet.com.py responde HTTP (404 en la raiz)', v_st = 404, to_char(v_st));

  -- H8: fallo real: host no autorizado por la ACL
  v_txt := intentar('GET', 'https://example.com/');
  verificar('H8 un host no autorizado falla como transporte (20142)', v_txt like '%ORA-20142%', v_txt);

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  pkg_vpos_http.apagar_simulacion;
end;
/

