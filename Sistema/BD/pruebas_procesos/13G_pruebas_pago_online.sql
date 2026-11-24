-- 13G-2: pruebas funcionales de PKG_PAGO_ONLINE con el simulador. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa              number;
  v_id_usuario_sistema      number;
  v_id_regimen              number;
  v_id_tipo_prestadora      number;
  v_id_proveedor_simulador  number;
  v_id_proveedor_bancard    number;
  v_id_config_simulador     number;
  v_id_config_bancard       number;
  v_id_persona              number;
  v_id_tarifa               number;
  v_id_conexion             number;
  v_id_comprobante          number;
  v_id_pedido_completo      number;
  v_id_pedido_token         number;
  v_id_pedido_cancelado     number;
  v_id_pedido_expirado      number;
  v_id_pedido_saldo         number;
  v_id_pedido_auxiliar      number;
  v_id_externo              varchar2(100);
  v_resultado               varchar2(20);
  v_codigo_error            number;
  v_cantidad                number;
  v_cantidad_auxiliar       number;
  v_texto                   varchar2(500);
  v_pruebas_total           number := 0;
  v_pruebas_correctas       number := 0;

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

  function estado_pedido(p_id_pedido number) return varchar2 is
    v_estado pedido_pago.estado%type;
  begin
    select estado into v_estado from pedido_pago where id_pedido = p_id_pedido;
    return v_estado;
  end;

  function id_externo_de(p_id_pedido number) return varchar2 is
    v_id_externo pedido_pago.id_externo%type;
  begin
    select id_externo into v_id_externo from pedido_pago where id_pedido = p_id_pedido;
    return v_id_externo;
  end;
