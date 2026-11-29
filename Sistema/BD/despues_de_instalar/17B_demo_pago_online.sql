-- =====================================================================
-- AGUATERA - Paso 17B: demostracion del pago en linea (simulador) con usuarios morosos REALES de Pytyvora
-- Ejecutar como AGUATERA. Todo se deshace al final con ROLLBACK: no cambia ni un dato real.
-- Casos: pago total de un moroso, reversion, pago parcial, repeticion de la aprobacion,
-- tarjeta con fondos insuficientes, monto en cero y confirmacion con token invalido.
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off

declare
  v_id_empresa           number;
  v_id_usuario_sistema   number;
  v_id_proveedor_sim     number;
  v_id_config            number;
  v_id_conexion_a        number;  v_codigo_a varchar2(20);
  v_id_conexion_b        number;  v_codigo_b varchar2(20);
  v_id_conexion_c        number;  v_codigo_c varchar2(20);
  v_id_pedido            number;
  v_id_externo           varchar2(100);
  v_deuda_a              number;
  v_deuda_b              number;
  v_deuda_c              number;
  v_meses_antes          number;
  v_meses_despues        number;
  v_resultado            varchar2(30);
  v_normalizadas         number;
  v_intimaciones         number;
  v_texto                varchar2(300);
  v_cantidad             number;
  v_codigo_error         number;
  v_pruebas_total        number := 0;
  v_pruebas_correctas    number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_pruebas_total := v_pruebas_total + 1;
    if p_condicion then
      v_pruebas_correctas := v_pruebas_correctas + 1;
      dbms_output.put_line('OK     ' || p_nombre);
    else
      dbms_output.put_line('FALLO  ' || p_nombre || ' -> ' || p_detalle);
    end if;
  end;

  function meses_adeudados(p_id_conexion number) return number is
    v_n number;
  begin
    select count(*) into v_n from comprobante
     where id_conexion = p_id_conexion and estado not in ('PAGADO', 'ANULADO');
    return v_n;
  end;

  function estado_servicio_de(p_id_conexion number) return varchar2 is
    v_e conexion.estado_servicio%type;
  begin
    select estado_servicio into v_e from conexion where id_conexion = p_id_conexion;
    return v_e;
  end;

  function estado_pedido(p_id_pedido number) return varchar2 is
    v_e pedido_pago.estado%type;
  begin
    select estado into v_e from pedido_pago where id_pedido = p_id_pedido;
    return v_e;
  end;

  function id_externo_de(p_id_pedido number) return varchar2 is
    v_e pedido_pago.id_externo%type;
  begin
    select id_externo into v_e from pedido_pago where id_pedido = p_id_pedido;
    return v_e;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_proveedor_sim from proveedor_pago where codigo = 'SIMULADOR';

  -- Usuarios reales: A = el que mas debe, B = el segundo que mas debe, C = uno que solo debe octubre
  select id_conexion, codigo into v_id_conexion_a, v_codigo_a from (
    select cx.id_conexion, cx.codigo,
           row_number() over (order by pkg_pagos.deuda_conexion(cx.id_conexion) desc, cx.id_conexion) rn
      from conexion cx where cx.codigo like 'PYT-%') where rn = 1;
  select id_conexion, codigo into v_id_conexion_b, v_codigo_b from (
    select cx.id_conexion, cx.codigo,
           row_number() over (order by pkg_pagos.deuda_conexion(cx.id_conexion) desc, cx.id_conexion) rn
      from conexion cx where cx.codigo like 'PYT-%') where rn = 2;
  select id_conexion, codigo into v_id_conexion_c, v_codigo_c from (
    select cx.id_conexion, cx.codigo, row_number() over (order by cx.id_conexion) rn
      from conexion cx
     where cx.codigo like 'PYT-%' and pkg_pagos.deuda_conexion(cx.id_conexion) = 20000) where rn = 1;

  v_deuda_a := pkg_pagos.deuda_conexion(v_id_conexion_a);
  v_deuda_b := pkg_pagos.deuda_conexion(v_id_conexion_b);
  v_deuda_c := pkg_pagos.deuda_conexion(v_id_conexion_c);
  dbms_output.put_line('Usuario A ' || v_codigo_a || ': debe ' || v_deuda_a || ' Gs en ' || meses_adeudados(v_id_conexion_a) || ' meses, servicio ' || estado_servicio_de(v_id_conexion_a));
  dbms_output.put_line('Usuario B ' || v_codigo_b || ': debe ' || v_deuda_b || ' Gs en ' || meses_adeudados(v_id_conexion_b) || ' meses, servicio ' || estado_servicio_de(v_id_conexion_b));
  dbms_output.put_line('Usuario C ' || v_codigo_c || ': debe ' || v_deuda_c || ' Gs en ' || meses_adeudados(v_id_conexion_c) || ' mes, servicio ' || estado_servicio_de(v_id_conexion_c));
  dbms_output.put_line('--- Pruebas ---');

  -- Configuracion del simulador (se deshace al final)
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_proveedor_sim, 'PRUEBA', 'SIM-PUB', 'https://simulador.local', 'ACTIVA', 'S', v_id_usuario_sistema);
  select id_config into v_id_config from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_sim and ambiente = 'PRUEBA';

  -- D1 pago total del usuario A
  v_id_pedido := pkg_pago_online.crear_pedido(v_id_conexion_a, v_deuda_a, 'Pago online de demostracion');
  verificar('D1 el pedido del usuario A por toda su deuda queda EN_PROCESO', estado_pedido(v_id_pedido) = 'EN_PROCESO',
            estado_pedido(v_id_pedido));
  pkg_pago_online.simular_respuesta(v_id_pedido, 'APROBADO', v_resultado);
  select pe.estado || '/' || pa.estado || '/' || pa.medio_pago || '/' || pa.monto_gs
    into v_texto from pedido_pago pe join pago pa on pa.id_pago = pe.id_pago where pe.id_pedido = v_id_pedido;
  verificar('D2 la aprobacion deja el pedido APROBADO y un pago PASARELA confirmado por toda la deuda',
            v_resultado = 'APROBADO' and v_texto = 'APROBADO/CONFIRMADO/PASARELA/' || v_deuda_a, v_resultado || ' ' || v_texto);
  verificar('D3 el usuario A queda sin deuda y sin meses adeudados',
            pkg_pagos.deuda_conexion(v_id_conexion_a) = 0 and meses_adeudados(v_id_conexion_a) = 0,
            'deuda=' || pkg_pagos.deuda_conexion(v_id_conexion_a) || ' meses=' || meses_adeudados(v_id_conexion_a));
  pkg_mora.regularizar_conexiones(v_id_empresa, v_normalizadas, v_intimaciones);
  verificar('D4 la regularizacion devuelve al usuario A a servicio ACTIVO',
            estado_servicio_de(v_id_conexion_a) = 'ACTIVO' and v_normalizadas >= 1,
            estado_servicio_de(v_id_conexion_a) || ' normalizadas=' || v_normalizadas);

  -- D5 repetir la aprobacion no cobra dos veces
  pkg_pago_online.simular_respuesta(v_id_pedido, 'APROBADO', v_resultado);
  v_id_externo := id_externo_de(v_id_pedido);
  select count(*) into v_cantidad from pago where id_conexion = v_id_conexion_a and referencia_externa = v_id_externo;
  verificar('D5 repetir la aprobacion devuelve YA_PROCESADO y hay un solo pago',
            v_resultado = 'YA_PROCESADO' and v_cantidad = 1, v_resultado || ' pagos=' || v_cantidad);

  -- D6 reversion: la deuda vuelve
  pkg_pago_online.revertir_pedido(v_id_pedido, 'Demostracion: el banco revierte la operacion');
  verificar('D6 revertir deja el pedido REVERTIDO y la deuda del usuario A otra vez abierta',
            estado_pedido(v_id_pedido) = 'REVERTIDO' and pkg_pagos.deuda_conexion(v_id_conexion_a) = v_deuda_a,
            estado_pedido(v_id_pedido) || ' deuda=' || pkg_pagos.deuda_conexion(v_id_conexion_a));

  -- D7 pago parcial del usuario B: 40.000 cubren los dos meses mas antiguos
  v_meses_antes := meses_adeudados(v_id_conexion_b);
  v_id_pedido := pkg_pago_online.crear_pedido(v_id_conexion_b, 40000, 'Pago parcial de demostracion');
  pkg_pago_online.simular_respuesta(v_id_pedido, 'APROBADO', v_resultado);
  v_meses_despues := meses_adeudados(v_id_conexion_b);
  verificar('D7 el pago parcial de 40.000 baja la deuda del usuario B en 40.000 y en 2 meses',
            v_resultado = 'APROBADO' and pkg_pagos.deuda_conexion(v_id_conexion_b) = v_deuda_b - 40000
            and v_meses_antes - v_meses_despues = 2,
            v_resultado || ' deuda=' || pkg_pagos.deuda_conexion(v_id_conexion_b) || ' meses ' || v_meses_antes || '->' || v_meses_despues);
  verificar('D8 el usuario B sigue en mora porque todavia debe meses vencidos',
            estado_servicio_de(v_id_conexion_b) = 'EN_MORA', estado_servicio_de(v_id_conexion_b));

  -- D9 tarjeta con fondos insuficientes en el usuario C
  v_id_pedido := pkg_pago_online.crear_pedido(v_id_conexion_c, v_deuda_c, 'Pago rechazado de demostracion');
  pkg_pago_online.simular_respuesta(v_id_pedido, 'FONDOS_INSUFICIENTES', v_resultado);
  select count(*) into v_cantidad from pago where id_conexion = v_id_conexion_c and medio_pago = 'PASARELA';
  verificar('D9 fondos insuficientes: pedido RECHAZADO, sin pago y la deuda del usuario C no cambia',
            v_resultado = 'RECHAZADO' and estado_pedido(v_id_pedido) = 'RECHAZADO' and v_cantidad = 0
            and pkg_pagos.deuda_conexion(v_id_conexion_c) = v_deuda_c,
            v_resultado || ' pagos=' || v_cantidad || ' deuda=' || pkg_pagos.deuda_conexion(v_id_conexion_c));

  -- D10 fallo deliberado: monto en cero
  v_codigo_error := 0;
  begin
    v_id_pedido := pkg_pago_online.crear_pedido(v_id_conexion_c, 0);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('D10 un pedido con monto cero se rechaza con ORA-20133', v_codigo_error = -20133, 'codigo=' || v_codigo_error);

  -- D11 fallo deliberado: confirmacion con token invalido
  v_id_pedido := pkg_pago_online.crear_pedido(v_id_conexion_c, v_deuda_c);
  pkg_pago_online.recibir_confirmacion(v_id_config, id_externo_de(v_id_pedido), '00', v_deuda_c,
                                       'AUT-X', 'TK-X', 'N', null, v_resultado);
  verificar('D11 una confirmacion con token invalido se ignora y el pedido sigue EN_PROCESO',
            v_resultado = 'IGNORADO' and estado_pedido(v_id_pedido) = 'EN_PROCESO' and pkg_pagos.deuda_conexion(v_id_conexion_c) = v_deuda_c,
            v_resultado || ' ' || estado_pedido(v_id_pedido));

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_pruebas_correctas || ' de ' || v_pruebas_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Rollback hecho: los datos reales no se modificaron.');
exception
  when others then
    dbms_output.put_line('ERROR INESPERADO: ' || sqlerrm);
    dbms_output.put_line(dbms_utility.format_error_backtrace);
    rollback;
end;
/

prompt === Comprobacion: los datos reales siguen intactos ===
select count(*) as usuarios_morosos, sum(saldo) as deuda_gs from (
  select cx.id_conexion, pkg_pagos.deuda_conexion(cx.id_conexion) as saldo
    from conexion cx where cx.codigo like 'PYT-%') where saldo > 0;
select (select count(*) from pedido_pago) as pedidos_de_pago,
       (select count(*) from config_pago_empresa) as configuraciones_de_pago,
       (select count(*) from conexion where codigo like 'PYT-%' and estado_servicio = 'EN_MORA') as conexiones_en_mora
  from dual;
