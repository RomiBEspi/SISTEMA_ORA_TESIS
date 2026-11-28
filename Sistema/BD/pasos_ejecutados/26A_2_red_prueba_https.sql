-- 26A_2: prueba de alcance HTTPS desde AGUATERA (solo un GET a la raiz; no envia ningun dato).
-- Cualquier codigo HTTP (200, 301, 403, 404...) significa que la red y el certificado funcionan.
-- Ejecutar como AGUATERA:  connect aguatera@oracloudatp_tp
set serveroutput on size unlimited
set verify off
set define off

declare
  v_req  utl_http.req;
  v_resp utl_http.resp;
begin
  utl_http.set_transfer_timeout(20);
  v_req  := utl_http.begin_request('https://vpos.infonet.com.py/', 'GET', 'HTTP/1.1');
  v_resp := utl_http.get_response(v_req);
  dbms_output.put_line('OK     alcance HTTPS a vpos.infonet.com.py:443 [HTTP ' || v_resp.status_code || ']');
  utl_http.end_response(v_resp);
exception
  when others then
    dbms_output.put_line('FALLO  ' || substr(sqlerrm, 1, 300));
end;
/
