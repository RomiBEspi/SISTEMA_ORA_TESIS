-- Pruebas de PKG_CALIBRACION (CU-007, bloque 4). Ejecutar como AGUATERA. Todo se deshace al final (rollback).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_admin   number;
  v_cau     number;
  v_cau2    number;
  v_lora    number;
  v_ret     number;
  v_id      number;
  v_id1     number;
  v_id2     number;
  v_n       number;
  v_num     number;
  v_txt     varchar2(300);
  v_c       number;
  v_ok      number := 0;
  v_fallo   number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    if p_condicion then v_ok := v_ok + 1; else v_fallo := v_fallo + 1; end if;
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;

  function calib(p_disp number, p_patron number, p_medido number, p_obs varchar2, p_actor number) return number is
  begin
    v_id := pkg_calibracion.registrar_calibracion(p_disp, p_patron, p_medido, p_obs, p_actor);
    return 0;
  exception when others then v_id := null; return sqlcode;
  end;

  function disp(p_tipo varchar2, p_serie varchar2) return number is
    v_i number; v_l varchar2(40); v_kk varchar2(128);
  begin
    pkg_dispositivo.crear_dispositivo(p_tipo, 'Prueba', p_serie, date '2026-12-01', v_admin, v_i, v_l, v_kk);
    return v_i;
  end;

  function vigentes(p_disp number) return number is v number;
  begin select count(*) into v from calibracion where id_dispositivo = p_disp and estado = 'VIGENTE'; return v; end;
