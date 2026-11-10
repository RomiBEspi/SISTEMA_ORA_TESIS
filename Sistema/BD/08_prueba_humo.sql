-- =====================================================================
-- AGUATERA - Archivo 08: prueba de humo de las reglas de la base
-- 89 pruebas: cada una intenta una operacion que la base debe rechazar y
-- verifica que falle con el codigo de error esperado. Cubre los triggers
-- de planes, dispositivos, tarifas, egresos, pagos, planes de pago, intimaciones,
-- feriados y pago online, la auditoria automatica, y las restricciones e
-- indices mas importantes.
--
-- Es seguro ejecutarla sobre la base real: crea datos de prueba dentro de
-- una transaccion y al final hace ROLLBACK, asi que no deja nada.
-- Se puede repetir cada vez que se cambie la base (prueba de regresion).
--
-- Requisitos: haber instalado los archivos 01 a 06 (necesita el usuario
-- proceso_sistema y los catalogos). Ejecutar con el usuario AGUATERA.
-- =====================================================================

set serveroutput on size unlimited
set define off
set sqlblanklines on

declare
  type t_mapa is table of varchar2(40) index by varchar2(20);
  g         t_mapa;
  v_ok      pls_integer := 0;
  v_fallo   pls_integer := 0;

  v_usr     number;
  v_emp     number;
  v_empb    number;
  v_per     number;
  v_perb    number;
  v_pas     number;
  v_pasb    number;
  v_con1    number;
  v_con2    number;
  v_conb    number;
  v_nodo1   number;
  v_lora    number;
  v_caud    number;
  v_pi      number;
  v_tar     number;
  v_tar2    number;
  v_tarb    number;
  v_comp    number;
  v_comp2   number;
  v_ev1     number;
  v_ord     number;
  v_not     number;
  v_ben     number;
  v_benb    number;
  v_eg1     number;
  v_eg2     number;
  v_eg3     number;
  v_pg1     number;
  v_pg2     number;
  v_usr2    number;
  v_plan    number;
  v_cfg     number;
  v_ped     number;
  v_comp4   number;

  procedure esperar(p_nombre in varchar2, p_codigo in number, p_sql in varchar2) is
    l_sql  varchar2(4000) := p_sql;
    l_k    varchar2(20);
  begin
    l_k := g.first;
    while l_k is not null loop
      l_sql := replace(l_sql, '{' || l_k || '}', g(l_k));
      l_k := g.next(l_k);
    end loop;
    execute immediate l_sql;
    dbms_output.put_line('FALLO  ' || p_nombre || ' (no dio error)');
    v_fallo := v_fallo + 1;
  exception
    when others then
      if sqlcode = p_codigo then
        dbms_output.put_line('OK     ' || p_nombre);
        v_ok := v_ok + 1;
      else
        dbms_output.put_line('FALLO  ' || p_nombre || ' (esperado ' || p_codigo
                             || ', recibido ' || sqlcode || ')');
        v_fallo := v_fallo + 1;
      end if;
  end esperar;

  procedure comprobar(p_nombre in varchar2, p_sql in varchar2, p_esperado in number) is
    l_sql  varchar2(4000) := p_sql;
    l_k    varchar2(20);
    l_n    number;
  begin
    l_k := g.first;
    while l_k is not null loop
      l_sql := replace(l_sql, '{' || l_k || '}', g(l_k));
      l_k := g.next(l_k);
    end loop;
    execute immediate l_sql into l_n;
    if l_n = p_esperado then
      dbms_output.put_line('OK     ' || p_nombre);
      v_ok := v_ok + 1;
    else
      dbms_output.put_line('FALLO  ' || p_nombre || ' (esperado ' || p_esperado || ', recibido ' || l_n || ')');
      v_fallo := v_fallo + 1;
    end if;
  exception
    when others then
      dbms_output.put_line('FALLO  ' || p_nombre || ' (' || sqlerrm || ')');
      v_fallo := v_fallo + 1;
  end comprobar;

