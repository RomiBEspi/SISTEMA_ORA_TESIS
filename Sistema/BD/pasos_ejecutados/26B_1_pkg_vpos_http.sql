-- 26B_1: PKG_VPOS_HTTP: capa de transporte HTTPS (UTL_HTTP). Solo envia y recibe: no conoce pedidos ni pagos.
--   - enviar(metodo, url, cuerpo) devuelve el codigo HTTP y el cuerpo de la respuesta (aun con 4xx/5xx, porque
--     Bancard explica el error en el cuerpo JSON).
--   - Solo https:// y solo GET/POST. Tiempo maximo de espera: 25 segundos (Bancard pide responder en 30).
--   - Modo simulado (solo en la sesion actual) para probar el adaptador sin llamar a Bancard:
--     simular_respuesta / simular_error encolan respuestas; ultimo_metodo / ultima_url / ultimo_cuerpo
--     dicen que se "envio". apagar_simulacion vuelve al modo real.
-- Errores propios: ORA-20142 fallo de transporte, ORA-20143 uso invalido o simulacion sin respuestas.
-- No registra nada: el adaptador deja la traza en evento_pago (sin claves privadas).
-- Ejecutar como AGUATERA.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

create or replace package pkg_vpos_http as
  procedure enviar(
    p_metodo      in  varchar2,
    p_url         in  varchar2,
    p_cuerpo      in  clob,
    p_http_status out number,
    p_respuesta   out clob);

  procedure simular_respuesta(p_http_status in number, p_cuerpo in clob);
  procedure simular_error(p_mensaje in varchar2);
  procedure apagar_simulacion;
  function  simulacion_activa return varchar2;
  function  ultimo_metodo return varchar2;
  function  ultima_url return varchar2;
  function  ultimo_cuerpo return clob;
end pkg_vpos_http;
/
show errors