begin
  select id_usuario into v_admin from usuario where nombre_usuario = 'admin_pytyvora';
  savepoint sp_inicio;

  v_cau  := disp('CAUDALIMETRO', 'P29-CAU1');
  v_cau2 := disp('CAUDALIMETRO', 'P29-CAU2');
  v_lora := disp('LORA', 'P29-LORA');
  v_ret  := disp('CAUDALIMETRO', 'P29-CAU3');
  pkg_dispositivo.cambiar_estado(v_ret, 'RETIRADO', v_admin);

  -- ---------------------------------------------------------------- registrar
  v_c := calib(v_cau, 10, 10.5, 'Prueba con jarra graduada', v_admin);
  v_id1 := v_id;
  verificar('K1 registra una calibracion', v_c = 0 and v_id1 is not null, 'codigo ' || v_c);
  select count(*) into v_n from calibracion
   where id_calibracion = v_id1 and estado = 'VIGENTE' and round(factor_calibracion, 4) = 0.9524;
  verificar('K2 queda VIGENTE con factor patron/medido (10 / 10,5 = 0,9524)', v_n = 1);
  verificar('K3 hay una sola vigente', vigentes(v_cau) = 1);
  v_c := calib(v_cau, 20, 19.6, 'Segunda prueba', v_admin);
  v_id2 := v_id;
  verificar('K4 una segunda calibracion se registra', v_c = 0 and v_id2 is not null and v_id2 <> v_id1, 'codigo ' || v_c);
  select estado into v_txt from calibracion where id_calibracion = v_id2;
  verificar('K5 sigue habiendo una sola vigente, la nueva', vigentes(v_cau) = 1 and v_txt = 'VIGENTE');
  select count(*) into v_n from calibracion where id_calibracion = v_id1 and estado = 'REEMPLAZADA';
  verificar('K6 la anterior queda REEMPLAZADA y se conserva', v_n = 1);
  select count(*) into v_n from calibracion where id_dispositivo = v_cau;
  verificar('K7 el historial tiene las dos calibraciones', v_n = 2, to_char(v_n));
  v_c := calib(v_cau2, 5.5555, 5.5, null, v_admin);
  verificar('K8 otro caudalimetro tiene su propia calibracion', v_c = 0 and vigentes(v_cau2) = 1 and vigentes(v_cau) = 1, 'codigo ' || v_c);
  select volumen_patron_l into v_num from calibracion where id_calibracion = v_id;
  verificar('K9 los volumenes se guardan con 3 decimales', v_num = 5.556, to_char(v_num));

  -- ---------------------------------------------------------------- reglas
  v_c := calib(v_lora, 10, 10, null, v_admin);
  verificar('V1 una placa LORA no se calibra', v_c = -20262, 'codigo ' || v_c);
  v_c := calib(v_ret, 10, 10, null, v_admin);
  verificar('V2 un caudalimetro retirado no se calibra', v_c = -20265, 'codigo ' || v_c);
  v_c := calib(-8, 10, 10, null, v_admin);
  verificar('V3 un dispositivo inexistente da error', v_c = -20261, 'codigo ' || v_c);
  v_c := calib(v_cau, 0, 10, null, v_admin);
  verificar('V4 el volumen patron no puede ser cero', v_c = -20263, 'codigo ' || v_c);
  v_c := calib(v_cau, 10, -1, null, v_admin);
  verificar('V5 el volumen medido no puede ser negativo', v_c = -20263, 'codigo ' || v_c);
  v_c := calib(v_cau, null, 10, null, v_admin);
  verificar('V6 un volumen vacio se rechaza', v_c = -20263, 'codigo ' || v_c);
  v_c := calib(v_cau, 10, null, null, v_admin);
  verificar('V7 el otro volumen vacio tambien', v_c = -20263, 'codigo ' || v_c);
  v_c := calib(v_cau, 200000, 200000, null, v_admin);
  verificar('V8 los volumenes tienen un maximo', v_c = -20263, 'codigo ' || v_c);
  v_c := calib(v_cau, 10, 100, null, v_admin);
  verificar('V9 un factor muy bajo (0,1) se rechaza', v_c = -20264, 'codigo ' || v_c);
  v_c := calib(v_cau, 100, 10, null, v_admin);
  verificar('V10 un factor muy alto (10) se rechaza', v_c = -20264, 'codigo ' || v_c);
  v_c := calib(v_cau, 10, 10, null, -1);
  verificar('V11 un actor inexistente no calibra', v_c = -20260, 'codigo ' || v_c);
  select estado into v_txt from calibracion where id_calibracion = v_id2;
  verificar('V12 los rechazos no tocaron la calibracion vigente', vigentes(v_cau) = 1 and v_txt = 'VIGENTE');
  v_c := calib(v_cau2, 7, 7, rpad('x', 400, 'x'), v_admin);
  select length(observacion) into v_n from calibracion where id_calibracion = v_id;
  verificar('V13 la observacion larga se recorta a 250', v_c = 0 and v_n = 250, to_char(v_n));

  -- ---------------------------------------------------------------- vista
  select count(*) into v_n from v_app_calibracion
   where id_dispositivo = v_cau and numero_serie = 'P29-CAU1' and lecturas = 0;
  verificar('W1 la vista muestra las calibraciones con su numero de serie', v_n = 2, to_char(v_n));
  select count(*) into v_n from v_app_calibracion where id_dispositivo = v_cau and estado = 'VIGENTE' and usuario = 'admin_pytyvora';
  verificar('W2 la vista muestra el usuario que calibro', v_n = 1);

  select count(*) into v_n from v_app_calibracion
   where id_calibracion = v_id1 and error_pct = 5 and conforme = 'S';
  verificar('W3 10 L patron contra 10,5 L medidos: error de 5 % y conforme (limite del ERSSAN)', v_n = 1);
  v_c := calib(v_cau2, 10, 10.6, null, v_admin);
  select count(*) into v_n from v_app_calibracion where id_calibracion = v_id and error_pct = 6 and conforme = 'N';
  verificar('W4 10 L contra 10,6 L: error de 6 %, no conforme (se registra igual y queda marcado)', v_c = 0 and v_n = 1, 'codigo ' || v_c);
  v_c := calib(v_cau2, 10, 9.7, null, v_admin);
  select count(*) into v_n from v_app_calibracion where id_calibracion = v_id and error_pct = -3 and conforme = 'S';
  verificar('W5 un error negativo de 3 % tambien es conforme', v_c = 0 and v_n = 1, 'codigo ' || v_c);

  rollback to sp_inicio;
  rollback;
  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
end;
/
