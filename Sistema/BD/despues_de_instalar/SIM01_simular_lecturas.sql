-- SIM01: simulador de nodo. Genera lecturas de prueba para un nodo ACTIVO usando
-- PKG_NODO.RECIBIR_LECTURA, el mismo procedimiento que usa el servicio REST /v1/lecturas.
-- Las lecturas quedan guardadas (commit). Se puede correr varias veces: el contador y el
-- acumulado de litros continuan desde la ultima lectura del nodo.
-- Ejecutar como AGUATERA:  set define on  y  @despues_de_instalar/SIM01_simular_lecturas.sql

set define on
set serveroutput on size unlimited
set verify off
set feedback off

accept p_nodo     char   default 'NODO-0002' prompt 'Codigo del nodo [NODO-0002]: '
accept p_cantidad number default 8           prompt 'Cuantas lecturas generar (una cada 15 min hacia atras) [8]: '
accept p_litros   number default 25          prompt 'Litros promedio por intervalo de 15 min [25]: '
accept p_valvula  char   default 'ABIERTA'   prompt 'Estado de la valvula informado (ABIERTA/CERRADA) [ABIERTA]: '

declare
  c_empresa   constant number := 1;                    -- Pytyvora
  v_nodo      varchar2(50)  := upper(trim('&p_nodo'));
  v_n         pls_integer   := to_number('&p_cantidad');
  v_prom      number        := to_number('&p_litros');
  v_valv      varchar2(20)  := upper(trim('&p_valvula'));
  v_estado    nodo.estado%type;
  v_id_nodo   nodo.id_nodo%type;
  v_contador  number;
  v_litros    number;
  v_ahora     timestamp := cast(systimestamp at time zone 'UTC' as timestamp);
  v_fecha     timestamp;
  v_res       varchar2(30);
  v_mot       varchar2(500);
  v_id        number;
  v_ok        pls_integer := 0;
  v_mal       pls_integer := 0;
  v_consumo   number;
begin
  begin
    select id_nodo, estado into v_id_nodo, v_estado
      from nodo where id_empresa = c_empresa and codigo = v_nodo;
  exception when no_data_found then
    dbms_output.put_line('No existe el nodo ' || v_nodo || '.');
    return;
  end;
  if v_estado <> 'ACTIVO' then
    dbms_output.put_line('El nodo ' || v_nodo || ' esta ' || v_estado ||
                         '. Activelo desde la pagina Gestionar nodo antes de simular.');
    return;
  end if;
  if v_n is null or v_n < 1 or v_n > 500 or v_prom is null or v_prom < 0
     or v_valv not in ('ABIERTA','CERRADA') then
    dbms_output.put_line('Parametros invalidos (cantidad 1 a 500, litros >= 0, valvula ABIERTA o CERRADA).');
    return;
  end if;

  select nvl(max(contador_mensaje), 0) into v_contador from lectura where id_nodo = v_id_nodo;
  select nvl(max(litros_acumulados), 0) into v_litros   from lectura where id_nodo = v_id_nodo;

  for i in 1 .. v_n loop
    v_contador := v_contador + 1;
    v_consumo  := case when v_valv = 'CERRADA' then 0
                       else round(v_prom * dbms_random.value(0.6, 1.4), 3) end;
    v_litros   := v_litros + v_consumo;
    v_fecha    := v_ahora - numtodsinterval((v_n - i) * 15, 'MINUTE') - interval '1' minute;
    pkg_nodo.recibir_lectura(
      p_id_empresa        => c_empresa,
      p_codigo_nodo       => v_nodo,
      p_contador          => v_contador,
      p_litros_acumulados => v_litros,
      p_fecha_medicion    => v_fecha,
      p_estado_valvula    => v_valv,
      p_rssi_dbm          => round(dbms_random.value(-105, -70)),
      p_snr_db            => round(dbms_random.value(4, 10), 1),
      p_bateria_mv        => round(dbms_random.value(3700, 4150)),
      p_version_firmware  => 'SIM-1.0',
      p_resultado         => v_res,
      p_motivo            => v_mot,
      p_id_lectura        => v_id);
    if v_res = 'ACEPTADA' then v_ok := v_ok + 1;
    else v_mal := v_mal + 1; dbms_output.put_line('Lectura ' || v_contador || ': ' || v_res || ' ' || v_mot);
    end if;
  end loop;
  commit;
  dbms_output.put_line('Nodo ' || v_nodo || ': ' || v_ok || ' lecturas aceptadas, ' || v_mal ||
                       ' rechazadas. Acumulado actual: ' || v_litros || ' L (contador ' || v_contador || ').');
end;
/

prompt
prompt === Ultimas lecturas del nodo ===
set feedback on
select l.contador_mensaje as contador, to_char(l.fecha_medicion,'DD/MM HH24:MI') as fecha_utc,
       l.litros_acumulados as litros_acum, l.consumo_intervalo_l as consumo_l,
       l.estado_valvula as valvula, l.id_calibracion as calib
  from lectura l join nodo n on n.id_nodo = l.id_nodo
 where n.codigo = upper(trim('&p_nodo')) and n.id_empresa = 1
 order by l.contador_mensaje desc fetch first 10 rows only;
