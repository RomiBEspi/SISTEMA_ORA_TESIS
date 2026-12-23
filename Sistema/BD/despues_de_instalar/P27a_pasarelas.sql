-- Pruebas de PKG_PASARELA (CU-007, bloque 2). Ejecutar como AGUATERA. Todo se deshace al final (rollback).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_admin   number;
  v_emp     number;
  v_pas     number;   -- pasarela de prueba
  v_pas2    number;   -- segunda pasarela de prueba
  v_rpi1    number;   -- PASARELA disponible
  v_rpi2    number;   -- otra PASARELA disponible
  v_rec1    number;   -- RECEPTOR_LORA disponible
  v_lora    number;   -- placa LORA (tipo no admitido)
  v_averia  number;   -- RECEPTOR averiado
  v_pd_rpi1 number;
  v_pd_rec1 number;
  v_id      number;   -- ultimo id devuelto por crear_pasarela / alta
  v_idl     varchar2(40);
  v_k       varchar2(128);
  v_txt     varchar2(300);
  v_n       number;
  v_c       number;
  v_ok      number := 0;
  v_fallo   number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    if p_condicion then v_ok := v_ok + 1; else v_fallo := v_fallo + 1; end if;
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;

  function crear(p_nombre varchar2, p_ubic varchar2, p_lat number, p_lon number, p_actor number) return number is
  begin
    v_id := pkg_pasarela.crear_pasarela(p_nombre, p_ubic, p_lat, p_lon, p_actor);
    return 0;
  exception when others then v_id := null; return sqlcode;
  end;

  function modif(p_id number, p_nombre varchar2, p_lat number, p_lon number, p_actor number) return number is
  begin
    pkg_pasarela.modificar_pasarela(p_id, p_nombre, 'Ubicacion modificada', p_lat, p_lon, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function estado(p_id number, p_estado varchar2, p_actor number) return number is
  begin
    pkg_pasarela.cambiar_estado(p_id, p_estado, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function asignar(p_pas number, p_disp number, p_actor number) return number is
  begin
    pkg_pasarela.asignar_dispositivo(p_pas, p_disp, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function retirar(p_pd number, p_final varchar2, p_motivo varchar2, p_actor number) return number is
  begin
    pkg_pasarela.retirar_dispositivo(p_pd, p_final, p_motivo, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function disp(p_tipo varchar2, p_serie varchar2) return number is
    v_i number; v_l varchar2(40); v_kk varchar2(128);
  begin
    pkg_dispositivo.crear_dispositivo(p_tipo, 'Prueba', p_serie, date '2026-12-01', v_admin, v_i, v_l, v_kk);
    return v_i;
  end;

  function est_disp(p_id number) return varchar2 is
    v varchar2(12);
  begin
    select estado into v from dispositivo where id_dispositivo = p_id;
    return v;
  end;

  function est_pas(p_id number) return varchar2 is
    v varchar2(10);
  begin
    select estado into v from pasarela where id_pasarela = p_id;
    return v;
  end;

  function pd_vigente(p_pas number, p_disp number) return number is
    v number;
  begin
    select max(id_pasarela_dispositivo) into v from pasarela_dispositivo
     where id_pasarela = p_pas and id_dispositivo = p_disp and fecha_fin is null;
    return v;
  end;
begin
  select id_usuario, id_empresa into v_admin, v_emp from usuario where nombre_usuario = 'admin_pytyvora';
  savepoint sp_inicio;

  v_rpi1   := disp('PASARELA',      'PRUEBA-P27-RPI1');
  v_rpi2   := disp('PASARELA',      'PRUEBA-P27-RPI2');
  v_rec1   := disp('RECEPTOR_LORA', 'PRUEBA-P27-REC1');
  v_lora   := disp('LORA',          'PRUEBA-P27-LORA');
  v_averia := disp('RECEPTOR_LORA', 'PRUEBA-P27-REC2');
  pkg_dispositivo.cambiar_estado(v_averia, 'AVERIADO', v_admin);

  -- ---------------------------------------------------------------- crear / modificar
  v_c := crear('Pasarela Prueba P27', 'Planta', -25.30, -57.60, v_admin);
  v_pas := v_id;
  verificar('C1 crea una pasarela', v_c = 0 and v_pas is not null, 'codigo ' || v_c);
  verificar('C2 queda ACTIVA', est_pas(v_pas) = 'ACTIVA');
  v_c := crear('pasarela prueba p27', null, null, null, v_admin);
  verificar('C3 el nombre no se repite (sin distinguir mayusculas)', v_c = -20242, 'codigo ' || v_c);
  v_c := crear('   ', null, null, null, v_admin);
  verificar('C4 el nombre es obligatorio', v_c = -20241, 'codigo ' || v_c);
  v_c := crear('Otra P27', null, -25.30, null, v_admin);
  verificar('C5 latitud sin longitud da error', v_c = -20241, 'codigo ' || v_c);
  v_c := crear('Otra P27', null, 95, -57, v_admin);
  verificar('C6 latitud fuera de rango da error', v_c = -20241, 'codigo ' || v_c);
  v_c := crear('Otra P27', null, null, null, -1);
  verificar('C7 un actor inexistente no crea pasarelas', v_c = -20240, 'codigo ' || v_c);
  v_c := crear('Segunda P27', null, null, null, v_admin);
  v_pas2 := v_id;
  verificar('C8 crea una segunda pasarela sin coordenadas', v_c = 0, 'codigo ' || v_c);

  v_c := modif(v_pas, 'Pasarela Prueba P27 B', -25.31, -57.61, v_admin);
  verificar('M1 modifica nombre y coordenadas', v_c = 0, 'codigo ' || v_c);
  select nombre || '|' || ubicacion into v_txt from pasarela where id_pasarela = v_pas;
  verificar('M2 los cambios quedaron guardados', v_txt = 'Pasarela Prueba P27 B|Ubicacion modificada', v_txt);
  v_c := modif(v_pas, 'Segunda P27', null, null, v_admin);
  verificar('M3 no toma el nombre de otra pasarela', v_c = -20242, 'codigo ' || v_c);
  v_c := modif(-5, 'X', null, null, v_admin);
  verificar('M4 una pasarela inexistente da error', v_c = -20243, 'codigo ' || v_c);
  v_c := modif(v_pas, 'Pasarela Prueba P27 B', null, null, v_admin);
  verificar('M5 puede dejarse sin coordenadas', v_c = 0, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- estado
  v_c := estado(v_pas2, 'INACTIVA', v_admin);
  verificar('E1 ACTIVA -> INACTIVA', v_c = 0 and est_pas(v_pas2) = 'INACTIVA', 'codigo ' || v_c);
  v_c := estado(v_pas2, 'INACTIVA', v_admin);
  verificar('E2 no repite el mismo estado', v_c = -20244, 'codigo ' || v_c);
  v_c := estado(v_pas2, 'EN_FALLA', v_admin);
  verificar('E3 EN_FALLA no se asigna a mano', v_c = -20244, 'codigo ' || v_c);
  v_c := asignar(v_pas2, v_rpi1, v_admin);
  verificar('E4 una pasarela inactiva no admite piezas', v_c = -20247, 'codigo ' || v_c);
  v_c := estado(v_pas2, 'ACTIVA', v_admin);
  verificar('E5 INACTIVA -> ACTIVA', v_c = 0 and est_pas(v_pas2) = 'ACTIVA', 'codigo ' || v_c);

  -- ---------------------------------------------------------------- asignar piezas
  v_c := asignar(v_pas, v_rpi1, v_admin);
  v_pd_rpi1 := pd_vigente(v_pas, v_rpi1);
  verificar('A1 instala una pieza PASARELA', v_c = 0 and v_pd_rpi1 is not null, 'codigo ' || v_c);
  verificar('A2 la pieza queda EN_USO', est_disp(v_rpi1) = 'EN_USO');
  v_c := asignar(v_pas, v_rec1, v_admin);
  v_pd_rec1 := pd_vigente(v_pas, v_rec1);
  verificar('A3 instala el RECEPTOR_LORA', v_c = 0 and v_pd_rec1 is not null, 'codigo ' || v_c);
  v_c := asignar(v_pas, v_rpi2, v_admin);
  verificar('A4 no admite una segunda pieza del mismo tipo', v_c = -20248, 'codigo ' || v_c);
  v_c := asignar(v_pas2, v_rpi1, v_admin);
  verificar('A5 una pieza en uso no se instala en otra pasarela', v_c = -20246, 'codigo ' || v_c);
  v_c := asignar(v_pas2, v_lora, v_admin);
  verificar('A6 una placa LORA no va en una pasarela', v_c = -20246, 'codigo ' || v_c);
  v_c := asignar(v_pas2, v_averia, v_admin);
  verificar('A7 una pieza averiada no se instala', v_c = -20246, 'codigo ' || v_c);
  v_c := asignar(v_pas2, -9, v_admin);
  verificar('A8 un dispositivo inexistente da error', v_c = -20246, 'codigo ' || v_c);
  v_c := asignar(-9, v_rpi2, v_admin);
  verificar('A9 una pasarela inexistente da error', v_c = -20243, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- vista
  select count(*) into v_n from v_app_pasarela
   where id_pasarela = v_pas and equipo like '%PRUEBA-P27-RPI1%' and receptor like '%PRUEBA-P27-REC1%' and nodos = 0;
  verificar('V1 la vista muestra equipo y receptor vigentes', v_n = 1);
  select count(*) into v_n from v_app_pasarela_dispositivo where id_pasarela = v_pas and vigente = 'S';
  verificar('V2 el historial muestra 2 piezas vigentes', v_n = 2, to_char(v_n));

  -- ---------------------------------------------------------------- retirar
  v_c := retirar(v_pd_rpi1, 'AVERIADO', 'corto', v_admin);
  verificar('R1 el motivo es obligatorio (minimo 10 caracteres)', v_c = -20249, 'codigo ' || v_c);
  v_c := retirar(v_pd_rpi1, 'AVERIADO', null, v_admin);
  verificar('R1b un motivo vacio tambien se rechaza', v_c = -20249, 'codigo ' || v_c);
  v_c := retirar(v_pd_rpi1, null, 'Se apago y no vuelve a encender', v_admin);
  verificar('R2b un estado final vacio se rechaza', v_c = -20249, 'codigo ' || v_c);
  v_c := retirar(v_pd_rpi1, 'EN_USO', 'Se apago y no vuelve a encender', v_admin);
  verificar('R2 el estado final EN_USO no es valido', v_c = -20249, 'codigo ' || v_c);
  v_c := retirar(v_pd_rpi1, 'AVERIADO', 'Se apago y no vuelve a encender', v_admin);
  verificar('R3 retira la pieza y la deja AVERIADO', v_c = 0 and est_disp(v_rpi1) = 'AVERIADO', 'codigo ' || v_c);
  select count(*) into v_n from pasarela_dispositivo
   where id_pasarela_dispositivo = v_pd_rpi1 and fecha_fin is not null and motivo like 'Se apago%';
  verificar('R4 el historial queda cerrado con su motivo', v_n = 1);
  v_c := retirar(v_pd_rpi1, 'AVERIADO', 'Se apago y no vuelve a encender', v_admin);
  verificar('R5 una pieza ya retirada no se retira de nuevo', v_c = -20249, 'codigo ' || v_c);
  v_c := asignar(v_pas, v_rpi2, v_admin);
  verificar('R6 ahora se instala la pieza de reemplazo', v_c = 0 and est_disp(v_rpi2) = 'EN_USO', 'codigo ' || v_c);
  select count(*) into v_n from pasarela_dispositivo pd join tipo_dispositivo t on t.id_tipo_dispositivo = pd.id_tipo_dispositivo
   where pd.id_pasarela = v_pas and t.codigo = 'PASARELA';
  verificar('R7 el historial conserva las dos piezas PASARELA', v_n = 2, to_char(v_n));
  v_c := retirar(-3, 'DISPONIBLE', 'Motivo de prueba largo', v_admin);
  verificar('R8 una pieza instalada inexistente da error', v_c = -20249, 'codigo ' || v_c);

  rollback to sp_inicio;
  rollback;
  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
  dbms_output.put_line('(La regla "no inactivar con nodos activos" se prueba en el bloque 3, cuando haya nodos.)');
end;
/
