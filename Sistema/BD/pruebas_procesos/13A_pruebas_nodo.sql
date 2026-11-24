-- 13A-3: pruebas funcionales de PKG_NODO. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_id_empresa   number;
  v_id_usuario_sistema   number;
  v_id_persona   number;
  v_id_pasarela   number;
  v_id_conexion   number;
  v_id_nodo  number;
  v_id_dispositivo_caudalimetro  number;
  v_fecha_base  timestamp := cast(systimestamp as timestamp) - interval '2' hour;
  v_resultado   varchar2(30);
  v_motivo   varchar2(300);
  v_id_lectura    number;
  v_id_lectura_segunda   number;
  v_cantidad     number;
  v_texto   varchar2(100);
  v_pruebas_total number := 0;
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

  procedure leer(p_codigo varchar2, p_contador number, p_litros number, p_fecha_medicion timestamp,
                 p_estado_valvula varchar2 default 'DESCONOCIDA') is
  begin
    pkg_nodo.recibir_lectura(v_id_empresa, p_codigo, p_contador, p_litros, p_fecha_medicion, p_estado_valvula,
                             null, null, null, null, v_resultado, v_motivo, v_id_lectura);
    dbms_output.put_line('       nodo ' || p_codigo || ' contador ' || p_contador || ' -> ' || v_resultado || ' | ' || v_motivo);
  end;