create or replace package body pkg_vpos_http as
  c_timeout_seg constant number := 25;
  c_trozo       constant pls_integer := 2000;   -- caracteres por trozo (hasta 8000 bytes en UTF-8)

  type t_item is record (es_error boolean, http_status number, cuerpo clob, mensaje varchar2(500));
  type t_cola is table of t_item index by pls_integer;
  g_cola     t_cola;
  g_primero  pls_integer := 1;
  g_ultimo   pls_integer := 0;
  g_simulado boolean := false;

  g_metodo varchar2(10);
  g_url    varchar2(2000);
  g_cuerpo clob;

  procedure simular_respuesta(p_http_status in number, p_cuerpo in clob) is
    v_item t_item;
  begin
    v_item.es_error    := false;
    v_item.http_status := p_http_status;
    v_item.cuerpo      := p_cuerpo;
    g_ultimo := g_ultimo + 1;
    g_cola(g_ultimo) := v_item;
    g_simulado := true;
  end simular_respuesta;

  procedure simular_error(p_mensaje in varchar2) is
    v_item t_item;
  begin
    v_item.es_error := true;
    v_item.mensaje  := substr(p_mensaje, 1, 500);
    g_ultimo := g_ultimo + 1;
    g_cola(g_ultimo) := v_item;
    g_simulado := true;
  end simular_error;

  procedure apagar_simulacion is
  begin
    g_cola.delete;
    g_primero  := 1;
    g_ultimo   := 0;
    g_simulado := false;
    g_metodo := null; g_url := null; g_cuerpo := null;
  end apagar_simulacion;

  function simulacion_activa return varchar2 is
  begin
    return case when g_simulado then 'S' else 'N' end;
  end simulacion_activa;

  function ultimo_metodo return varchar2 is begin return g_metodo; end ultimo_metodo;
  function ultima_url    return varchar2 is begin return g_url;    end ultima_url;
  function ultimo_cuerpo return clob     is begin return g_cuerpo; end ultimo_cuerpo;

  procedure enviar(
    p_metodo      in  varchar2,
    p_url         in  varchar2,
    p_cuerpo      in  clob,
    p_http_status out number,
    p_respuesta   out clob)
  is
    v_metodo varchar2(10) := upper(trim(p_metodo));
    v_req    utl_http.req;
    v_resp   utl_http.resp;
    v_abierta boolean := false;
    v_bytes  number := 0;
    v_largo  number := 0;
    v_pos    number;
    v_trozo  varchar2(8000);
    v_buf    varchar2(4000);
    v_item   t_item;
  begin
    if v_metodo is null or v_metodo not in ('GET', 'POST') then
      raise_application_error(-20143, 'Metodo HTTP no permitido (solo GET o POST)');
    end if;
    if p_url is null or lower(substr(p_url, 1, 8)) <> 'https://' then
      raise_application_error(-20143, 'Solo se permiten direcciones https://');
    end if;

    g_metodo := v_metodo;
    g_url    := substr(p_url, 1, 2000);
    g_cuerpo := p_cuerpo;
    p_http_status := null;
    p_respuesta   := null;

    -- Modo simulado: toma la proxima respuesta encolada
    if g_simulado then
      if g_primero > g_ultimo then
        raise_application_error(-20143, 'Simulacion activa sin respuestas en cola');
      end if;
      v_item := g_cola(g_primero);
      g_cola.delete(g_primero);
      g_primero := g_primero + 1;
      if v_item.es_error then
        raise_application_error(-20142, 'Fallo de transporte HTTP: ' || v_item.mensaje);
      end if;
      p_http_status := v_item.http_status;
      p_respuesta   := v_item.cuerpo;
      return;
    end if;

    -- Modo real
    begin
      utl_http.set_transfer_timeout(c_timeout_seg);
      utl_http.set_response_error_check(false);   -- 4xx/5xx no son excepcion: el cuerpo explica el error
      utl_http.set_body_charset('UTF-8');
      v_req := utl_http.begin_request(p_url, v_metodo, 'HTTP/1.1');
      v_abierta := true;
      utl_http.set_header(v_req, 'Accept', 'application/json');
      utl_http.set_header(v_req, 'User-Agent', 'Aguatera/1.0');

      if v_metodo = 'POST' then
        v_largo := nvl(dbms_lob.getlength(p_cuerpo), 0);
        v_pos := 1;
        while v_pos <= v_largo loop
          v_trozo := dbms_lob.substr(p_cuerpo, c_trozo, v_pos);
          v_bytes := v_bytes + lengthb(v_trozo);
          v_pos   := v_pos + c_trozo;
        end loop;
        utl_http.set_header(v_req, 'Content-Type', 'application/json; charset=UTF-8');
        utl_http.set_header(v_req, 'Content-Length', to_char(v_bytes));
        v_pos := 1;
        while v_pos <= v_largo loop
          v_trozo := dbms_lob.substr(p_cuerpo, c_trozo, v_pos);
          utl_http.write_raw(v_req, utl_raw.cast_to_raw(v_trozo));
          v_pos := v_pos + c_trozo;
        end loop;
      end if;

      v_resp := utl_http.get_response(v_req);
      p_http_status := v_resp.status_code;
      dbms_lob.createtemporary(p_respuesta, true);
      begin
        loop
          utl_http.read_text(v_resp, v_buf, 4000);
          dbms_lob.writeappend(p_respuesta, length(v_buf), v_buf);
        end loop;
      exception
        when utl_http.end_of_body then
          null;
      end;
      utl_http.end_response(v_resp);
    exception
      when others then
        declare
          v_msg varchar2(400) := substr(sqlerrm, 1, 300);
        begin
          if v_abierta then
            begin utl_http.end_request(v_req); exception when others then null; end;
          end if;
          raise_application_error(-20142, 'Fallo de transporte HTTP: ' || v_msg);
        end;
    end;
  end enviar;
end pkg_vpos_http;
/
show errors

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
