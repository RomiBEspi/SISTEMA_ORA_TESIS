-- Pruebas del paso 26D (extraidas de 26D_1_pkg_pago_online_v4.sql; el paquete ya lo crean los scripts 14 y 17). Ejecutar como AGUATERA. Todo se deshace al final.
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on


-- ---------------------------------------------------------------------
-- Pruebas con el simulador (conexion PYT-034). Todo se deshace al final.
-- ---------------------------------------------------------------------
declare
  v_id_empresa  number;
  v_id_config   number;
  v_id_conexion number;
  v_a number; v_b number; v_c number; v_d number;
  v_res         varchar2(30);
  v_n           number;
  v_n2          number;
  v_texto       varchar2(300);
  v_bloqueada   boolean := false;
  v_pagos_antes number;
  v_pedidos_antes number;
  v_total number := 0;
  v_bien  number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_bien := v_bien + 1;
      dbms_output.put_line('OK     ' || rpad(p_nombre, 78) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    else
      dbms_output.put_line('FALLO  ' || rpad(p_nombre, 78) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    end if;
  end;

  function estado_pedido(p_id number) return varchar2 is
    v_e pedido_pago.estado%type;
  begin
    select estado into v_e from pedido_pago where id_pedido = p_id;
    return v_e;
  end;

  function conciliaciones return number is
    v_k number;
  begin
    select count(*) into v_k from pago_conciliacion where id_empresa = v_id_empresa;
    return v_k;
  end;

  procedure confirmar(p_pedido number, p_response varchar2, p_codigo varchar2, p_monto number,
                      p_moneda varchar2 default 'PYG', p_token varchar2 default 'S',
                      p_descripcion varchar2 default null, p_config number default null,
                      p_res out varchar2) is
  begin
    pkg_pago_online.recibir_confirmacion(
      p_id_config => nvl(p_config, v_id_config), p_shop_process_id => p_pedido,
      p_response => p_response, p_codigo_respuesta => p_codigo, p_monto_gs => p_monto,
      p_moneda => p_moneda, p_codigo_autorizacion => case when p_codigo = '00' then 'AUT123' end,
      p_numero_ticket => case when p_codigo = '00' then '123456789012345' end,
      p_descripcion_respuesta => p_descripcion, p_tipo_medio => 'credit', p_origen_tarjeta => 'L',
      p_indice_riesgo => 2, p_token_valido => p_token, p_resultado => p_res);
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
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select max(c.id_config) into v_id_config
    from config_pago_empresa c join proveedor_pago p on p.id_proveedor = c.id_proveedor
   where c.id_empresa = v_id_empresa and p.codigo = 'SIMULADOR' and c.estado = 'ACTIVA';
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select count(*) into v_pagos_antes from pago where id_empresa = v_id_empresa;
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;
  dbms_output.put_line('Config simulador: ' || v_id_config || ', conexion PYT-034: ' || v_id_conexion);

  -- P1/P2: pedido y control de pedido abierto
  v_a := pkg_pago_online.crear_pedido(v_id_conexion, 5000, 'Prueba v2 con una descripcion larga', v_id_config);
  verificar('P1 el pedido nace EN_PROCESO', estado_pedido(v_a) = 'EN_PROCESO', estado_pedido(v_a));
  v_texto := error_de('declare v_x number; begin v_x := pkg_pago_online.crear_pedido(' || v_id_conexion || ', 3000, null, ' || v_id_config || '); end;');
  verificar('P2 segundo pedido abierto en la misma conexion rechazado (20134)', v_texto like '%ORA-20134%', v_texto);

  -- P3/P4: confirmacion por shop_process_id (= id_pedido) y repeticion
  confirmar(v_a, 'S', '00', 5000, p_descripcion => 'Transaccion aprobada.', p_res => v_res);
  verificar('P3 confirmacion por shop_process_id aprueba el pedido', v_res = 'APROBADO' and estado_pedido(v_a) = 'APROBADO', v_res);
  select count(*) into v_n from pedido_pago
   where id_pedido = v_a and tipo_medio = 'credit' and origen_tarjeta = 'L' and indice_riesgo = 2
     and codigo_autorizacion = 'AUT123' and descripcion_respuesta = 'Transaccion aprobada.' and id_pago is not null;
  verificar('P3 guarda autorizacion, medio, origen, riesgo y descripcion del proveedor', v_n = 1, to_char(v_n));
  confirmar(v_a, 'S', '00', 5000, p_res => v_res);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'SIM-' || v_a;
  verificar('P4 la confirmacion repetida no cobra de nuevo', v_res = 'YA_PROCESADO' and v_n = 1, v_res || ' / pagos=' || v_n);

  -- P5: simulador sigue funcionando
  v_b := pkg_pago_online.crear_pedido(v_id_conexion, 4000, 'Simulador', v_id_config);
  pkg_pago_online.simular_respuesta(v_b, 'APROBADO', v_res);
  verificar('P5 el simulador aprueba con la nueva firma', v_res = 'APROBADO' and estado_pedido(v_b) = 'APROBADO', v_res);

  -- P6..P10: casos que no deben cambiar el pedido ni perder un cobro
  v_c := pkg_pago_online.crear_pedido(v_id_conexion, 6000, 'Casos raros', v_id_config);
  v_n := conciliaciones;
  confirmar(v_c, 'S', '00', 5000, p_res => v_res);
  verificar('P6 pago aprobado con otro monto va a conciliacion y el pedido sigue abierto',
            v_res = 'CONCILIAR' and estado_pedido(v_c) = 'EN_PROCESO' and conciliaciones = v_n + 1, v_res);
  confirmar(v_c, 'S', '00', 6000, p_moneda => 'USD', p_res => v_res);
  verificar('P7 pago aprobado en otra moneda va a conciliacion (sin duplicar el caso)',
            v_res = 'CONCILIAR' and estado_pedido(v_c) = 'EN_PROCESO' and conciliaciones = v_n + 1, v_res);
  confirmar(v_c, 'N', '00', 6000, p_res => v_res);
  verificar('P8 response=N con codigo 00 (incoherente) no cambia nada', v_res = 'IGNORADO' and estado_pedido(v_c) = 'EN_PROCESO', v_res);
  confirmar(v_c, 'S', '51', 6000, p_res => v_res);
  verificar('P8 response=S con codigo 51 (incoherente) no cambia nada', v_res = 'IGNORADO' and estado_pedido(v_c) = 'EN_PROCESO', v_res);
  confirmar(v_c, 'S', '00', 6000, p_token => 'N', p_res => v_res);
  verificar('P9 token invalido no cambia nada', v_res = 'IGNORADO' and estado_pedido(v_c) = 'EN_PROCESO', v_res);
  confirmar(v_c, 'N', '09', 6000, p_res => v_res);
  verificar('P10 codigo 09 deja el pedido EN_PROCESO', v_res = 'EN_PROCESO' and estado_pedido(v_c) = 'EN_PROCESO', v_res);
  confirmar(999999999, 'S', '00', 7000, p_res => v_res);
  verificar('P11 pago aprobado de un pedido que no existe va a conciliacion', v_res = 'CONCILIAR' and conciliaciones = v_n + 2, v_res);
  select count(*) into v_n2 from pedido_pago where id_pedido = v_c;
  confirmar(v_c, 'N', '51', 6000, p_descripcion => 'NO APROBADA-INSUF.DE FONDOS', p_res => v_res);
  select count(*) into v_n from pedido_pago
   where id_pedido = v_c and estado = 'RECHAZADO' and descripcion_respuesta = 'NO APROBADA-INSUF.DE FONDOS' and id_pago is null;
  verificar('P12 rechazo guarda la descripcion de Bancard y no registra pago', v_res = 'RECHAZADO' and v_n = 1, v_res);
  confirmar(v_c, 'N', '51', 6000, p_res => v_res);
  verificar('P13 el mismo rechazo repetido queda como ya procesado', v_res = 'YA_PROCESADO' and estado_pedido(v_c) = 'RECHAZADO', v_res);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'SIM-' || v_c;
  confirmar(v_c, 'S', '00', 6000, p_res => v_res);
  select count(*) into v_n2 from pago where id_empresa = v_id_empresa and referencia_externa = 'SIM-' || v_c;
  verificar('P13 un pago aprobado sobre un pedido ya rechazado no se registra solo: va a conciliacion',
            v_res = 'CONCILIAR' and v_n2 = v_n and estado_pedido(v_c) = 'RECHAZADO', v_res);

  -- P14: limite de rechazos en 24 horas
  for i in 1 .. 4 loop
    begin
      v_d := pkg_pago_online.crear_pedido(v_id_conexion, 2000, 'Rechazo ' || i, v_id_config);
      pkg_pago_online.simular_respuesta(v_d, 'FONDOS_INSUFICIENTES', v_res);
    exception
      when others then
        if sqlcode = -20135 then
          v_bloqueada := true;
          v_texto := sqlerrm;
          exit;
        else
          raise;
        end if;
    end;
  end loop;
  verificar('P14 con 3 rechazos en 24 horas se bloquea un pedido nuevo (20135)', v_bloqueada, v_texto);

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');

  rollback;

  select count(*) into v_n from pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pagos = ' || v_pagos_antes, v_n = v_pagos_antes, to_char(v_n));
  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
end;
/


-- ---------------------------------------------------------------------
-- Pruebas nuevas: pedidos de un proveedor que no es el simulador (Bancard), marcadores y expiracion
-- ---------------------------------------------------------------------
declare
  v_id_empresa  number;
  v_id_usuario  number;
  v_id_prov     number;
  v_id_cfg_b    number;
  v_id_cfg_sim  number;
  v_ambiente    varchar2(10);
  v_c1 number; v_c2 number; v_c3 number;
  v_a number; v_b number; v_s number; v_x number;
  v_n number;
  v_res varchar2(30);
  v_texto varchar2(300);
  v_pedidos_antes number;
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

  function estado_pedido(p_id number) return varchar2 is
    v_e pedido_pago.estado%type;
  begin
    select estado into v_e from pedido_pago where id_pedido = p_id;
    return v_e;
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
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_prov from proveedor_pago where codigo = 'BANCARD_VPOS';
  select max(c.id_config) into v_id_cfg_sim
    from config_pago_empresa c join proveedor_pago p on p.id_proveedor = c.id_proveedor
   where c.id_empresa = v_id_empresa and p.codigo = 'SIMULADOR' and c.estado = 'ACTIVA';
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;

  -- Configuracion de prueba de Bancard (se deshace). Usa el ambiente que este libre
  select case when exists (select 1 from config_pago_empresa where id_empresa = v_id_empresa
                              and id_proveedor = v_id_prov and ambiente = 'PRUEBA') then 'PRODUCCION' else 'PRUEBA' end
    into v_ambiente from dual;
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, v_ambiente, 'BANCARD-PUB-PRUEBA', 'https://bancard.invalid', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_id_cfg_b;

  select id_conexion into v_c1 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select min(id_conexion), max(id_conexion) into v_c2, v_c3 from conexion
   where id_empresa = v_id_empresa and codigo in ('PYT-001', 'PYT-002');

  -- Q1..Q5: pedido de Bancard
  v_a := pkg_pago_online.crear_pedido(v_c1, 5000, 'Pedido Bancard', v_id_cfg_b);
  select count(*) into v_n from pedido_pago where id_pedido = v_a and estado = 'CREADO' and id_externo is null;
  verificar('Q1 un pedido de Bancard queda CREADO, sin identificador, esperando al adaptador', v_n = 1, estado_pedido(v_a));
  v_texto := error_de('declare v_x number; begin v_x := pkg_pago_online.crear_pedido(' || v_c1 || ', 3000, null, ' || v_id_cfg_b || '); end;');
  verificar('Q2 un pedido CREADO cuenta como abierto (20134)', v_texto like '%ORA-20134%', v_texto);
  v_texto := error_de('begin pkg_pago_online.marcar_en_proceso(' || v_a || ', null); end;');
  verificar('Q3 marcar EN_PROCESO sin process_id rechazado (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.marcar_en_proceso(v_a, 'PROC-ABC123');
  select count(*) into v_n from pedido_pago where id_pedido = v_a and estado = 'EN_PROCESO' and id_externo = 'PROC-ABC123';
  verificar('Q3 marcar EN_PROCESO guarda el process_id', v_n = 1, estado_pedido(v_a));
  v_texto := error_de('begin pkg_pago_online.marcar_en_proceso(' || v_a || ', ''OTRO''); end;');
  verificar('Q4 marcar dos veces rechazado (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.recibir_confirmacion(p_id_config => v_id_cfg_b, p_shop_process_id => v_a, p_response => 'S', p_codigo_respuesta => '00',
                                       p_monto_gs => 5000, p_codigo_autorizacion => 'AUT999', p_resultado => v_res);
  select count(*) into v_n from pago where id_empresa = v_id_empresa and referencia_externa = 'PROC-ABC123' and estado = 'CONFIRMADO';
  verificar('Q5 la confirmacion aprueba y el pago usa el process_id como referencia', v_res = 'APROBADO' and v_n = 1, v_res || '/' || v_n);

  -- Q6: fallo al enviar
  v_b := pkg_pago_online.crear_pedido(v_c1, 2000, 'Fallara', v_id_cfg_b);
  v_texto := error_de('begin pkg_pago_online.marcar_fallido(' || v_b || ', null); end;');
  verificar('Q6 marcar fallido sin motivo rechazado (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.marcar_fallido(v_b, 'Bancard no respondio');
  select count(*) into v_n from evento_pago where id_pedido = v_b and operacion = 'single_buy' and resultado = 'ERROR';
  verificar('Q6 marcar fallido cierra el pedido y deja traza', estado_pedido(v_b) = 'FALLIDO' and v_n = 1, estado_pedido(v_b));
  v_x := pkg_pago_online.crear_pedido(v_c1, 2500, 'Reintento', v_id_cfg_b);
  verificar('Q6 despues de fallar se puede crear otro pedido', estado_pedido(v_x) = 'CREADO');
  pkg_pago_online.marcar_fallido(v_x, 'Cierre de la prueba');

  -- Q7..Q9: expiracion
  v_a := pkg_pago_online.crear_pedido(v_c2, 1000, 'Bancard en proceso', v_id_cfg_b);
  pkg_pago_online.marcar_en_proceso(v_a, 'PROC-VENCIDO');
  v_b := pkg_pago_online.crear_pedido(v_c3, 1000, 'Bancard sin enviar', v_id_cfg_b);
  v_s := pkg_pago_online.crear_pedido(v_c1, 1000, 'Simulador', v_id_cfg_sim);
  update pedido_pago set fecha_limite = systimestamp - interval '1' hour where id_pedido in (v_a, v_b, v_s);
  pkg_pago_online.expirar_pedidos(v_id_empresa, v_n);
  verificar('Q7 un pedido de Bancard EN_PROCESO vencido NO se expira aqui (lo resuelve el adaptador)', estado_pedido(v_a) = 'EN_PROCESO', estado_pedido(v_a));
  verificar('Q8 un pedido de Bancard sin enviar y vencido pasa a FALLIDO', estado_pedido(v_b) = 'FALLIDO', estado_pedido(v_b));
  verificar('Q9 el simulador sigue expirando como antes', estado_pedido(v_s) = 'EXPIRADO', estado_pedido(v_s));

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  rollback;

  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
  select count(*) into v_n from config_pago_empresa where clave_publica = 'BANCARD-PUB-PRUEBA';
  verificar('Pruebas deshechas: la configuracion de prueba ya no esta', v_n = 0, to_char(v_n));
end;
/


-- ---------------------------------------------------------------------
-- Pruebas nuevas (v4): expirar_pedido, conciliar_pago_externo y tipo de reversa
-- ---------------------------------------------------------------------
declare
  v_id_empresa  number;
  v_id_usuario  number;
  v_id_prov     number;
  v_cfg         number;
  v_c1 number; v_c2 number; v_c3 number;
  v_a number; v_b number; v_d number;
  v_n number;
  v_res varchar2(30);
  v_texto varchar2(300);
  v_pedidos_antes number;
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

  function estado_pedido(p_id number) return varchar2 is
    v_e pedido_pago.estado%type;
  begin
    select estado into v_e from pedido_pago where id_pedido = p_id;
    return v_e;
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
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_prov from proveedor_pago where codigo = 'BANCARD_VPOS';
  select count(*) into v_pedidos_antes from pedido_pago where id_empresa = v_id_empresa;

  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_prov, 'PRUEBA', 'BANCARD-PUB-PRUEBA', 'https://bancard.invalid', 'ACTIVA', 'N', v_id_usuario)
    returning id_config into v_cfg;
  select id_conexion into v_c1 from conexion where id_empresa = v_id_empresa and codigo = 'PYT-034';
  select min(id_conexion), max(id_conexion) into v_c2, v_c3 from conexion
   where id_empresa = v_id_empresa and codigo in ('PYT-001', 'PYT-002');

  -- R1: expirar_pedido
  v_a := pkg_pago_online.crear_pedido(v_c1, 5000, 'Para expirar', v_cfg);
  v_texto := error_de('begin pkg_pago_online.expirar_pedido(' || v_a || ', ''motivo''); end;');
  verificar('R1 un pedido CREADO no se expira con expirar_pedido (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.marcar_en_proceso(v_a, 'PROC-R1');
  v_texto := error_de('begin pkg_pago_online.expirar_pedido(' || v_a || ', null); end;');
  verificar('R1 expirar sin motivo rechazado (20132)', v_texto like '%ORA-20132%', v_texto);
  pkg_pago_online.expirar_pedido(v_a, 'Bancard no tiene pago para el pedido');
  select count(*) into v_n from pedido_pago where id_pedido = v_a and estado = 'EXPIRADO' and motivo_cierre like 'Bancard no tiene%' and fecha_respuesta is not null;
  verificar('R1 un pedido EN_PROCESO pasa a EXPIRADO con el motivo', v_n = 1, estado_pedido(v_a));
  v_texto := error_de('begin pkg_pago_online.expirar_pedido(' || v_a || ', ''otra vez''); end;');
  verificar('R1 expirar dos veces rechazado (20132)', v_texto like '%ORA-20132%', v_texto);

  -- R2: conciliacion sin duplicar
  v_b := pkg_pago_online.crear_pedido(v_c2, 7000, 'Cobro sin datos', v_cfg);
  pkg_pago_online.marcar_en_proceso(v_b, 'PROC-R2');
  pkg_pago_online.conciliar_pago_externo(v_b, 'Bancard informa pago confirmado');
  select count(*) into v_n from pago_conciliacion where id_empresa = v_id_empresa and referencia_externa = 'PROC-R2' and monto_gs = 7000;
  verificar('R2 queda en conciliacion con la referencia y el monto del pedido', v_n = 1, to_char(v_n));
  pkg_pago_online.conciliar_pago_externo(v_b, 'Segundo aviso');
  select count(*) into v_n from pago_conciliacion where id_empresa = v_id_empresa and referencia_externa = 'PROC-R2';
  verificar('R2 un segundo aviso no duplica el caso', v_n = 1, to_char(v_n));

  -- R3: tipo de reversa
  v_d := pkg_pago_online.crear_pedido(v_c3, 4000, 'Para revertir', v_cfg);
  pkg_pago_online.marcar_en_proceso(v_d, 'PROC-R3');
  pkg_pago_online.recibir_confirmacion(p_id_config => v_cfg, p_shop_process_id => v_d, p_response => 'S', p_codigo_respuesta => '00',
                                       p_monto_gs => 4000, p_codigo_autorizacion => 'AUT777', p_resultado => v_res);
  verificar('R3 el pedido de prueba quedo APROBADO', v_res = 'APROBADO', v_res);
  v_texto := error_de('begin pkg_pago_online.revertir_pedido(' || v_d || ', ''prueba'', ''INVENTADO''); end;');
  verificar('R3 un tipo de reversa invalido se rechaza (20132)', v_texto like '%ORA-20132%', v_texto);
  verificar('R3 el pedido sigue APROBADO tras el rechazo', estado_pedido(v_d) = 'APROBADO', estado_pedido(v_d));
  pkg_pago_online.revertir_pedido(v_d, 'Rollback del mismo dia', 'ROLLBACK');
  select count(*) into v_n from pedido_pago where id_pedido = v_d and estado = 'REVERTIDO' and tipo_reversa = 'ROLLBACK';
  verificar('R3 revertir guarda el tipo de reversa ROLLBACK', v_n = 1, estado_pedido(v_d));

  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  rollback;

  select count(*) into v_n from pedido_pago where id_empresa = v_id_empresa;
  verificar('Pruebas deshechas: pedidos = ' || v_pedidos_antes, v_n = v_pedidos_antes, to_char(v_n));
  select count(*) into v_n from pago_conciliacion where referencia_externa like 'PROC-R%';
  verificar('Pruebas deshechas: sin casos de conciliacion de prueba', v_n = 0, to_char(v_n));
end;
/

prompt === Morosos: debe seguir en 65 / 19780000 / 989 ===
select count(*) morosos, sum(deuda_gs) deuda_gs, sum(meses_adeudados) meses
  from v_app_moroso where id_empresa = 1;

