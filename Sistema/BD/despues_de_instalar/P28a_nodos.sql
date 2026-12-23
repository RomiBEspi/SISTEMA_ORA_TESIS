-- Pruebas de PKG_NODO_ADMIN (CU-007, bloque 3). Ejecutar como AGUATERA. Todo se deshace al final (rollback).
-- Usa dos conexiones reales de Pytyvora solo dentro de la prueba (no se guarda nada).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_admin   number;
  v_emp     number;
  v_con1    number;
  v_con2    number;
  v_pas     number;
  v_pas_in  number;   -- pasarela inactiva
  v_nodo    number;
  v_nodo2   number;
  v_lora1   number;
  v_lora2   number;
  v_cau1    number;
  v_cau2    number;
  v_val1    number;
  v_rpi     number;
  v_averia  number;
  v_nd_lora number;
  v_nd_cau  number;
  v_nd_val  number;
  v_id      number;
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

  function crear(p_con number, p_pas number, p_cod varchar2, p_lat number, p_lon number, p_actor number) return number is
  begin
    v_id := pkg_nodo_admin.crear_nodo(p_con, p_pas, p_cod, p_lat, p_lon, p_actor);
    return 0;
  exception when others then v_id := null; return sqlcode;
  end;

  function modif(p_nodo number, p_pas number, p_lat number, p_lon number, p_actor number) return number is
  begin
    pkg_nodo_admin.modificar_nodo(p_nodo, p_pas, p_lat, p_lon, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function estado(p_nodo number, p_estado varchar2, p_actor number) return number is
  begin
    pkg_nodo_admin.cambiar_estado(p_nodo, p_estado, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function asignar(p_nodo number, p_disp number, p_actor number) return number is
  begin
    pkg_nodo_admin.asignar_dispositivo(p_nodo, p_disp, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function retirar(p_nd number, p_final varchar2, p_motivo varchar2, p_actor number) return number is
  begin
    pkg_nodo_admin.retirar_dispositivo(p_nd, p_final, p_motivo, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function reemplazar(p_nd number, p_nuevo number, p_final varchar2, p_motivo varchar2, p_actor number) return number is
  begin
    pkg_nodo_admin.reemplazar_dispositivo(p_nd, p_nuevo, p_final, p_motivo, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function baja(p_nodo number, p_motivo varchar2, p_actor number) return number is
  begin
    pkg_nodo_admin.dar_de_baja(p_nodo, p_motivo, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function pas_estado(p_id number, p_estado varchar2, p_actor number) return number is
  begin
    pkg_pasarela.cambiar_estado(p_id, p_estado, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function disp(p_tipo varchar2, p_serie varchar2) return number is
    v_i number; v_l varchar2(40); v_kk varchar2(128);
  begin
    pkg_dispositivo.crear_dispositivo(p_tipo, 'Prueba', p_serie, date '2026-12-01', v_admin, v_i, v_l, v_kk);
    return v_i;
  end;

  function est_disp(p_id number) return varchar2 is v varchar2(12);
  begin select estado into v from dispositivo where id_dispositivo = p_id; return v; end;

  function est_nodo(p_id number) return varchar2 is v varchar2(10);
  begin select estado into v from nodo where id_nodo = p_id; return v; end;

  function nd_vigente(p_nodo number, p_disp number) return number is v number;
  begin
    select max(id_nodo_dispositivo) into v from nodo_dispositivo
     where id_nodo = p_nodo and id_dispositivo = p_disp and fecha_fin is null;
    return v;
  end;
begin
  select id_usuario, id_empresa into v_admin, v_emp from usuario where nombre_usuario = 'admin_pytyvora';

  -- dos conexiones de Pytyvora, no inactivas y sin nodo en servicio
  select min(id_conexion), max(id_conexion) into v_con1, v_con2 from (
    select id_conexion from conexion c
     where id_empresa = v_emp and estado <> 'INACTIVA'
       and not exists (select 1 from nodo n where n.id_conexion = c.id_conexion and n.estado <> 'INACTIVO')
     order by id_conexion fetch first 2 rows only);

  savepoint sp_inicio;

  v_pas := pkg_pasarela.crear_pasarela('Pasarela P28 activa', null, null, null, v_admin);
  v_pas_in := pkg_pasarela.crear_pasarela('Pasarela P28 inactiva', null, null, null, v_admin);
  pkg_pasarela.cambiar_estado(v_pas_in, 'INACTIVA', v_admin);

  v_lora1 := disp('LORA', 'P28-LORA1');
  v_lora2 := disp('LORA', 'P28-LORA2');
  v_cau1  := disp('CAUDALIMETRO', 'P28-CAU1');
  v_cau2  := disp('CAUDALIMETRO', 'P28-CAU2');
  v_val1  := disp('ELECTROVALVULA', 'P28-VAL1');
  v_rpi   := disp('PASARELA', 'P28-RPI');
  v_averia := disp('CAUDALIMETRO', 'P28-CAU3');
  pkg_dispositivo.cambiar_estado(v_averia, 'AVERIADO', v_admin);

  -- ---------------------------------------------------------------- crear
  v_c := crear(v_con1, v_pas, null, -25.30, -57.60, v_admin);
  v_nodo := v_id;
  verificar('C1 crea un nodo sin indicar codigo', v_c = 0 and v_nodo is not null, 'codigo ' || v_c);
  verificar('C2 queda PENDIENTE', est_nodo(v_nodo) = 'PENDIENTE');
  select codigo into v_txt from nodo where id_nodo = v_nodo;
  verificar('C3 se genera un codigo NODO-nnnn', regexp_like(v_txt, '^NODO-[0-9]{4,}$'), v_txt);
  v_c := crear(v_con1, v_pas, null, null, null, v_admin);
  verificar('C4 una conexion no admite dos nodos', v_c = -20254, 'codigo ' || v_c);
  v_c := crear(v_con2, v_pas, v_txt, null, null, v_admin);
  verificar('C5 el codigo no se repite', v_c = -20253, 'codigo ' || v_c);
  v_c := crear(v_con2, v_pas, 'a b', null, null, v_admin);
  verificar('C6 el codigo solo admite letras, numeros, guion y guion bajo', v_c = -20253, 'codigo ' || v_c);
  v_c := crear(v_con2, v_pas_in, null, null, null, v_admin);
  verificar('C7 una pasarela inactiva no admite nodos', v_c = -20252, 'codigo ' || v_c);
  v_c := crear(v_con2, -4, null, null, null, v_admin);
  verificar('C8 una pasarela inexistente da error', v_c = -20252, 'codigo ' || v_c);
  v_c := crear(-4, v_pas, null, null, null, v_admin);
  verificar('C9 una conexion inexistente da error', v_c = -20251, 'codigo ' || v_c);
  v_c := crear(v_con2, v_pas, null, 95, -57, v_admin);
  verificar('C10 coordenadas fuera de rango dan error', v_c = -20253, 'codigo ' || v_c);
  v_c := crear(v_con2, v_pas, null, null, null, -1);
  verificar('C11 un actor inexistente no crea nodos', v_c = -20250, 'codigo ' || v_c);
  v_c := crear(v_con2, v_pas, 'NODO-P28-B', null, null, v_admin);
  v_nodo2 := v_id;
  verificar('C12 crea un segundo nodo con codigo propio (queda en mayusculas)', v_c = 0, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- modificar
  v_c := modif(v_nodo, v_pas, -25.31, -57.61, v_admin);
  verificar('M1 modifica coordenadas', v_c = 0, 'codigo ' || v_c);
  v_c := modif(v_nodo, v_pas_in, null, null, v_admin);
  verificar('M2 no pasa el nodo a una pasarela inactiva', v_c = -20252, 'codigo ' || v_c);
  v_c := modif(-7, v_pas, null, null, v_admin);
  verificar('M3 un nodo inexistente da error', v_c = -20255, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- piezas
  v_c := estado(v_nodo, 'ACTIVO', v_admin);
  verificar('P1 no se activa un nodo sin piezas', v_c = -20256, 'codigo ' || v_c);
  v_c := asignar(v_nodo, v_lora1, v_admin);
  v_nd_lora := nd_vigente(v_nodo, v_lora1);
  verificar('P2 instala la placa LORA', v_c = 0 and v_nd_lora is not null, 'codigo ' || v_c);
  verificar('P3 la placa queda EN_USO', est_disp(v_lora1) = 'EN_USO');
  v_c := estado(v_nodo, 'ACTIVO', v_admin);
  verificar('P4 con solo la placa tampoco se activa', v_c = -20256, 'codigo ' || v_c);
  v_c := asignar(v_nodo, v_cau1, v_admin);
  v_nd_cau := nd_vigente(v_nodo, v_cau1);
  verificar('P5 instala el caudalimetro', v_c = 0 and v_nd_cau is not null, 'codigo ' || v_c);
  v_c := asignar(v_nodo, v_lora2, v_admin);
  verificar('P6 no admite una segunda placa LORA', v_c = -20258, 'codigo ' || v_c);
  v_c := asignar(v_nodo, v_rpi, v_admin);
  verificar('P7 una pieza PASARELA no va en un nodo', v_c = -20257, 'codigo ' || v_c);
  v_c := asignar(v_nodo2, v_averia, v_admin);
  verificar('P8 una pieza averiada no se instala', v_c = -20257, 'codigo ' || v_c);
  v_c := asignar(v_nodo2, v_lora1, v_admin);
  verificar('P9 una pieza en uso no se instala en otro nodo', v_c = -20257, 'codigo ' || v_c);
  v_c := asignar(v_nodo, v_val1, v_admin);
  v_nd_val := nd_vigente(v_nodo, v_val1);
  verificar('P10 instala la electrovalvula', v_c = 0 and v_nd_val is not null, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- activar
  v_c := estado(v_nodo, 'EN_FALLA', v_admin);
  verificar('S1 EN_FALLA no se asigna a mano', v_c = -20256, 'codigo ' || v_c);
  v_c := estado(v_nodo, 'ACTIVO', v_admin);
  verificar('S2 activa el nodo con placa y caudalimetro', v_c = 0 and est_nodo(v_nodo) = 'ACTIVO', 'codigo ' || v_c);
  select count(*) into v_n from nodo where id_nodo = v_nodo and fecha_instalacion = trunc(sysdate);
  verificar('S3 se registra la fecha de instalacion', v_n = 1);
  v_c := estado(v_nodo, 'ACTIVO', v_admin);
  verificar('S4 no repite el mismo estado', v_c = -20256, 'codigo ' || v_c);
  v_c := pas_estado(v_pas, 'INACTIVA', v_admin);
  verificar('S5 la pasarela no se inactiva con un nodo en servicio', v_c = -20245, 'codigo ' || v_c);
  v_c := estado(v_nodo, 'PENDIENTE', v_admin);
  verificar('S6 ACTIVO -> PENDIENTE', v_c = 0 and est_nodo(v_nodo) = 'PENDIENTE', 'codigo ' || v_c);
  v_c := estado(v_nodo, 'ACTIVO', v_admin);
  verificar('S7 PENDIENTE -> ACTIVO', v_c = 0 and est_nodo(v_nodo) = 'ACTIVO', 'codigo ' || v_c);

  -- ---------------------------------------------------------------- retirar / reemplazar
  v_c := retirar(v_nd_val, 'DISPONIBLE', 'corto', v_admin);
  verificar('R1 el motivo es obligatorio (minimo 10 caracteres)', v_c = -20259, 'codigo ' || v_c);
  v_c := retirar(v_nd_val, 'DISPONIBLE', null, v_admin);
  verificar('R1b un motivo vacio tambien se rechaza al retirar', v_c = -20259, 'codigo ' || v_c);
  v_c := retirar(v_nd_val, null, 'Se cambia la valvula por otra', v_admin);
  verificar('R2b un estado final vacio se rechaza al retirar', v_c = -20259, 'codigo ' || v_c);
  v_c := reemplazar(v_nd_val, v_cau2, null, 'Se cambia la valvula por otra', v_admin);
  verificar('R2c un estado final vacio se rechaza al reemplazar', v_c = -20259, 'codigo ' || v_c);
  v_c := retirar(v_nd_val, 'EN_USO', 'Se cambia la valvula por otra', v_admin);
  verificar('R2 el estado final EN_USO no es valido', v_c = -20259, 'codigo ' || v_c);
  v_c := retirar(v_nd_cau, 'AVERIADO', 'Dejo de medir y se retira', v_admin);
  verificar('R3 en un nodo en servicio el caudalimetro no se retira, se reemplaza', v_c = -20259, 'codigo ' || v_c);
  v_c := retirar(v_nd_val, 'DISPONIBLE', 'Se retira la valvula para revisarla', v_admin);
  verificar('R4 la electrovalvula si se retira, y queda DISPONIBLE', v_c = 0 and est_disp(v_val1) = 'DISPONIBLE', 'codigo ' || v_c);
  v_c := retirar(v_nd_val, 'DISPONIBLE', 'Se retira la valvula para revisarla', v_admin);
  verificar('R5 una pieza ya retirada no se retira de nuevo', v_c = -20259, 'codigo ' || v_c);
  v_c := reemplazar(v_nd_cau, v_lora2, 'AVERIADO', 'Dejo de medir: se reemplaza', v_admin);
  verificar('R6 el reemplazo debe ser del mismo tipo', v_c = -20259, 'codigo ' || v_c);
  v_c := reemplazar(v_nd_cau, v_averia, 'AVERIADO', 'Dejo de medir: se reemplaza', v_admin);
  verificar('R7 la pieza de reemplazo debe estar disponible', v_c = -20257, 'codigo ' || v_c);
  v_c := reemplazar(v_nd_cau, v_cau2, 'AVERIADO', 'Dejo de medir: se reemplaza', v_admin);
  verificar('R8 reemplaza el caudalimetro', v_c = 0 and est_disp(v_cau1) = 'AVERIADO' and est_disp(v_cau2) = 'EN_USO', 'codigo ' || v_c);
  select count(*) into v_n from nodo_dispositivo nd join tipo_dispositivo t on t.id_tipo_dispositivo = nd.id_tipo_dispositivo
   where nd.id_nodo = v_nodo and t.codigo = 'CAUDALIMETRO';
  verificar('R9 el historial conserva los dos caudalimetros', v_n = 2, to_char(v_n));
  verificar('R10 el nodo sigue ACTIVO tras el reemplazo', est_nodo(v_nodo) = 'ACTIVO');
  v_c := retirar(-3, 'DISPONIBLE', 'Motivo de prueba largo', v_admin);
  verificar('R11 una pieza instalada inexistente da error', v_c = -20259, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- vista
  select count(*) into v_n from v_app_nodo
   where id_nodo = v_nodo and placa_lora = (select id_lora from dispositivo where id_dispositivo = v_lora1)
     and caudalimetro = 'P28-CAU2' and electrovalvula is null and estado = 'ACTIVO' and pasarela = 'Pasarela P28 activa';
  verificar('V1 la vista muestra placa, caudalimetro vigente y sin valvula', v_n = 1);
  select count(*) into v_n from v_app_nodo_dispositivo where id_nodo = v_nodo and vigente = 'S';
  verificar('V2 el historial muestra 2 piezas vigentes', v_n = 2, to_char(v_n));

  -- ---------------------------------------------------------------- baja
  v_c := baja(v_nodo, 'corto', v_admin);
  v_c := baja(v_nodo, null, v_admin);
  verificar('B1b un motivo vacio tambien se rechaza en la baja', v_c = -20259, 'codigo ' || v_c);
  verificar('B1 la baja exige motivo (minimo 10 caracteres)', v_c = -20259, 'codigo ' || v_c);
  v_c := baja(v_nodo, 'Se retira el nodo de la conexion', v_admin);
  verificar('B2 da de baja el nodo', v_c = 0 and est_nodo(v_nodo) = 'INACTIVO', 'codigo ' || v_c);
  select count(*) into v_n from nodo_dispositivo where id_nodo = v_nodo and fecha_fin is null;
  verificar('B3 la baja retira todas las piezas', v_n = 0, to_char(v_n));
  verificar('B4 las piezas quedan DISPONIBLE', est_disp(v_lora1) = 'DISPONIBLE' and est_disp(v_cau2) = 'DISPONIBLE');
  verificar('B5 el caudalimetro reemplazado antes sigue AVERIADO', est_disp(v_cau1) = 'AVERIADO');
  v_c := baja(v_nodo, 'Se retira el nodo de la conexion', v_admin);
  verificar('B6 un nodo inactivo no se da de baja otra vez', v_c = -20256, 'codigo ' || v_c);
  v_c := asignar(v_nodo, v_lora1, v_admin);
  verificar('B7 un nodo inactivo no admite piezas', v_c = -20256, 'codigo ' || v_c);
  v_c := modif(v_nodo, v_pas, null, null, v_admin);
  verificar('B8 un nodo inactivo no se modifica', v_c = -20256, 'codigo ' || v_c);
  v_c := crear(v_con1, v_pas, null, null, null, v_admin);
  verificar('B9 la conexion queda libre para un nodo nuevo', v_c = 0, 'codigo ' || v_c);
  v_c := pas_estado(v_pas, 'INACTIVA', v_admin);
  verificar('B10 con el nodo nuevo todavia no se inactiva la pasarela', v_c = -20245, 'codigo ' || v_c);

  rollback to sp_inicio;
  rollback;
  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
end;
/
