-- 13A-3: pruebas funcionales de PKG_NODO. Todo se deshace al final con rollback.
set serveroutput on size unlimited
set verify off

declare
  v_emp   number;
  v_usr   number;
  v_per   number;
  v_pas   number;
  v_con   number;
  v_nodo  number;
  v_caud  number;
  v_base  timestamp := cast(systimestamp as timestamp) - interval '2' hour;
  v_res   varchar2(30);
  v_mot   varchar2(300);
  v_id    number;
  v_id2   number;
  v_n     number;
  v_txt   varchar2(100);
  v_total number := 0;
  v_ok    number := 0;

  procedure chk(p_nombre varchar2, p_cond boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_cond then
      v_ok := v_ok + 1;
      dbms_output.put_line('OK     ' || p_nombre);
    else
      dbms_output.put_line('FALLO  ' || p_nombre || ' -> ' || p_detalle);
    end if;
  end;

  procedure leer(p_codigo varchar2, p_cont number, p_litros number, p_fecha timestamp,
                 p_valvula varchar2 default 'DESCONOCIDA') is
  begin
    pkg_nodo.recibir_lectura(v_emp, p_codigo, p_cont, p_litros, p_fecha, p_valvula,
                             null, null, null, null, v_res, v_mot, v_id);
    dbms_output.put_line('       nodo ' || p_codigo || ' contador ' || p_cont || ' -> ' || v_res || ' | ' || v_mot);
  end;
begin
  dbms_output.put_line('Zona horaria de la sesion: ' || sessiontimezone || ' | de la base: ' || dbtimezone);
  -- Fixture sobre Pytyvora (se deshace al final)
  select id_empresa into v_emp from empresa where nombre = 'Pytyvora';
  -- El usuario del sistema pertenece a la empresa 'Plataforma'
  select id_usuario into v_usr from usuario where nombre_usuario = 'proceso_sistema';
  insert into persona (id_empresa, nombre, apellido, cedula) values (v_emp, 'Persona', 'Prueba13A', '9999913');
  select id_persona into v_per from persona where id_empresa = v_emp and cedula = '9999913';
  -- Pytyvora esta en plan Basico (sin medicion): para la prueba pasa a Estandar (se deshace al final)
  update suscripcion set fecha_fin = systimestamp, motivo = 'Prueba 13A' where id_empresa = v_emp and fecha_fin is null;
  insert into suscripcion (id_empresa, id_plan, id_usuario, motivo)
    select v_emp, id_plan, v_usr, 'Prueba 13A' from plan_servicio where codigo = 'ESTANDAR';
  insert into pasarela (id_empresa, nombre) values (v_emp, 'Pasarela prueba 13A');
  select id_pasarela into v_pas from pasarela where id_empresa = v_emp and nombre = 'Pasarela prueba 13A';
  insert into conexion (id_empresa, id_persona, codigo, direccion) values (v_emp, v_per, 'CON-13A', 'Prueba 13A');
  select id_conexion into v_con from conexion where id_empresa = v_emp and codigo = 'CON-13A';
  insert into nodo (id_empresa, id_conexion, id_pasarela, codigo, estado) values (v_emp, v_con, v_pas, 'NODO-13A', 'ACTIVO');
  select id_nodo into v_nodo from nodo where id_empresa = v_emp and codigo = 'NODO-13A';
  select id_dispositivo into v_caud from dispositivo where id_empresa = v_emp and numero_serie = 'SN-CAUD-001';
  insert into nodo_dispositivo (id_empresa, id_nodo, id_dispositivo, id_tipo_dispositivo, id_usuario)
    select v_emp, v_nodo, d.id_dispositivo, d.id_tipo_dispositivo, v_usr from dispositivo d where d.id_dispositivo = v_caud;
  insert into calibracion (id_empresa, id_dispositivo, id_usuario, volumen_patron_l, volumen_medido_l)
    values (v_emp, v_caud, v_usr, 1000, 1000);

  -- T1 primera lectura
  leer('NODO-13A', 1, 100, v_base);
  select max(consumo_intervalo_l) into v_n from lectura where id_lectura = v_id;
  chk('T1 primera lectura aceptada, sin consumo previo', v_res = 'ACEPTADA' and v_n is null, v_res || '/' || v_mot);

  -- T2 consumo normal
  leer('NODO-13A', 2, 130, v_base + interval '1' minute);
  v_id2 := v_id;
  select consumo_intervalo_l into v_n from lectura where id_lectura = v_id;
  chk('T2 consumo del intervalo = 30 L', v_res = 'ACEPTADA' and v_n = 30, v_res || '/' || v_n);

  -- T3 retransmision identica
  leer('NODO-13A', 2, 130, v_base + interval '1' minute);
  chk('T3 retransmision identica es idempotente (misma lectura)', v_res = 'REPETIDA_IDEMPOTENTE' and v_id = v_id2, v_res || '/' || v_mot);

  -- T4 mismo contador con otros valores (debe descartarse y alertar)
  leer('NODO-13A', 2, 999, v_base + interval '1' minute);
  select count(*) into v_n from alerta_nodo a join tipo_alerta t on t.id_tipo_alerta = a.id_tipo_alerta
   where a.id_nodo = v_nodo and t.codigo = 'REPLAY_DETECTADO' and a.estado <> 'RESUELTA';
  chk('T4 contador repetido con otros valores: descartado y alerta de replay',
      v_res = 'DESCARTADA' and v_mot = 'CONTADOR_REPETIDO_DISTINTO' and v_n = 1, v_res || '/' || v_mot || '/alertas=' || v_n);

  -- T5 reinicio del medidor
  leer('NODO-13A', 3, 20, v_base + interval '2' minute);
  select consumo_intervalo_l || '/' || reinicio_contador into v_txt from lectura where id_lectura = v_id;
  chk('T5 acumulado baja: reinicio marcado y consumo = 20', v_res = 'ACEPTADA' and v_txt = '20/S', v_res || '/' || v_txt);

  -- T6 lecturas fuera de orden: llega 5 antes que 4
  leer('NODO-13A', 5, 70, v_base + interval '4' minute);
  leer('NODO-13A', 4, 40, v_base + interval '3' minute);
  select consumo_intervalo_l into v_n from lectura where id_nodo = v_nodo and contador_mensaje = 5;
  select consumo_intervalo_l into v_id2 from lectura where id_nodo = v_nodo and contador_mensaje = 4;
  chk('T6 fuera de orden: la 4 consume 20 y la 5 se recalcula a 30', v_id2 = 20 and v_n = 30, 'c4=' || v_id2 || ' c5=' || v_n);

  -- T7 nodo desconocido
  leer('NODO-NO-EXISTE', 1, 10, v_base);
  chk('T7 nodo desconocido se descarta', v_res = 'DESCARTADA' and v_mot = 'NODO_DESCONOCIDO', v_res || '/' || v_mot);

  -- T8 litros negativos
  leer('NODO-13A', 6, -5, v_base + interval '5' minute);
  chk('T8 litros negativos: formato invalido', v_res = 'DESCARTADA' and v_mot = 'FORMATO_INVALIDO', v_res || '/' || v_mot);

  -- T9 fecha en el futuro
  leer('NODO-13A', 6, 80, cast(systimestamp as timestamp) + interval '1' hour);
  chk('T9 fecha futura: formato invalido', v_res = 'DESCARTADA' and v_mot = 'FORMATO_INVALIDO', v_res || '/' || v_mot);

  -- T10 estado de valvula inexistente
  leer('NODO-13A', 6, 80, v_base + interval '5' minute, 'MEDIO_ABIERTA');
  chk('T10 estado de valvula invalido', v_res = 'DESCARTADA' and v_mot = 'FORMATO_INVALIDO', v_res || '/' || v_mot);

  -- T11 nodo en falla que vuelve a comunicar: se recupera y se resuelve la alerta
  update nodo set estado = 'EN_FALLA' where id_nodo = v_nodo;
  insert into alerta_nodo (id_empresa, id_nodo, id_tipo_alerta, detalle)
    select v_emp, v_nodo, id_tipo_alerta, 'Prueba 13A' from tipo_alerta where codigo = 'SIN_COMUNICACION';
  leer('NODO-13A', 6, 80, v_base + interval '5' minute);
  select estado into v_txt from nodo where id_nodo = v_nodo;
  select count(*) into v_n from alerta_nodo a join tipo_alerta t on t.id_tipo_alerta = a.id_tipo_alerta
   where a.id_nodo = v_nodo and t.codigo = 'SIN_COMUNICACION' and a.estado = 'RESUELTA';
  chk('T11 nodo en falla vuelve: ACTIVO y alerta resuelta', v_res = 'ACEPTADA' and v_txt = 'ACTIVO' and v_n = 1, v_res || '/' || v_txt || '/res=' || v_n);

  -- T12 orden de cierre enviada se confirma con la valvula cerrada
  insert into orden_nodo (id_empresa, id_nodo, id_usuario, tipo, origen, contador_orden, estado)
    values (v_emp, v_nodo, v_usr, 'CERRAR', 'MANUAL', 0, 'PENDIENTE');
  update orden_nodo set estado = 'ENVIADA', fecha_envio = v_base + interval '5' minute where id_nodo = v_nodo;
  leer('NODO-13A', 7, 85, v_base + interval '6' minute, 'CERRADA');
  select estado into v_txt from orden_nodo where id_nodo = v_nodo;
  chk('T12 orden CERRAR confirmada por la lectura con valvula CERRADA', v_res = 'ACEPTADA' and v_txt = 'CONFIRMADA', v_res || '/' || v_txt);

  -- T13 nodo inactivo
  update nodo set estado = 'INACTIVO' where id_nodo = v_nodo;
  leer('NODO-13A', 8, 90, v_base + interval '7' minute);
  chk('T13 nodo inactivo: se descarta', v_res = 'DESCARTADA' and v_mot = 'NODO_NO_ACTIVO', v_res || '/' || v_mot);

  dbms_output.put_line('------');
  dbms_output.put_line('Resultado: ' || v_ok || ' de ' || v_total || ' pruebas correctas');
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