begin
  dbms_output.put_line('Zona horaria de la sesion: ' || sessiontimezone || ' | de la base: ' || dbtimezone);
  -- Fixture sobre Pytyvora (se deshace al final)
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  -- El usuario del sistema pertenece a la empresa 'Plataforma'
  select id_usuario into v_id_usuario_sistema from usuario where nombre_usuario = 'proceso_sistema';
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_id_empresa, 'Persona', 'Prueba13A', '9999913');
  select id_persona into v_id_persona from persona where id_empresa = v_id_empresa and cedula = '9999913';
  -- Pytyvora esta en plan Basico (sin medicion): para la prueba pasa a Estandar (se deshace al final)
  update suscripcion set fecha_fin = systimestamp, motivo = 'Prueba 13A' where id_empresa = v_id_empresa and fecha_fin is null;
  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
    select v_id_empresa, id_plan, v_id_usuario_sistema, 'Prueba 13A' from plan_servicio where codigo = 'ESTANDAR';
  insert into pasarela (id_empresa, nombre) values (v_id_empresa, 'Pasarela prueba 13A');
  select id_pasarela into v_id_pasarela from pasarela where id_empresa = v_id_empresa and nombre = 'Pasarela prueba 13A';
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_id_empresa, v_id_persona, 'CON-13A', 'Prueba 13A');
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'CON-13A';
  insert into nodo (id_empresa, id_conexion, id_pasarela, codigo, estado) values (v_id_empresa, v_id_conexion, v_id_pasarela, 'NODO-13A', 'ACTIVO');
  select id_nodo into v_id_nodo from nodo where id_empresa = v_id_empresa and codigo = 'NODO-13A';
  select id_dispositivo into v_id_dispositivo_caudalimetro from dispositivo where id_empresa = v_id_empresa and numero_serie = 'SN-CAUD-001';
  insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario)
    select v_id_empresa, v_id_nodo, d.id_dispositivo, d.id_tipo_dispositivo, v_id_usuario_sistema from dispositivo d where d.id_dispositivo = v_id_dispositivo_caudalimetro;
  insert into calibracion (id_empresa, id_dispositivo, id_usuario, volumen_patron_l, volumen_medido_l)
    values (v_id_empresa, v_id_dispositivo_caudalimetro, v_id_usuario_sistema, 1000, 1000);

  -- T1 primera lectura
  leer('NODO-13A', 1, 100, v_fecha_base);
  select max(consumo_intervalo_l) into v_cantidad from lectura where id_lectura = v_id_lectura;
  verificar('T1 primera lectura aceptada, sin consumo previo', v_resultado = 'ACEPTADA' and v_cantidad is null, v_resultado || '/' || v_motivo);

  -- T2 consumo normal
  leer('NODO-13A', 2, 130, v_fecha_base + interval '1' minute);
  v_id_lectura_segunda := v_id_lectura;
  select consumo_intervalo_l into v_cantidad from lectura where id_lectura = v_id_lectura;
  verificar('T2 consumo del intervalo = 30 L', v_resultado = 'ACEPTADA' and v_cantidad = 30, v_resultado || '/' || v_cantidad);

  -- T3 retransmision identica
  leer('NODO-13A', 2, 130, v_fecha_base + interval '1' minute);
  verificar('T3 retransmision identica es idempotente (misma lectura)', v_resultado = 'REPETIDA_IDEMPOTENTE' and v_id_lectura = v_id_lectura_segunda, v_resultado || '/' || v_motivo);

  -- T4 mismo contador con otros valores (debe descartarse y alertar)
  leer('NODO-13A', 2, 999, v_fecha_base + interval '1' minute);
  select count(*) into v_cantidad from alerta_nodo a join tipo_alerta t on t.id_tipo_alerta = a.id_tipo_alerta
   where a.id_nodo = v_id_nodo and t.codigo = 'REPLAY_DETECTADO' and a.estado <> 'RESUELTA';
  verificar('T4 contador repetido con otros valores: descartado y alerta de replay',
      v_resultado = 'DESCARTADA' and v_motivo = 'CONTADOR_REPETIDO_DISTINTO' and v_cantidad = 1, v_resultado || '/' || v_motivo || '/alertas=' || v_cantidad);

  -- T5 reinicio del medidor
  leer('NODO-13A', 3, 20, v_fecha_base + interval '2' minute);
  select consumo_intervalo_l || '/' || reinicio_contador into v_texto from lectura where id_lectura = v_id_lectura;
  verificar('T5 acumulado baja: reinicio marcado y consumo = 20', v_resultado = 'ACEPTADA' and v_texto = '20/S', v_resultado || '/' || v_texto);

  -- T6 lecturas fuera de orden: llega 5 antes que 4
  leer('NODO-13A', 5, 70, v_fecha_base + interval '4' minute);
  leer('NODO-13A', 4, 40, v_fecha_base + interval '3' minute);
  select consumo_intervalo_l into v_cantidad from lectura where id_nodo = v_id_nodo and contador_mensaje = 5;
  select consumo_intervalo_l into v_id_lectura_segunda from lectura where id_nodo = v_id_nodo and contador_mensaje = 4;
  verificar('T6 fuera de orden: la 4 consume 20 y la 5 se recalcula a 30', v_id_lectura_segunda = 20 and v_cantidad = 30, 'c4=' || v_id_lectura_segunda || ' c5=' || v_cantidad);

  -- T7 nodo desconocido
  leer('NODO-NO-EXISTE', 1, 10, v_fecha_base);
  verificar('T7 nodo desconocido se descarta', v_resultado = 'DESCARTADA' and v_motivo = 'NODO_DESCONOCIDO', v_resultado || '/' || v_motivo);

  -- T8 litros negativos
  leer('NODO-13A', 6, -5, v_fecha_base + interval '5' minute);
  verificar('T8 litros negativos: formato invalido', v_resultado = 'DESCARTADA' and v_motivo = 'FORMATO_INVALIDO', v_resultado || '/' || v_motivo);

  -- T9 fecha en el futuro
  leer('NODO-13A', 6, 80, cast(systimestamp as timestamp) + interval '1' hour);
  verificar('T9 fecha futura: formato invalido', v_resultado = 'DESCARTADA' and v_motivo = 'FORMATO_INVALIDO', v_resultado || '/' || v_motivo);

  -- T10 estado de valvula inexistente
  leer('NODO-13A', 6, 80, v_fecha_base + interval '5' minute, 'MEDIO_ABIERTA');
  verificar('T10 estado de valvula invalido', v_resultado = 'DESCARTADA' and v_motivo = 'FORMATO_INVALIDO', v_resultado || '/' || v_motivo);

  -- T11 nodo en falla que vuelve a comunicar: se recupera y se resuelve la alerta
  update nodo set estado = 'EN_FALLA' where id_nodo = v_id_nodo;
  insert into alerta_nodo (id_empresa, id_nodo, id_tipo_alerta, detalle)
    select v_id_empresa, v_id_nodo, id_tipo_alerta, 'Prueba 13A' from tipo_alerta where codigo = 'SIN_COMUNICACION';
  leer('NODO-13A', 6, 80, v_fecha_base + interval '5' minute);
  select estado into v_texto from nodo where id_nodo = v_id_nodo;
  select count(*) into v_cantidad from alerta_nodo a join tipo_alerta t on t.id_tipo_alerta = a.id_tipo_alerta
   where a.id_nodo = v_id_nodo and t.codigo = 'SIN_COMUNICACION' and a.estado = 'RESUELTA';
  verificar('T11 nodo en falla vuelve: ACTIVO y alerta resuelta', v_resultado = 'ACEPTADA' and v_texto = 'ACTIVO' and v_cantidad = 1, v_resultado || '/' || v_texto || '/res=' || v_cantidad);

  -- T12 orden de cierre enviada se confirma con la valvula cerrada
  insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen, contador_orden, estado)
    values (v_id_empresa, v_id_nodo, v_id_usuario_sistema, 'CERRAR', 'MANUAL', 0, 'PENDIENTE');
  update orden_nodo set estado = 'ENVIADA', fecha_envio = v_fecha_base + interval '5' minute where id_nodo = v_id_nodo;
  leer('NODO-13A', 7, 85, v_fecha_base + interval '6' minute, 'CERRADA');
  select estado into v_texto from orden_nodo where id_nodo = v_id_nodo;
  verificar('T12 orden CERRAR confirmada por la lectura con valvula CERRADA', v_resultado = 'ACEPTADA' and v_texto = 'CONFIRMADA', v_resultado || '/' || v_texto);

  -- T13 nodo inactivo
  update nodo set estado = 'INACTIVO' where id_nodo = v_id_nodo;
  leer('NODO-13A', 8, 90, v_fecha_base + interval '7' minute);
  verificar('T13 nodo inactivo: se descarta', v_resultado = 'DESCARTADA' and v_motivo = 'NODO_NO_ACTIVO', v_resultado || '/' || v_motivo);

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_pruebas_correctas || ' de ' || v_pruebas_total || ' pruebas correctas');
  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de la prueba.');
exception
  when others then
    dbms_output.put_line('ERROR INESPERADO: ' || sqlerrm);
    dbms_output.put_line(dbms_utility.format_error_backtrace);
    rollback;
end;
/

select count(*) as nodos_de_prueba_restantes from nodo where codigo = 'NODO-13A';
