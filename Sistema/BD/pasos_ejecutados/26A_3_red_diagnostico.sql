-- 26A_3: diagnostico de red HTTPS desde AGUATERA. Compara un sitio publico cualquiera con el de Bancard
-- y muestra el error detallado de UTL_HTTP. Solo hace GET a la raiz, no envia datos.
-- Ejecutar como AGUATERA.
set serveroutput on size unlimited
set verify off
set define off

declare
  procedure probar(p_url varchar2) is
    v_req  utl_http.req;
    v_resp utl_http.resp;
  begin
    utl_http.set_transfer_timeout(20);
    v_req  := utl_http.begin_request(p_url, 'GET', 'HTTP/1.1');
    v_resp := utl_http.get_response(v_req);
    dbms_output.put_line('OK     ' || rpad(p_url, 36) || ' [HTTP ' || v_resp.status_code || ']');
    utl_http.end_response(v_resp);
  exception
    when others then
      dbms_output.put_line('FALLO  ' || rpad(p_url, 36) || ' ' || substr(sqlerrm, 1, 60));
      dbms_output.put_line('       detalle: ' || utl_http.get_detailed_sqlcode || ' ' || substr(utl_http.get_detailed_sqlerrm, 1, 200));
  end;
begin
  probar('https://example.com/');
  probar('https://www.oracle.com/');
  probar('https://vpos.infonet.com.py/');
end;
/

prompt === Resolucion de nombres (DNS) ===
declare
  procedure resolver(p_host varchar2) is
  begin
    dbms_output.put_line('OK     ' || rpad(p_host, 28) || ' -> ' || utl_inaddr.get_host_address(p_host));
  exception
    when others then
      dbms_output.put_line('FALLO  ' || rpad(p_host, 28) || ' ' || substr(sqlerrm, 1, 120));
  end;
begin
  resolver('example.com');
  resolver('vpos.infonet.com.py');
end;
/