begin
  select id_empresa, id_regimen, id_tipo_prestadora
    into v_id_empresa, v_id_regimen, v_id_tipo_prestadora from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_proveedor_simulador from proveedor_pago where codigo = 'SIMULADOR';
  select id_proveedor into v_id_proveedor_bancard   from proveedor_pago where codigo = 'BANCARD_VPOS';

  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, consumo_presunto_m3, fecha_vigencia_desde, observacion)
    values (v_id_empresa, v_id_usuario_sistema, 15, 15, date '2026-01-01', 'Prueba 13G');
  select max(id_tarifa) into v_id_tarifa from tarifa where id_empresa = v_id_empresa and observacion = 'Prueba 13G';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
    select v_id_tarifa, id_tipo_cargo, v_id_empresa, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-PRUEBA-13G', fecha_aprobacion = sysdate
   where id_tarifa = v_id_tarifa;
  insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje,
                                resolucion_erssan, fecha_vigencia_desde, id_usuario, observacion)
    values (v_id_regimen, v_id_tipo_prestadora, 0, 1.5, 'RES-PRUEBA-13G', date '2026-01-01', v_id_usuario_sistema, 'Prueba 13G');

  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13G', '9999951');
  insert into conexion (id_empresa, id_persona, codigo, direccion)
    select v_id_empresa, id_persona, 'CON-13G', 'Prueba 13G' from persona where id_empresa = v_id_empresa and cedula = '9999951';
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'CON-13G';
  update conexion set estado = 'ACTIVA', fecha_creacion = date '2026-01-01' where id_conexion = v_id_conexion;
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-01-01', timestamp '2026-02-02 09:00:00');
  v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion, date '2026-02-01', timestamp '2026-03-02 09:00:00');

  -- Configuraciones: simulador principal y Bancard sin adaptador
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_proveedor_simulador, 'PRUEBA', 'SIM-PUB', 'https://simulador.local', 'ACTIVA', 'S', v_id_usuario_sistema);
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, es_principal, id_usuario)
    values (v_id_empresa, v_id_proveedor_bancard, 'PRUEBA', 'BANCARD-PUB', 'https://bancard.local', 'ACTIVA', 'N', v_id_usuario_sistema);
  select id_config into v_id_config_simulador from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_simulador and ambiente = 'PRUEBA';
  select id_config into v_id_config_bancard from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_bancard and ambiente = 'PRUEBA';

  verificar('G0 la conexion debe 40.000 Gs antes de pagar online', pkg_pagos.deuda_conexion(v_id_conexion) = 40000,
            'deuda=' || pkg_pagos.deuda_conexion(v_id_conexion));

  -- G1 pedido completo por 40.000
  v_id_pedido_completo := pkg_pago_online.crear_pedido(v_id_conexion, 40000, 'Pago de prueba');
  select count(*) into v_cantidad from evento_pago where id_pedido = v_id_pedido_completo and direccion = 'SALIENTE';
  verificar('G1 el pedido queda EN_PROCESO con id externo SIM-n y una traza saliente',
            estado_pedido(v_id_pedido_completo) = 'EN_PROCESO'
            and id_externo_de(v_id_pedido_completo) = 'SIM-' || v_id_pedido_completo and v_cantidad = 1,
            estado_pedido(v_id_pedido_completo) || '/' || id_externo_de(v_id_pedido_completo) || '/trazas=' || v_cantidad);

  -- G2..G4 datos invalidos
  v_codigo_error := 0;
  begin
    v_id_pedido_auxiliar := pkg_pago_online.crear_pedido(v_id_conexion, 0);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G2 un monto en cero se rechaza con ORA-20133', v_codigo_error = -20133, 'codigo=' || v_codigo_error);

  v_codigo_error := 0;
  begin
    v_id_pedido_auxiliar := pkg_pago_online.crear_pedido(-1, 1000);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G3 una conexion inexistente se rechaza con ORA-20133', v_codigo_error = -20133, 'codigo=' || v_codigo_error);

  v_codigo_error := 0;
  begin
    v_id_pedido_auxiliar := pkg_pago_online.crear_pedido(v_id_conexion, 1000, null, v_id_config_bancard);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G4 el proveedor Bancard todavia no tiene adaptador: ORA-20131', v_codigo_error = -20131, 'codigo=' || v_codigo_error);

  -- G5..G6 aprobacion y confirmacion repetida
  pkg_pago_online.simular_respuesta(v_id_pedido_completo, 'APROBADO', v_resultado);
  select pe.estado || '/' || pa.estado || '/' || pa.medio_pago || '/' || pa.monto_gs
    into v_texto from pedido_pago pe join pago pa on pa.id_pago = pe.id_pago where pe.id_pedido = v_id_pedido_completo;
  verificar('G5 la aprobacion deja el pedido APROBADO con un pago PASARELA confirmado de 40.000',
            v_resultado = 'APROBADO' and v_texto = 'APROBADO/CONFIRMADO/PASARELA/40000', v_resultado || ' ' || v_texto);
  verificar('G5b el pago se aplico: la conexion queda sin deuda', pkg_pagos.deuda_conexion(v_id_conexion) = 0,
            'deuda=' || pkg_pagos.deuda_conexion(v_id_conexion));

  pkg_pago_online.simular_respuesta(v_id_pedido_completo, 'APROBADO', v_resultado);
  v_id_externo := id_externo_de(v_id_pedido_completo);
  select count(*) into v_cantidad from pago where id_conexion = v_id_conexion and referencia_externa = v_id_externo;
  verificar('G6 repetir la confirmacion devuelve YA_PROCESADO y no cobra dos veces',
            v_resultado = 'YA_PROCESADO' and v_cantidad = 1 and fn_saldo_a_favor(v_id_conexion) = 0,
            v_resultado || ' pagos=' || v_cantidad || ' favor=' || fn_saldo_a_favor(v_id_conexion));

  -- G7..G8 token invalido y monto distinto no cambian nada
  v_id_pedido_token := pkg_pago_online.crear_pedido(v_id_conexion, 10000);
  pkg_pago_online.recibir_confirmacion(v_id_config_simulador, id_externo_de(v_id_pedido_token), '00', 10000,
                                       'AUT-X', 'TK-X', 'N', null, v_resultado);
  select count(*) into v_cantidad from evento_pago where id_config = v_id_config_simulador and token_valido = 'N' and resultado = 'IGNORADO';
  verificar('G7 un token invalido se ignora, deja el pedido EN_PROCESO y queda en la traza',
            v_resultado = 'IGNORADO' and estado_pedido(v_id_pedido_token) = 'EN_PROCESO' and v_cantidad >= 1,
            v_resultado || ' ' || estado_pedido(v_id_pedido_token) || ' trazas=' || v_cantidad);

  pkg_pago_online.recibir_confirmacion(v_id_config_simulador, id_externo_de(v_id_pedido_token), '00', 9999,
                                       'AUT-X', 'TK-X', 'S', null, v_resultado);
  select count(*) into v_cantidad from evento_pago where id_pedido = v_id_pedido_token and resultado = 'ERROR';
  verificar('G8 un monto distinto al del pedido se ignora y queda como ERROR en la traza',
            v_resultado = 'IGNORADO' and estado_pedido(v_id_pedido_token) = 'EN_PROCESO' and v_cantidad = 1,
            v_resultado || ' ' || estado_pedido(v_id_pedido_token) || ' errores=' || v_cantidad);

  -- G9 pedido desconocido con pago aprobado: conciliacion, sin duplicar
  pkg_pago_online.recibir_confirmacion(v_id_config_simulador, 'SIM-NOEXISTE', '00', 25000, null, null, 'S', null, v_resultado);
  pkg_pago_online.recibir_confirmacion(v_id_config_simulador, 'SIM-NOEXISTE', '00', 25000, null, null, 'S', null, v_texto);
  select count(*) into v_cantidad from pago_conciliacion
   where id_empresa = v_id_empresa and referencia_externa = 'SIM-NOEXISTE' and estado = 'PENDIENTE' and monto_gs = 25000;
  verificar('G9 un pago aprobado de un pedido desconocido va a conciliacion una sola vez',
            v_resultado = 'CONCILIAR' and v_cantidad = 1, v_resultado || ' filas=' || v_cantidad);

  -- G10 rechazo por fondos insuficientes
  pkg_pago_online.simular_respuesta(v_id_pedido_token, 'FONDOS_INSUFICIENTES', v_resultado);
  select estado || '/' || codigo_respuesta || '/' || descripcion_respuesta || '/' || nvl(to_char(id_pago), 'sin pago')
    into v_texto from pedido_pago where id_pedido = v_id_pedido_token;
  verificar('G10 fondos insuficientes: pedido RECHAZADO, codigo 51 y sin pago',
            v_resultado = 'RECHAZADO' and v_texto = 'RECHAZADO/51/Fondos insuficientes/sin pago', v_resultado || ' ' || v_texto);

  -- G11..G12 cancelacion y pago tardio de un pedido cancelado
  v_id_pedido_cancelado := pkg_pago_online.crear_pedido(v_id_conexion, 15000);
  v_codigo_error := 0;
  begin
    pkg_pago_online.cancelar_pedido(v_id_pedido_cancelado, '  ');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G11 cancelar sin motivo se rechaza con ORA-20132', v_codigo_error = -20132, 'codigo=' || v_codigo_error);

  pkg_pago_online.cancelar_pedido(v_id_pedido_cancelado, 'El usuario cerro la ventana de pago');
  pkg_pago_online.simular_respuesta(v_id_pedido_cancelado, 'APROBADO', v_resultado);
  v_id_externo := id_externo_de(v_id_pedido_cancelado);
  select count(*) into v_cantidad from pago where referencia_externa = v_id_externo;
  select count(*) into v_cantidad_auxiliar from pago_conciliacion
   where id_empresa = v_id_empresa and referencia_externa = v_id_externo;
  verificar('G12 un pago aprobado de un pedido CANCELADO va a conciliacion y no se registra como pago',
            estado_pedido(v_id_pedido_cancelado) = 'CANCELADO' and v_resultado = 'CONCILIAR'
            and v_cantidad = 0 and v_cantidad_auxiliar = 1,
            estado_pedido(v_id_pedido_cancelado) || ' ' || v_resultado || ' pagos=' || v_cantidad || ' conc=' || v_cantidad_auxiliar);

  -- G13 expiracion
  v_id_pedido_expirado := pkg_pago_online.crear_pedido(v_id_conexion, 7000);
  update pedido_pago set fecha_limite = cast(systimestamp as timestamp) - interval '1' hour
   where id_pedido = v_id_pedido_expirado;
  pkg_pago_online.expirar_pedidos(v_id_empresa, v_cantidad);
  select estado || '/' || nvl(motivo_cierre, 'sin motivo') into v_texto from pedido_pago where id_pedido = v_id_pedido_expirado;
  verificar('G13 el pedido sin respuesta a tiempo pasa a EXPIRADO con motivo',
            v_cantidad >= 1 and v_texto like 'EXPIRADO/Sin respuesta%', 'expirados=' || v_cantidad || ' ' || v_texto);

  -- G14 pago aprobado cuando la deuda ya esta saldada: todo queda como saldo a favor
  v_id_pedido_saldo := pkg_pago_online.crear_pedido(v_id_conexion, 5000);
  pkg_pago_online.simular_respuesta(v_id_pedido_saldo, 'APROBADO', v_resultado);
  verificar('G14 sin deuda, el pago aprobado de 5.000 queda como saldo a favor',
            v_resultado = 'APROBADO' and fn_saldo_a_favor(v_id_conexion) = 5000,
            v_resultado || ' favor=' || fn_saldo_a_favor(v_id_conexion));

  -- G15..G17 reversion
  v_codigo_error := 0;
  begin
    pkg_pago_online.revertir_pedido(v_id_pedido_token, 'Intento sobre un pedido rechazado');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G15 solo se revierte un pedido aprobado: ORA-20132', v_codigo_error = -20132, 'codigo=' || v_codigo_error);

  v_codigo_error := 0;
  begin
    pkg_pago_online.revertir_pedido(v_id_pedido_completo, '');
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G16 revertir sin motivo se rechaza con ORA-20132', v_codigo_error = -20132, 'codigo=' || v_codigo_error);

  pkg_pago_online.revertir_pedido(v_id_pedido_completo, 'Contracargo informado por el proveedor');
  select pe.estado || '/' || pa.estado into v_texto
    from pedido_pago pe join pago pa on pa.id_pago = pe.id_pago where pe.id_pedido = v_id_pedido_completo;
  verificar('G17 la reversion deja el pedido REVERTIDO, el pago ANULADO y la deuda de 40.000 otra vez abierta',
            v_texto = 'REVERTIDO/ANULADO' and pkg_pagos.deuda_conexion(v_id_conexion) = 40000,
            v_texto || ' deuda=' || pkg_pagos.deuda_conexion(v_id_conexion));

  -- G18..G20 reglas del modelo
  v_codigo_error := 0;
  begin
    update evento_pago set detalle = 'alterado' where id_pedido = v_id_pedido_completo;
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G18 la traza de pagos online no se modifica: ORA-20065', v_codigo_error = -20065, 'codigo=' || v_codigo_error);

  v_codigo_error := 0;
  begin
    insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, id_usuario)
      values (v_id_empresa, v_id_proveedor_simulador, 'PRODUCCION', 'SIM-PUB', 'https://simulador.local', 'ACTIVA', v_id_usuario_sistema);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G19 el simulador no se puede configurar en produccion: ORA-20063', v_codigo_error = -20063, 'codigo=' || v_codigo_error);

  v_codigo_error := 0;
  begin
    pkg_pago_online.simular_respuesta(v_id_pedido_saldo, 'INVENTADO', v_resultado);
  exception when others then v_codigo_error := sqlcode; end;
  verificar('G20 un resultado simulado que no existe se rechaza con ORA-20133', v_codigo_error = -20133, 'codigo=' || v_codigo_error);

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_pruebas_correctas || ' de ' || v_pruebas_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de la prueba.');
end;
/