begin
  -- -------------------------------------------------------------------
  -- Datos de apoyo (todo dentro de la transaccion, sin commit)
  -- -------------------------------------------------------------------
  select id_usuario into v_usr from usuario where nombre_usuario = 'proceso_sistema';

  insert into empresa (nombre, id_tipo_prestadora, id_regimen)
  values ('Empresa Humo',
          (select id_tipo_prestadora from tipo_prestadora where codigo = 'OTROS'),
          (select id_regimen from regimen_prestacion where codigo = 'PERMISIONARIO'));
  insert into empresa (nombre, id_tipo_prestadora, id_regimen)
  values ('Empresa Humo B',
          (select id_tipo_prestadora from tipo_prestadora where codigo = 'OTROS'),
          (select id_regimen from regimen_prestacion where codigo = 'PERMISIONARIO'));
  select id_empresa into v_emp  from empresa where nombre = 'Empresa Humo';
  select id_empresa into v_empb from empresa where nombre = 'Empresa Humo B';

  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
  values (v_emp, (select id_plan from plan_servicio where codigo = 'ESTANDAR'), v_usr, 'Alta de prueba');
  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
  values (v_empb, (select id_plan from plan_servicio where codigo = 'BASICO'), v_usr, 'Alta de prueba');

  insert into persona (id_empresa, nombre, apellido, cedula) values (v_emp,  'Persona', 'Humo',  '1111111');
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_empb, 'Persona', 'HumoB', '2222222');
  select id_persona into v_per  from persona where id_empresa = v_emp  and cedula = '1111111';
  select id_persona into v_perb from persona where id_empresa = v_empb and cedula = '2222222';

  insert into pasarela (id_empresa, nombre) values (v_emp,  'Pasarela Humo');
  insert into pasarela (id_empresa, nombre) values (v_empb, 'Pasarela Humo B');
  select id_pasarela into v_pas  from pasarela where id_empresa = v_emp;
  select id_pasarela into v_pasb from pasarela where id_empresa = v_empb;

  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_emp,  v_per,  'CON-H1', 'Domicilio de prueba');
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_emp,  v_per,  'CON-H2', 'Domicilio de prueba');
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_empb, v_perb, 'CON-HB', 'Domicilio de prueba');
  select id_conexion into v_con1 from conexion where id_empresa = v_emp  and codigo = 'CON-H1';
  select id_conexion into v_con2 from conexion where id_empresa = v_emp  and codigo = 'CON-H2';
  select id_conexion into v_conb from conexion where id_empresa = v_empb and codigo = 'CON-HB';

  insert into nodo (id_empresa, id_conexion, id_pasarela, codigo) values (v_emp, v_con1, v_pas, 'NODO-H1');
  select id_nodo into v_nodo1 from nodo where id_empresa = v_emp and codigo = 'NODO-H1';

  insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie, id_lora, clave_lora)
  values (v_emp, (select id_tipo_dispositivo from tipo_dispositivo where codigo = 'LORA'),
          'Heltec', 'SN-HX-LORA', 'LORA-HX1', 'CLAVE-HX');
  insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie)
  values (v_emp, (select id_tipo_dispositivo from tipo_dispositivo where codigo = 'CAUDALIMETRO'),
          'YF-S201', 'SN-HX-CAUD');
  insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie)
  values (v_emp, (select id_tipo_dispositivo from tipo_dispositivo where codigo = 'PASARELA'),
          'Raspberry', 'SN-HX-RPI');
  select id_dispositivo into v_lora from dispositivo where id_empresa = v_emp and numero_serie = 'SN-HX-LORA';
  select id_dispositivo into v_caud from dispositivo where id_empresa = v_emp and numero_serie = 'SN-HX-CAUD';
  select id_dispositivo into v_pi   from dispositivo where id_empresa = v_emp and numero_serie = 'SN-HX-RPI';

  insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados,
                       consumo_intervalo_l, fecha_medicion)
  values (v_emp, v_nodo1, v_caud, 1, 100, 0, systimestamp);

  -- Tarifa aprobada de la empresa de prueba (cargo fijo y cargo de conexion)
  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde) values (v_emp, v_usr, 15, trunc(sysdate));
  select id_tarifa into v_tar from tarifa where id_empresa = v_emp;
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
  select v_tar, id_tipo_cargo, v_emp, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
  select v_tar, id_tipo_cargo, v_emp, 150000 from tipo_cargo where codigo = 'CARGO_CONEXION';
  update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-HX', fecha_aprobacion = sysdate
   where id_tarifa = v_tar;

  -- Segunda tarifa, pendiente y sin cargos
  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde) values (v_emp, v_usr, 15, trunc(sysdate) + 1);
  select max(id_tarifa) into v_tar2 from tarifa where id_empresa = v_emp;

  -- Tarifa pendiente de la empresa en plan Basico, con cargo variable
  insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde) values (v_empb, v_usr, 15, trunc(sysdate));
  select id_tarifa into v_tarb from tarifa where id_empresa = v_empb;
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
  select v_tarb, id_tipo_cargo, v_empb, 20000 from tipo_cargo where codigo = 'CARGO_FIJO';
  insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs)
  select v_tarb, id_tipo_cargo, v_empb, 1500 from tipo_cargo where codigo = 'CV_AGUA_POTABLE';

  -- Comprobantes: uno mensual y uno de cargo de conexion, sin pagos
  insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo,
                           periodo, consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
  values (v_emp, v_con1, v_per, v_tar, v_usr, 'HX-0001', 'MENSUAL', date '2026-09-01', 0, 20000,
          timestamp '2026-10-01 00:00:00', date '2026-10-10');
  insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo,
                           periodo, consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
  values (v_emp, v_con1, v_per, v_tar, v_usr, 'HX-0002', 'CONEXION', date '2026-09-01', 0, 150000,
          timestamp '2026-09-15 08:00:00', date '2026-09-20');
  select id_comprobante into v_comp from comprobante where id_empresa = v_emp and numero = 'HX-0001';
  select id_comprobante into v_comp2 from comprobante where id_empresa = v_emp and numero = 'HX-0002';

  -- Filas de auditoria, notificacion, alerta y conciliacion para las pruebas
  insert into auditoria_aplicativo (id_empresa, id_usuario, accion, entidad)
  values (v_emp, v_usr, 'PRUEBA', 'PRUEBA');
  insert into auditoria_db (id_empresa, id_usuario, usuario_db, evento)
  values (v_emp, v_usr, 'AGUATERA', 'PRUEBA');

  insert into notificacion (id_empresa, id_persona, id_tipo_notificacion, id_usuario, entidad_origen, id_origen)
  values (v_emp, v_per, (select id_tipo_notificacion from tipo_notificacion where codigo = 'PAGO_RECIBIDO'),
          v_usr, 'PAGO', 1);
  select id_notificacion into v_not from notificacion where id_empresa = v_emp;
  insert into notificacion_envio (id_empresa, id_notificacion, canal, destino, mensaje)
  values (v_emp, v_not, 'CORREO', 'prueba@example.com', 'Prueba');

  insert into alerta_nodo (id_empresa, id_nodo, id_tipo_alerta)
  values (v_emp, v_nodo1, (select id_tipo_alerta from tipo_alerta where codigo = 'SIN_COMUNICACION'));

  insert into pago_conciliacion (id_empresa, referencia_externa, monto_gs, motivo)
  values (v_emp, 'TX-HX1', 1000, 'COMPROBANTE_INEXISTENTE');

  -- Beneficiarios, egresos, cuotas y pagos para las pruebas de egresos y de pagos
  insert into beneficiario (id_empresa, nombre, documento, tipo)
  values (v_emp, 'ANDE de prueba', '80000000-0', 'ENTE');
  insert into beneficiario (id_empresa, nombre, documento, tipo)
  values (v_empb, 'Beneficiario de otra empresa', '999', 'OTRO');
  select id_beneficiario into v_ben  from beneficiario where id_empresa = v_emp;
  select id_beneficiario into v_benb from beneficiario where id_empresa = v_empb;

  insert into egreso (id_empresa, id_categoria_egreso, id_beneficiario, id_usuario, numero_comprobante,
                      fecha_comprobante, descripcion, monto_total_gs, cantidad_cuotas)
  select v_emp, c.id_categoria_egreso, v_ben, v_usr, n.numero, date '2026-10-05', n.descripcion,
         n.monto, n.cuotas
    from categoria_egreso c,
         (select 'EG-0001' as numero, 'Borrador con cuotas incompletas' as descripcion,
                 300000 as monto, 3 as cuotas from dual
          union all select 'EG-0002', 'Borrador con suma distinta', 80000, 1 from dual
          union all select 'EG-0003', 'Egreso confirmado', 100000, 1 from dual) n
   where c.codigo = 'ENERGIA_ANDE';

  insert into egreso_cuota (id_empresa, id_egreso, nro_cuota, fecha_vencimiento, monto_gs)
  select g2.id_empresa, g2.id_egreso, 1, date '2026-10-25', v.monto
    from egreso g2
    join (select 'EG-0001' as numero, 100000 as monto from dual
          union all select 'EG-0002', 70000 from dual
          union all select 'EG-0003', 100000 from dual) v on v.numero = g2.numero_comprobante
   where g2.id_empresa = v_emp;

  update egreso set estado = 'PENDIENTE' where id_empresa = v_emp and numero_comprobante = 'EG-0003';

  select id_egreso into v_eg1 from egreso where id_empresa = v_emp and numero_comprobante = 'EG-0001';
  select id_egreso into v_eg2 from egreso where id_empresa = v_emp and numero_comprobante = 'EG-0002';
  select id_egreso into v_eg3 from egreso where id_empresa = v_emp and numero_comprobante = 'EG-0003';

  insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa,
                    estado, fecha_confirmacion)
  values (v_emp, v_con1, v_usr, 50000, 'EFECTIVO', 'REC-HX1', 'CONFIRMADO', systimestamp);
  insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago, referencia_externa)
  values (v_emp, v_con1, v_usr, 20000, 'PASARELA', 'TX-HX2');
  select id_pago into v_pg1 from pago where id_empresa = v_emp and referencia_externa = 'REC-HX1';
  select id_pago into v_pg2 from pago where id_empresa = v_emp and referencia_externa = 'TX-HX2';

  -- Deuda antigua de CON-H1 con una intimacion ya notificada y vencida (permite probar los cortes)
  insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo,
                           periodo, consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
  values (v_emp, v_con1, v_per, v_tar, v_usr, 'HX-0003', 'MENSUAL', date '2026-03-01', 0, 20000,
          timestamp '2026-04-01 00:00:00', date '2026-04-10');
  insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs,
                          plazo_dias, plazo_tipo, fecha_emision)
  values (v_emp, v_con1, v_usr, 'TELEGRAMA', 'TEL-HX-1', 20000, 15, 'HABILES', date '2026-04-20');
  update intimacion set estado = 'NOTIFICADA', fecha_notificacion = date '2026-05-04'
   where id_conexion = v_con1;

  -- Deuda antigua de CON-H2, sin intimacion
  insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo,
                           periodo, consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento)
  values (v_emp, v_con2, v_per, v_tar, v_usr, 'HX-0004', 'MENSUAL', date '2026-03-01', 0, 20000,
          timestamp '2026-04-01 00:00:00', date '2026-04-10');
  select id_comprobante into v_comp4 from comprobante where id_empresa = v_emp and numero = 'HX-0004';

  -- Un usuario de la empresa de prueba, un plan de pago en borrador, la configuracion de pago online,
  -- un pedido de pago en proceso y su traza
  insert into usuario (id_empresa, id_persona, nombre_usuario, clave_hash)
  values (v_emp, v_per, 'usr_humo', 'HASH_HUMO');
  select id_usuario into v_usr2 from usuario where nombre_usuario = 'usr_humo';

  insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs,
                         saldo_financiado_gs, cantidad_cuotas)
  values (v_emp, v_con2, v_usr, 10000, 30, 3000, 7000, 2);
  select id_plan_pago into v_plan from plan_pago where id_empresa = v_emp and id_conexion = v_con2;

  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, clave_privada_cifrada,
                                   url_base, es_principal, id_usuario)
  values (v_emp, (select id_proveedor from proveedor_pago where codigo = 'SIMULADOR'), 'PRUEBA',
          '0123456789abcdef0123456789ABCDEF', utl_raw.cast_to_raw('cifrado-de-prueba'),
          'https://ejemplo.invalid/vpos', 'S', v_usr);
  select id_config into v_cfg from config_pago_empresa where id_empresa = v_emp;

  insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, descripcion)
  values (v_emp, v_con1, v_cfg, v_usr, 20000, 'Pago de humo');
  select id_pedido into v_ped from pedido_pago where id_empresa = v_emp;
  update pedido_pago set estado = 'EN_PROCESO', id_externo = 'PROC-HX-1' where id_pedido = v_ped;

  insert into evento_pago (id_empresa, id_pedido, id_config, direccion, operacion, http_status, resultado)
  values (v_emp, v_ped, v_cfg, 'SALIENTE', 'single_buy', 200, 'OK');

  -- Marcadores que reemplaza el procedimiento ESPERAR en cada sentencia
  g('E')    := to_char(v_emp);
  g('EB')   := to_char(v_empb);
  g('U')    := to_char(v_usr);
  g('PB')   := to_char(v_perb);
  g('P1')   := to_char(v_per);
  g('PAS')  := to_char(v_pas);
  g('PASB') := to_char(v_pasb);
  g('C1')   := to_char(v_con1);
  g('C2')   := to_char(v_con2);
  g('CONB') := to_char(v_conb);
  g('N1')   := to_char(v_nodo1);
  g('LORA') := to_char(v_lora);
  g('CAUD') := to_char(v_caud);
  g('PI')   := to_char(v_pi);
  g('TAR')  := to_char(v_tar);
  g('TAR2') := to_char(v_tar2);
  g('TARB') := to_char(v_tarb);
  g('K1')   := to_char(v_comp);
  g('K2')   := to_char(v_comp2);
  g('NOT')  := to_char(v_not);
  g('BEN')  := to_char(v_ben);
  g('BENB') := to_char(v_benb);
  g('EG1')  := to_char(v_eg1);
  g('EG2')  := to_char(v_eg2);
  g('EG3')  := to_char(v_eg3);
  g('PG1')  := to_char(v_pg1);
  g('PG2')  := to_char(v_pg2);
  g('K4')   := to_char(v_comp4);
  g('U2')   := to_char(v_usr2);
  g('PLAN') := to_char(v_plan);
  g('CFG')  := to_char(v_cfg);
  g('PED')  := to_char(v_ped);

  dbms_output.put_line('--- Pruebas ---');

  -- -------------------------------------------------------------------
  -- Empresas, personas y usuarios
  -- -------------------------------------------------------------------
  esperar('Empresa sin regimen', -1400,
    q'[insert into empresa (nombre, id_tipo_prestadora) values ('Sin regimen', (select id_tipo_prestadora from tipo_prestadora where codigo = 'OTROS'))]');

  esperar('Cedula repetida en la misma empresa', -1,
    q'[insert into persona (id_empresa, nombre, apellido, cedula) values ({E}, 'Otra', 'Persona', '1111111')]');

  esperar('Usuario con una persona de otra empresa', -2291,
    q'[insert into usuario (id_empresa, id_persona, nombre_usuario, clave_hash) values ({E}, {PB}, 'usuario_humo', 'HASH')]');

  -- -------------------------------------------------------------------
  -- Planes, nodos y dispositivos
  -- -------------------------------------------------------------------
  esperar('Segunda suscripcion activa de una empresa', -1,
    q'[insert into suscripcion (id_empresa, id_plan, id_usuario) values ({E}, (select id_plan from plan_servicio where codigo = 'ESTANDAR'), {U})]');

  esperar('Nodo en un plan sin medicion', -20011,
    q'[insert into nodo (id_empresa, id_conexion, id_pasarela, codigo) values ({EB}, {CONB}, {PASB}, 'NODO-HB')]');

  esperar('Segundo nodo activo en una conexion', -1,
    q'[insert into nodo (id_empresa, id_conexion, id_pasarela, codigo) values ({E}, {C1}, {PAS}, 'NODO-H1B')]');

  esperar('Placa LoRa sin identidad ni clave', -20005,
    q'[insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie) values ({E}, (select id_tipo_dispositivo from tipo_dispositivo where codigo = 'LORA'), 'Heltec', 'SN-HX-L2')]');

  esperar('Caudalimetro con identidad LoRa', -20006,
    q'[insert into dispositivo (id_empresa, id_tipo_dispositivo, modelo, numero_serie, id_lora) values ({E}, (select id_tipo_dispositivo from tipo_dispositivo where codigo = 'CAUDALIMETRO'), 'YF-S201', 'SN-HX-C2', 'LORA-HX2')]');

  esperar('Caudalimetro en una pasarela', -20001,
    q'[insert into pasarela_dispositivo (id_empresa, id_pasarela, id_dispositivo, id_tipo_dispositivo, id_usuario) select {E}, {PAS}, d.id_dispositivo, d.id_tipo_dispositivo, {U} from dispositivo d where d.id_dispositivo = {CAUD}]');

  esperar('Raspberry en un nodo', -20002,
    q'[insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario) select {E}, {N1}, d.id_dispositivo, d.id_tipo_dispositivo, {U} from dispositivo d where d.id_dispositivo = {PI}]');

  esperar('Calibrar una placa LoRa', -20007,
    q'[insert into calibracion (id_empresa, id_dispositivo, id_usuario, volumen_patron_l, volumen_medido_l) values ({E}, {LORA}, {U}, 1000, 1000)]');

  esperar('Contador de mensaje repetido (anti-repeticion)', -1,
    q'[insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, fecha_medicion) values ({E}, {N1}, {CAUD}, 1, 120, systimestamp)]');

  -- -------------------------------------------------------------------
  -- Tarifas
  -- -------------------------------------------------------------------
  esperar('Tarifa creada ya vigente', -20014,
    q'[insert into tarifa (id_empresa, id_usuario, consumo_base_m3, estado, resolucion_erssan, fecha_aprobacion, fecha_vigencia_desde) values ({E}, {U}, 15, 'VIGENTE', 'RES-X', sysdate, trunc(sysdate))]');

  esperar('Aprobar una tarifa sin cargo fijo', -20014,
    q'[update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-Y', fecha_aprobacion = sysdate where id_tarifa = {TAR2}]');

  esperar('Cargo de tarifa con valor cero', -2290,
    q'[insert into tarifa_cargo (id_tarifa, id_tipo_cargo, id_empresa, valor_gs) select {TAR2}, id_tipo_cargo, {E}, 0 from tipo_cargo where codigo = 'CARGO_FIJO']');

  esperar('Aprobar cargo variable en un plan sin medicion', -20016,
    q'[update tarifa set estado = 'VIGENTE', resolucion_erssan = 'RES-Z', fecha_aprobacion = sysdate where id_tarifa = {TARB}]');

  esperar('Modificar un cargo de una tarifa aprobada', -20015,
    q'[update tarifa_cargo set valor_gs = 1 where id_tarifa = {TAR}]');

  -- -------------------------------------------------------------------
  -- Comprobantes y pagos
  -- -------------------------------------------------------------------
  esperar('Dos comprobantes mensuales del mismo periodo', -1,
    q'[insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo, consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento) values ({E}, {C1}, {P1}, {TAR}, {U}, 'HX-0003', 'MENSUAL', date '2026-09-01', 0, 20000, timestamp '2026-10-01 00:00:00', date '2026-10-10')]');

  esperar('Dos cargos de conexion para la misma conexion', -1,
    q'[insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo, consumo_m3, monto_total_gs, fecha_emision, fecha_vencimiento) values ({E}, {C1}, {P1}, {TAR}, {U}, 'HX-0004', 'CONEXION', date '2026-09-01', 0, 150000, timestamp '2026-09-16 08:00:00', date '2026-09-25')]');

  esperar('Pago sin referencia ni numero de recibo', -2290,
    q'[insert into pago (id_empresa, id_conexion, id_usuario, monto_gs, medio_pago) values ({E}, {C1}, {U}, 100, 'EFECTIVO')]');

  -- -------------------------------------------------------------------
  -- Mora, corte y reactivacion
  -- -------------------------------------------------------------------
  esperar('Corte automatico ejecutado sin indicar el nodo', -2290,
    q'[insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora, fecha_programada, fecha_ejecucion) values ({E}, {C1}, {K1}, {U}, 'CORTE', 'EJECUTADO', 105, systimestamp, systimestamp)]');

  esperar('Reactivar con comprobantes con saldo pendiente', -20017,
    q'[insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora, fecha_ejecucion, medio) values ({E}, {C1}, {K1}, {U}, 'REACTIVACION', 'EJECUTADO', 0, systimestamp, 'MANUAL')]');

  -- -------------------------------------------------------------------
  -- Parametros e interes por mora
  -- -------------------------------------------------------------------
  esperar('Parametro fuera del rango permitido', -20008,
    q'[insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario) select {E}, id_parametro, 31, {U} from parametro where codigo = 'DIAS_VENCIMIENTO']');

  esperar('Gracia de corte menor a 15 dias (Ley 1614, art. 54)', -20008,
    q'[insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario) select {E}, id_parametro, 10, {U} from parametro where codigo = 'DIAS_GRACIA_CORTE']');

  esperar('Mora de corte menor a 92 dias (Ley 1614, art. 54)', -20008,
    q'[insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario) select {E}, id_parametro, 60, {U} from parametro where codigo = 'DIAS_MORA_CORTE']');

  esperar('Vencimiento menor a 10 dias (Ley 1614, art. 35 g)', -20008,
    q'[insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario) select {E}, id_parametro, 5, {U} from parametro where codigo = 'DIAS_VENCIMIENTO']');

  esperar('Interes moratorio por encima de la tasa del BCP', -20019,
    q'[insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario) select {E}, id_parametro, 99, {U} from parametro where codigo = 'INTERES_MORA_ANUAL_PCT']');

  esperar('Tasa del BCP cargada por una prestadora', -20018,
    q'[insert into parametro_empresa (id_empresa, id_parametro, valor, id_usuario) select {E}, id_parametro, 5, {U} from parametro where codigo = 'TASA_ACTIVA_BCP_PCT']');

  -- -------------------------------------------------------------------
  -- Auditoria de solo insercion
  -- -------------------------------------------------------------------
  esperar('Auditoria de la aplicacion: modificar', -20010,
    q'[update auditoria_aplicativo set detalle = 'alterado' where accion = 'PRUEBA' and id_empresa = {E}]');

  esperar('Auditoria de la aplicacion: borrar', -20010,
    q'[delete from auditoria_aplicativo where accion = 'PRUEBA' and id_empresa = {E}]');

  esperar('Auditoria de la base: modificar', -20010,
    q'[update auditoria_db set detalle = 'alterado' where evento = 'PRUEBA' and id_empresa = {E}]');

  -- -------------------------------------------------------------------
  -- Notificaciones, alertas y conciliacion
  -- -------------------------------------------------------------------
  esperar('Dos envios por el mismo canal en una notificacion', -1,
    q'[insert into notificacion_envio (id_empresa, id_notificacion, canal, destino, mensaje) values ({E}, {NOT}, 'CORREO', 'prueba@example.com', 'Repetido')]');

  esperar('Dos alertas abiertas del mismo tipo en un nodo', -1,
    q'[insert into alerta_nodo (id_empresa, id_nodo, id_tipo_alerta) select {E}, {N1}, id_tipo_alerta from tipo_alerta where codigo = 'SIN_COMUNICACION']');

  esperar('Conciliacion con la misma referencia externa', -1,
    q'[insert into pago_conciliacion (id_empresa, referencia_externa, monto_gs, motivo) values ({E}, 'TX-HX1', 1000, 'COMPROBANTE_INEXISTENTE')]');

  -- -------------------------------------------------------------------
  -- Egresos
  -- -------------------------------------------------------------------
  esperar('Confirmar un egreso con menos cuotas que las indicadas', -20020,
    q'[update egreso set estado = 'PENDIENTE' where id_egreso = {EG1}]');

  esperar('Confirmar un egreso cuyas cuotas no suman el total', -20021,
    q'[update egreso set estado = 'PENDIENTE' where id_egreso = {EG2}]');

  esperar('Pagar una cuota de un egreso en borrador', -20027,
    q'[update egreso_cuota set estado = 'PAGADA', fecha_pago = sysdate, medio_pago = 'EFECTIVO', id_usuario_pago = {U} where id_egreso = {EG1}]');

  esperar('Anular un egreso sin motivo', -2290,
    q'[update egreso set estado = 'ANULADO' where id_egreso = {EG1}]');

  esperar('Mismo comprobante del mismo beneficiario', -1,
    q'[insert into egreso (id_empresa, id_categoria_egreso, id_beneficiario, id_usuario, numero_comprobante, fecha_comprobante, descripcion, monto_total_gs) select {E}, id_categoria_egreso, {BEN}, {U}, 'EG-0003', date '2026-10-05', 'Repetido', 1000 from categoria_egreso where codigo = 'OTROS']');

  esperar('Egreso con un beneficiario de otra empresa', -2291,
    q'[insert into egreso (id_empresa, id_categoria_egreso, id_beneficiario, id_usuario, numero_comprobante, fecha_comprobante, descripcion, monto_total_gs) select {E}, id_categoria_egreso, {BENB}, {U}, 'EG-0009', date '2026-10-05', 'Cruzado', 1000 from categoria_egreso where codigo = 'OTROS']');

  esperar('Cambiar el monto de un egreso confirmado', -20026,
    q'[update egreso set monto_total_gs = 1 where id_egreso = {EG3}]');

  esperar('Agregar una cuota a un egreso confirmado', -20027,
    q'[insert into egreso_cuota (id_empresa, id_egreso, nro_cuota, fecha_vencimiento, monto_gs) values ({E}, {EG3}, 2, date '2026-11-25', 1000)]');

  esperar('Agregar detalle a un egreso confirmado', -20028,
    q'[insert into detalle_egreso (id_empresa, id_egreso, descripcion, cantidad, precio_unitario_gs, subtotal_gs) values ({E}, {EG3}, 'Extra', 1, 1000, 1000)]');

  esperar('Pasar a pagado un egreso con cuotas pendientes', -20024,
    q'[update egreso set estado = 'PAGADO' where id_egreso = {EG3}]');

  esperar('Anular un egreso con cuotas pendientes', -20025,
    q'[update egreso set estado = 'ANULADO', motivo_anulacion = 'Prueba', id_usuario_anulacion = {U}, fecha_anulacion = systimestamp where id_egreso = {EG3}]');

  -- -------------------------------------------------------------------
  -- Pagos y su aplicacion a comprobantes
  -- -------------------------------------------------------------------
  esperar('Aplicar mas de lo que tiene el pago', -20031,
    q'[insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario) values ({E}, {C1}, {PG1}, {K1}, 60000, {U})]');

  esperar('Aplicar mas de lo que vale el comprobante', -20032,
    q'[insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario) values ({E}, {C1}, {PG1}, {K1}, 30000, {U})]');

  esperar('Aplicar un pago que sigue pendiente', -20033,
    q'[insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario) values ({E}, {C1}, {PG2}, {K1}, 10000, {U})]');

  esperar('Marcar pagado un comprobante sin pagos aplicados', -20035,
    q'[update comprobante set estado = 'PAGADO' where id_comprobante = {K1}]');

  -- Consumo base de la tarifa y tasa retributiva
  esperar('Tarifa sin consumo base', -1400,
    q'[insert into tarifa (id_empresa, id_usuario, fecha_vigencia_desde) values ({E}, {U}, trunc(sysdate) + 2)]');

  esperar('Consumo base negativo', -2290,
    q'[insert into tarifa (id_empresa, id_usuario, consumo_base_m3, fecha_vigencia_desde) values ({E}, {U}, -1, trunc(sysdate) + 2)]');

  esperar('Tasa retributiva por encima del 2 %', -2290,
    q'[insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan, fecha_vigencia_desde, id_usuario) select r.id_regimen, t.id_tipo_prestadora, 50, 2.5, 'RES-07', date '2026-01-01', {U} from regimen_prestacion r, tipo_prestadora t where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS']');

  esperar('Tasa retributiva con umbral negativo', -2290,
    q'[insert into tasa_retributiva (id_regimen, id_tipo_prestadora, conexiones_umbral, porcentaje, resolucion_erssan, fecha_vigencia_desde, id_usuario) select r.id_regimen, t.id_tipo_prestadora, -1, 1.5, 'RES-07', date '2026-01-01', {U} from regimen_prestacion r, tipo_prestadora t where r.codigo = 'PERMISIONARIO' and t.codigo = 'OTROS']');

  esperar('Comprobante con tasa mayor al 2 %', -2290,
    q'[insert into comprobante (id_empresa, id_conexion, id_persona, id_tarifa, id_usuario, numero, tipo, periodo, consumo_m3, monto_total_gs, tasa_retributiva_pct, tasa_retributiva_gs, fecha_emision, fecha_vencimiento) values ({E}, {C1}, {P1}, {TAR}, {U}, 'HX-0009', 'MENSUAL', date '2026-10-01', 0, 20600, 3, 600, timestamp '2026-11-01 00:00:00', date '2026-11-10')]');

  esperar('Parte de tasa mayor que la aplicacion', -2290,
    q'[insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, monto_tasa_gs, id_usuario) values ({E}, {C1}, {PG1}, {K1}, 10000, 11000, {U})]');

  esperar('Tasa percibida mayor que la facturada', -20041,
    q'[insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, monto_tasa_gs, id_usuario) values ({E}, {C1}, {PG1}, {K1}, 10000, 1, {U})]');

  -- Aplicacion vigente para las pruebas siguientes
  insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario)
  values (v_emp, v_con1, v_pg1, v_comp, 20000, v_usr);

  esperar('Repetir la aplicacion de un pago a un comprobante', -1,
    q'[insert into pago_aplicacion (id_empresa, id_conexion, id_pago, id_comprobante, monto_aplicado_gs, id_usuario) values ({E}, {C1}, {PG1}, {K1}, 1000, {U})]');

  esperar('Modificar una aplicacion de pago', -20037,
    q'[update pago_aplicacion set monto_aplicado_gs = 1 where id_pago = {PG1}]');

  esperar('Modificar el monto de un pago confirmado', -20038,
    q'[update pago set monto_gs = 1 where id_pago = {PG1}]');

  esperar('Anular un pago con aplicaciones vigentes', -20036,
    q'[update pago set estado = 'ANULADO', motivo_anulacion = 'Prueba', id_usuario_anulacion = {U}, fecha_anulacion = systimestamp where id_pago = {PG1}]');

  -- -------------------------------------------------------------------
  -- Ordenes a los nodos y estado que reporta el nodo
  -- -------------------------------------------------------------------
  esperar('Orden a un nodo que todavia no esta activo', -20042,
    q'[insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen) values ({E}, {N1}, {U}, 'CERRAR', 'MANUAL')]');

  update nodo set estado = 'ACTIVO' where id_nodo = v_nodo1;

  insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_nodo, id_usuario, tipo, dias_mora, fecha_programada)
  values (v_emp, v_con1, v_comp2, v_nodo1, v_usr, 'CORTE', 93, systimestamp);
  select id_evento into v_ev1 from evento_servicio where id_empresa = v_emp and id_nodo = v_nodo1;
  g('EV1') := to_char(v_ev1);

  esperar('Orden automatica sin evento de servicio', -2290,
    q'[insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen) values ({E}, {N1}, {U}, 'CERRAR', 'AUTOMATICA')]');

  esperar('Orden de apertura para un evento de corte', -20043,
    q'[insert into orden_nodo (id_empresa, id_nodo, id_evento, id_usuario, tipo, origen) values ({E}, {N1}, {EV1}, {U}, 'ABRIR', 'AUTOMATICA')]');

  esperar('Orden que nace ya enviada', -20044,
    q'[insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen, estado, fecha_envio) values ({E}, {N1}, {U}, 'CERRAR', 'MANUAL', 'ENVIADA', systimestamp)]');

  insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen)
  values (v_emp, v_nodo1, v_usr, 'CERRAR', 'MANUAL');
  select id_orden into v_ord from orden_nodo where id_empresa = v_emp and id_nodo = v_nodo1;
  g('ORD') := to_char(v_ord);

  esperar('Segunda orden abierta para el mismo nodo', -1,
    q'[insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen) values ({E}, {N1}, {U}, 'ABRIR', 'MANUAL')]');

  esperar('Confirmar una orden que nunca se envio', -20044,
    q'[update orden_nodo set estado = 'CONFIRMADA', fecha_confirmacion = systimestamp, estado_valvula_confirmado = 'CERRADA' where id_orden = {ORD}]');

  esperar('Cambiar el tipo de una orden', -20045,
    q'[update orden_nodo set tipo = 'ABRIR' where id_orden = {ORD}]');

  esperar('Corte por nodo ejecutado sin orden confirmada', -20046,
    q'[update evento_servicio set estado = 'EJECUTADO', fecha_ejecucion = systimestamp where id_evento = {EV1}]');

  esperar('Senal de radio positiva', -2290,
    q'[insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l, fecha_medicion, rssi_dbm) values ({E}, {N1}, {CAUD}, 2, 100, 0, systimestamp, 50)]');

  esperar('Estado de valvula inexistente', -2290,
    q'[insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l, fecha_medicion, estado_valvula) values ({E}, {N1}, {CAUD}, 2, 100, 0, systimestamp, 'MEDIO')]');

  esperar('Bateria negativa', -2290,
    q'[insert into lectura (id_empresa, id_nodo, id_dispositivo, contador_mensaje, litros_acumulados, consumo_intervalo_l, fecha_medicion, bateria_mv) values ({E}, {N1}, {CAUD}, 2, 100, 0, systimestamp, -5)]');

  -- Planes de pago, intimacion, feriados, pago online y auditoria automatica
  esperar('Plan de pago que nace confirmado', -20052,
    q'[insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs, saldo_financiado_gs, cantidad_cuotas, estado, fecha_confirmacion) values ({E}, {C1}, {U}, 10000, 30, 3000, 7000, 2, 'PENDIENTE', systimestamp)]');

  esperar('Segundo plan de pago activo para la conexion', -1,
    q'[insert into plan_pago (id_empresa, id_conexion, id_usuario, deuda_total_gs, entrega_pct, entrega_gs, saldo_financiado_gs, cantidad_cuotas) values ({E}, {C2}, {U}, 10000, 30, 3000, 7000, 2)]');

  esperar('Incluir en el plan mas saldo del que debe el comprobante', -20054,
    q'[insert into plan_pago_comprobante (id_plan_pago, id_comprobante, id_empresa, id_conexion, saldo_incluido_gs) values ({PLAN}, {K4}, {E}, {C2}, 60000)]');

  esperar('Confirmar un plan sin comprobantes incluidos', -20047,
    q'[update plan_pago set estado = 'PENDIENTE', fecha_confirmacion = systimestamp where id_plan_pago = {PLAN}]');

  esperar('Intimacion con plazo menor al exigido', -20058,
    q'[insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs, plazo_dias, plazo_tipo, fecha_emision) values ({E}, {C2}, {U}, 'TELEGRAMA', 'TEL-HX-X', 20000, 10, 'HABILES', trunc(sysdate))]');

  esperar('Intimacion contada en dias corridos', -2290,
    q'[insert into intimacion (id_empresa, id_conexion, id_usuario, medio, numero_constancia, deuda_acumulada_gs, plazo_dias, plazo_tipo, fecha_emision) values ({E}, {C2}, {U}, 'TELEGRAMA', 'TEL-HX-Y', 20000, 15, 'CORRIDOS', trunc(sysdate))]');

  esperar('Feriado cargado por una prestadora', -20057,
    q'[insert into feriado (fecha, descripcion, id_usuario, fuente) values (date '2028-12-25', 'Prueba', {U2}, 'Prueba')]');

  esperar('Plazo en un ano sin calendario de feriados', -20062,
    q'[begin dbms_output.put_line(to_char(fn_fecha_limite(date '2030-01-04', 5, 'HABILES'))); end;]');

  esperar('Corte sin intimacion notificada', -20061,
    q'[insert into evento_servicio (id_empresa, id_conexion, id_comprobante, id_usuario, tipo, estado, dias_mora, fecha_programada, fecha_ejecucion, medio) values ({E}, {C2}, {K4}, {U}, 'CORTE', 'EJECUTADO', 93, systimestamp, systimestamp, 'MANUAL')]');

  esperar('Simulador de pago configurado en produccion', -20063,
    q'[insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, id_usuario) values ({E}, (select id_proveedor from proveedor_pago where codigo = 'SIMULADOR'), 'PRODUCCION', '0123456789abcdef0123456789ABCDEF', 'https://ejemplo.invalid', {U})]');

  esperar('Pedido de pago que nace aprobado', -20066,
    q'[insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, estado) values ({E}, {C2}, {CFG}, {U}, 20000, 'APROBADO')]');

  esperar('Segundo pedido de pago abierto para la conexion', -1,
    q'[insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs) values ({E}, {C1}, {CFG}, {U}, 5000)]');

  esperar('Aprobar un pedido de pago sin pago confirmado', -20067,
    q'[update pedido_pago set estado = 'APROBADO', codigo_respuesta = '00', fecha_respuesta = systimestamp where id_pedido = {PED}]');

  esperar('Modificar la traza de pagos online', -20065,
    q'[update evento_pago set resultado = 'ERROR' where id_empresa = {E}]');

  comprobar('Alta de persona auditada automaticamente',
    q'[select count(*) from auditoria_aplicativo where id_empresa = {E} and entidad = 'PERSONA' and accion = 'INSERT']', 1);

  update usuario set clave_hash = 'OTRO_HASH_HUMO' where id_usuario = v_usr2;
  comprobar('Cambio de clave auditado sin mostrar el valor',
    q'[select count(*) from auditoria_aplicativo where id_empresa = {E} and entidad = 'USUARIO' and detalle = 'clave_hash' and valor_nuevo = '***']', 1);
  comprobar('La clave real no aparece en la auditoria',
    q'[select count(*) from auditoria_aplicativo where id_empresa = {E} and (valor_anterior like '%HASH_HUMO%' or valor_nuevo like '%HASH_HUMO%')]', 0);

  -- Esta prueba va al final porque cierra la suscripcion activa de la empresa
  update suscripcion set fecha_fin = systimestamp, motivo = 'Prueba de baja'
   where id_empresa = v_emp and fecha_fin is null;
  esperar('Bajar a un plan sin medicion con nodos activos', -20012,
    q'[insert into suscripcion (id_empresa, id_plan, id_usuario) values ({E}, (select id_plan from plan_servicio where codigo = 'BASICO'), {U})]');

  dbms_output.put_line('--- Resultado: ' || v_ok || ' correctas, ' || v_fallo || ' con fallo ---');

  rollback;
  dbms_output.put_line('Rollback hecho: no quedaron datos de prueba.');
end;
/

prompt 08_prueba_humo.sql terminado
