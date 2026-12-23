-- Pruebas de PKG_ALERTA_NODO (CU-025). Ejecutar como AGUATERA. Todo se deshace al final (rollback).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_admin   number;
  v_nodo    number;
  v_a1      number;
  v_a2      number;
  v_a3      number;
  v_a4      number;
  v_c       number;
  v_n       number;
  v_txt     varchar2(300);
  v_ok      number := 0;
  v_fallo   number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    if p_condicion then v_ok := v_ok + 1; else v_fallo := v_fallo + 1; end if;
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;

  function atender(p_id number, p_estado varchar2, p_obs varchar2, p_actor number) return number is
  begin
    pkg_alerta_nodo.atender_alerta(p_id, p_estado, p_obs, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function nueva(p_codigo varchar2) return number is
    v_i    number;
    v_tipo number;
  begin
    select id_tipo_alerta into v_tipo from tipo_alerta where codigo = p_codigo;
    insert into alerta_nodo (id_empresa, id_nodo, id_tipo_alerta, detalle)
    values (1, v_nodo, v_tipo, 'Alerta de prueba P30a')
    returning id_alerta into v_i;
    return v_i;
  end;

  function estado_de(p_id number) return varchar2 is v varchar2(20);
  begin select estado into v from alerta_nodo where id_alerta = p_id; return v; end;
begin
  select id_usuario into v_admin from usuario where nombre_usuario = 'admin_pytyvora';
  select id_nodo into v_nodo from nodo where codigo = 'NODO-0002' and id_empresa = 1;
  savepoint sp_inicio;

  v_a1 := nueva('SENSOR_DESCONECTADO');
  v_a2 := nueva('CONSUMO_CERO_ANORMAL');
  v_a3 := nueva('VALVULA_FALLA');

  v_c := atender(v_a1, 'RECONOCIDA', null, v_admin);
  verificar('A1 reconoce una alerta abierta sin observacion', v_c = 0 and estado_de(v_a1) = 'RECONOCIDA', 'codigo ' || v_c);
  select count(*) into v_n from alerta_nodo where id_alerta = v_a1 and id_usuario_atencion = v_admin;
  verificar('A2 queda el usuario que la atendio', v_n = 1);
  v_c := atender(v_a1, 'RECONOCIDA', null, v_admin);
  verificar('A3 reconocer una alerta ya reconocida da error', v_c = -20272, 'codigo ' || v_c);
  v_c := atender(v_a1, 'RESUELTA', 'Se reviso el cableado del sensor', v_admin);
  select count(*) into v_n from alerta_nodo where id_alerta = v_a1 and estado = 'RESUELTA' and fecha_resolucion is not null;
  verificar('A4 resuelve una alerta reconocida con observacion', v_c = 0 and v_n = 1, 'codigo ' || v_c);
  v_c := atender(v_a1, 'RESUELTA', 'Se reviso el cableado del sensor', v_admin);
  verificar('A5 una alerta resuelta no se modifica', v_c = -20272, 'codigo ' || v_c);
  v_c := atender(v_a1, 'RECONOCIDA', null, v_admin);
  verificar('A6 una alerta resuelta no se reconoce', v_c = -20272 and estado_de(v_a1) = 'RESUELTA', 'codigo ' || v_c);
  v_c := atender(v_a2, 'resuelta', 'Consumo cero por vivienda deshabitada', v_admin);
  verificar('A7 resuelve directo desde abierta (acepta minusculas)', v_c = 0 and estado_de(v_a2) = 'RESUELTA', 'codigo ' || v_c);

  v_c := atender(v_a3, 'RESUELTA', null, v_admin);
  verificar('V1 resolver sin observacion (NULL) se rechaza', v_c = -20274, 'codigo ' || v_c);
  v_c := atender(v_a3, 'RESUELTA', 'corto', v_admin);
  verificar('V2 una observacion de 5 letras no alcanza', v_c = -20274, 'codigo ' || v_c);
  v_c := atender(v_a3, 'RESUELTA', '          ', v_admin);
  verificar('V3 una observacion de solo espacios se rechaza', v_c = -20274, 'codigo ' || v_c);
  v_c := atender(v_a3, null, 'Observacion suficiente', v_admin);
  verificar('V4 un estado nuevo vacio se rechaza', v_c = -20273, 'codigo ' || v_c);
  v_c := atender(v_a3, 'ABIERTA', 'Observacion suficiente', v_admin);
  verificar('V5 no se puede volver a ABIERTA', v_c = -20273, 'codigo ' || v_c);
  v_c := atender(-1, 'RECONOCIDA', null, v_admin);
  verificar('V6 una alerta inexistente da error', v_c = -20271, 'codigo ' || v_c);
  v_c := atender(v_a3, 'RECONOCIDA', null, -1);
  verificar('V7 un actor inexistente no atiende', v_c = -20270, 'codigo ' || v_c);
  verificar('V8 los rechazos no cambiaron la alerta', estado_de(v_a3) = 'ABIERTA');

  v_c := atender(v_a3, 'RESUELTA', rpad('x', 400, 'x'), v_admin);
  select length(observacion) into v_n from alerta_nodo where id_alerta = v_a3;
  verificar('V9 la observacion larga se recorta a 250', v_c = 0 and v_n = 250, to_char(v_n));

  select count(*) into v_n from v_app_alerta_nodo where id_alerta in (v_a1, v_a2, v_a3) and estado = 'RESUELTA';
  verificar('W1 la vista muestra las tres alertas ya resueltas', v_n = 3, to_char(v_n));

  rollback to sp_inicio;
  select count(*) into v_n from alerta_nodo where detalle = 'Alerta de prueba P30a';
  verificar('Z1 la prueba no dejo alertas', v_n = 0);

  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
end;
/
