-- Pruebas de PKG_DISPOSITIVO (CU-007, bloque 1). Ejecutar como AGUATERA.
-- Incluye casos que deben fallar a proposito. Todo se deshace al final (rollback).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_emp     number;
  v_admin   number;
  v_lora1   number;
  v_lora2   number;
  v_caud    number;
  v_idl1    varchar2(40);
  v_idl2    varchar2(40);
  v_k1      varchar2(128);
  v_k2      varchar2(128);
  v_knueva  varchar2(128);
  v_id      number;       -- ultimo id devuelto por crear()
  v_idl     varchar2(40);
  v_k       varchar2(128);
  v_otro    number;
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

  function crear(p_tipo varchar2, p_modelo varchar2, p_serie varchar2, p_actor number) return number is
  begin
    v_id := null; v_idl := null; v_k := null;
    pkg_dispositivo.crear_dispositivo(p_tipo, p_modelo, p_serie, date '2026-12-01', p_actor, v_id, v_idl, v_k);
    return 0;
  exception when others then v_id := null; v_idl := null; v_k := null; return sqlcode;
  end;

  function modif(p_id number, p_modelo varchar2, p_actor number) return number is
  begin
    pkg_dispositivo.modificar_dispositivo(p_id, p_modelo, date '2026-12-02', p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function estado(p_id number, p_estado varchar2, p_actor number) return number is
  begin
    pkg_dispositivo.cambiar_estado(p_id, p_estado, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function regen(p_id number, p_actor number) return number is
  begin
    v_knueva := pkg_dispositivo.regenerar_clave_lora(p_id, p_actor);
    return 0;
  exception when others then v_knueva := null; return sqlcode;
  end;

  function est(p_id number) return varchar2 is
    v varchar2(12);
  begin
    select estado into v from dispositivo where id_dispositivo = p_id;
    return v;
  end;

  function clave_en_auditoria(p_id number, p_clave varchar2) return number is
    v number;
  begin
    select count(*) into v from auditoria_aplicativo
     where entidad = 'DISPOSITIVO' and id_registro = to_char(p_id)
       and (valor_nuevo like '%' || p_clave || '%' or valor_anterior like '%' || p_clave || '%'
            or detalle like '%' || p_clave || '%');
    return v;
  end;
begin
  select id_empresa into v_emp from usuario where nombre_usuario = 'admin_pytyvora';
  select id_usuario into v_admin from usuario where nombre_usuario = 'admin_pytyvora';
  select min(id_dispositivo) into v_otro from dispositivo where id_empresa <> v_emp;

  savepoint sp_inicio;

  -- ---------------------------------------------------------------- crear
  v_c := crear('LORA', 'Heltec WiFi LoRa 32 V3', 'SN-PRUEBA-L1', v_admin);
  v_lora1 := v_id; v_idl1 := v_idl; v_k1 := v_k;
  verificar('C1 crea una placa LORA', v_c = 0 and v_lora1 is not null, 'codigo ' || v_c);
  verificar('C2 se le asigna un identificador LORA-nnnn', regexp_like(v_idl1, '^LORA-[0-9]{4,}$'), v_idl1);
  verificar('C3 la clave tiene 32 caracteres hexadecimales', regexp_like(v_k1, '^[0-9a-f]{32}$'));
  select estado || '|' || id_lora into v_txt from dispositivo where id_dispositivo = v_lora1;
  verificar('C4 queda DISPONIBLE con su identificador', v_txt = 'DISPONIBLE|' || v_idl1, v_txt);
  select clave_lora into v_txt from dispositivo where id_dispositivo = v_lora1;
  verificar('C5 la clave guardada es la devuelta', v_txt = v_k1);
  verificar('C6 la auditoria no contiene la clave', clave_en_auditoria(v_lora1, v_k1) = 0);

  v_c := crear('LORA', 'Heltec WiFi LoRa 32 V3', 'SN-PRUEBA-L2', v_admin);
  v_lora2 := v_id; v_idl2 := v_idl; v_k2 := v_k;
  verificar('C7 la segunda placa recibe otro identificador y otra clave', v_c = 0 and v_idl2 <> v_idl1 and v_k2 <> v_k1);

  v_c := crear('CAUDALIMETRO', 'YF-S201', 'SN-PRUEBA-C1', v_admin);
  v_caud := v_id;
  verificar('C8 crea un caudalimetro sin identificador ni clave LoRa', v_c = 0 and v_idl is null and v_k is null, 'codigo ' || v_c);
  select count(*) into v_n from dispositivo where id_dispositivo = v_caud and id_lora is null and clave_lora is null;
  verificar('C9 el caudalimetro no tiene id_lora ni clave en la tabla', v_n = 1);

  v_c := crear('lora', 'Otro', 'sn-prueba-l1', v_admin);
  verificar('C10 el numero de serie no se repite en el tipo (sin distinguir mayusculas)', v_c = -20233, 'codigo ' || v_c);
  v_c := crear('ELECTROVALVULA', 'Otro', 'SN-PRUEBA-L1', v_admin);
  verificar('C11 la misma serie en otro tipo es valida', v_c = 0, 'codigo ' || v_c);
  v_c := crear('INEXISTENTE', 'Otro', 'SN-X', v_admin);
  verificar('C12 un tipo inexistente da error', v_c = -20231, 'codigo ' || v_c);
  v_c := crear('CAUDALIMETRO', 'Otro', '  ', v_admin);
  verificar('C13 el numero de serie es obligatorio', v_c = -20232, 'codigo ' || v_c);
  v_c := crear('CAUDALIMETRO', 'Otro', 'SN-Z', -1);
  verificar('C14 un actor inexistente no registra dispositivos', v_c = -20230, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- modificar
  v_c := modif(v_caud, 'YF-S201C', v_admin);
  verificar('M1 modifica el modelo', v_c = 0, 'codigo ' || v_c);
  select modelo into v_txt from dispositivo where id_dispositivo = v_caud;
  verificar('M2 el modelo quedo cambiado', v_txt = 'YF-S201C', v_txt);
  v_c := modif(-5, 'X', v_admin);
  verificar('M3 un dispositivo inexistente da error', v_c = -20234, 'codigo ' || v_c);
  if v_otro is not null then
    v_c := modif(v_otro, 'X', v_admin);
    verificar('M4 no modifica dispositivos de otra prestadora', v_c = -20234, 'codigo ' || v_c);
  else
    dbms_output.put_line('(M4 omitida: no hay dispositivos de otra prestadora)');
  end if;

  -- ---------------------------------------------------------------- estado
  v_c := estado(v_caud, 'AVERIADO', v_admin);
  verificar('E1 DISPONIBLE -> AVERIADO', v_c = 0 and est(v_caud) = 'AVERIADO', 'codigo ' || v_c);
  v_c := estado(v_caud, 'DISPONIBLE', v_admin);
  verificar('E2 AVERIADO -> DISPONIBLE', v_c = 0 and est(v_caud) = 'DISPONIBLE', 'codigo ' || v_c);
  v_c := estado(v_caud, 'DISPONIBLE', v_admin);
  verificar('E3 no se repite el mismo estado', v_c = -20235, 'codigo ' || v_c);
  v_c := estado(v_caud, null, v_admin);
  verificar('E4b un estado vacio se rechaza', v_c = -20235, 'codigo ' || v_c);
  v_c := estado(v_caud, 'EN_USO', v_admin);
  verificar('E4 EN_USO no se asigna a mano', v_c = -20235, 'codigo ' || v_c);
  update dispositivo set estado = 'EN_USO' where id_dispositivo = v_caud;   -- simula que esta instalado
  v_c := estado(v_caud, 'AVERIADO', v_admin);
  verificar('E5 un dispositivo en uso no cambia de estado', v_c = -20236, 'codigo ' || v_c);
  update dispositivo set estado = 'DISPONIBLE' where id_dispositivo = v_caud;
  v_c := estado(v_caud, 'RETIRADO', v_admin);
  verificar('E6 DISPONIBLE -> RETIRADO', v_c = 0 and est(v_caud) = 'RETIRADO', 'codigo ' || v_c);
  v_c := estado(v_caud, 'DISPONIBLE', v_admin);
  verificar('E7 un dispositivo retirado no vuelve atras', v_c = -20235, 'codigo ' || v_c);
  v_c := modif(v_caud, 'X', v_admin);
  verificar('E8 un dispositivo retirado no se modifica', v_c = -20235, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- clave LoRa
  v_c := regen(v_lora1, v_admin);
  verificar('K1 regenera la clave de una placa LORA', v_c = 0 and regexp_like(v_knueva, '^[0-9a-f]{32}$') and v_knueva <> v_k1, 'codigo ' || v_c);
  select clave_lora into v_txt from dispositivo where id_dispositivo = v_lora1;
  verificar('K2 la clave nueva quedo guardada', v_txt = v_knueva);
  verificar('K3 la auditoria no contiene ni la clave vieja ni la nueva',
            clave_en_auditoria(v_lora1, v_k1) = 0 and clave_en_auditoria(v_lora1, v_knueva) = 0);
  v_c := regen(v_caud, v_admin);
  verificar('K4 un caudalimetro no tiene clave LoRa', v_c = -20232, 'codigo ' || v_c);
  v_c := estado(v_lora2, 'RETIRADO', v_admin);
  v_c := regen(v_lora2, v_admin);
  verificar('K5 una placa retirada no se modifica', v_c = -20235, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- vista
  select count(*) into v_n from user_tab_columns where table_name = 'V_APP_DISPOSITIVO' and column_name like '%CLAVE%';
  verificar('V1 la vista no expone ninguna clave', v_n = 0, to_char(v_n));
  select count(*) into v_n from v_app_dispositivo where id_dispositivo = v_lora1 and codigo_tipo = 'LORA' and ubicacion is null;
  verificar('V2 la vista muestra la placa sin ubicacion', v_n = 1);

  rollback to sp_inicio;
  rollback;
  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
end;
/
