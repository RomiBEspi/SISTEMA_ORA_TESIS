-- Pruebas de la clave temporal y el cambio obligatorio de clave (CU-005). Ejecutar como AGUATERA.
-- Incluye casos que deben fallar a proposito. Todo se deshace al final (rollback).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_emp     number;
  v_admin   number;
  v_final   number;
  v_ajeno   number;
  v_pend    number;
  v_temp    varchar2(60);
  v_temp2   varchar2(60);
  v_vigente varchar2(60);   -- clave vigente de prueba_final2 (v_temp se vacia cuando una asignacion falla)
  v_txt     varchar2(200);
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

  -- Comprueba la clave contra el hash guardado (sin pasar por AUTENTICAR, que registra el resultado en
  -- una transaccion aparte y chocaria con las filas que esta prueba modifica sin confirmar)
  function clave_ok(p_usuario number, p_clave varchar2) return boolean is
    v_hash usuario.clave_hash%type;
  begin
    select clave_hash into v_hash from usuario where id_usuario = p_usuario;
    return pkg_seguridad.verificar_clave(p_clave, v_hash);
  end;

  function temporal(p_usuario number, p_actor number) return number is
  begin
    v_temp := pkg_seguridad.asignar_clave_temporal(p_usuario, p_actor);
    return 0;
  exception when others then v_temp := null; return sqlcode;
  end;

  function cambiar(p_usuario number, p_actual varchar2, p_nueva varchar2) return number is
  begin
    pkg_seguridad.cambiar_clave(p_usuario, p_actual, p_nueva);
    return 0;
  exception when others then return sqlcode;
  end;
begin
  select id_empresa into v_emp from empresa where nombre = 'Pytyvora';
  select id_usuario into v_admin from usuario where nombre_usuario = 'admin_pytyvora';
  select id_usuario into v_final from usuario where nombre_usuario = 'prueba_final2';
  select min(id_usuario) into v_ajeno from usuario where id_empresa <> v_emp and estado = 'ACTIVO';
  select min(id_usuario) into v_pend from usuario where estado in ('PENDIENTE', 'DESACTIVADO') and id_empresa = v_emp;

  savepoint sp_inicio;

  verificar('T0 un usuario normal no tiene la marca de cambio', pkg_seguridad.debe_cambiar_clave('prueba_final2') = 'N');

  v_c := temporal(v_final, v_admin);
  verificar('T1 asigna una clave temporal', v_c = 0 and v_temp is not null, 'codigo ' || v_c);
  verificar('T2 la clave tiene 14 caracteres con mayuscula, minuscula y numero',
            length(v_temp) = 14 and v_temp <> lower(v_temp) and v_temp <> upper(v_temp)
            and regexp_like(v_temp, '[0-9]'), 'largo ' || length(v_temp));
  verificar('T3 la marca de cambio queda en S', pkg_seguridad.debe_cambiar_clave('prueba_final2') = 'S');
  verificar('T4 el usuario ingresa con la clave temporal', clave_ok(v_final, v_temp));
  v_temp2 := v_temp;
  v_c := temporal(v_final, v_admin);
  verificar('T5 una segunda clave temporal es distinta de la primera', v_c = 0 and v_temp <> v_temp2);
  v_vigente := v_temp;
  verificar('T6 la clave temporal anterior ya no sirve', not clave_ok(v_final, v_temp2));
  select count(*) into v_n from auditoria_aplicativo
   where entidad = 'USUARIO' and id_registro = to_char(v_final)
     and (valor_nuevo like '%' || v_temp || '%' or valor_anterior like '%' || v_temp || '%' or detalle like '%' || v_temp || '%');
  verificar('T7 la clave no aparece en la auditoria', v_n = 0, to_char(v_n));
  select count(*) into v_n from auditoria_aplicativo
   where entidad = 'USUARIO' and id_registro = to_char(v_final) and detalle = 'debe_cambiar_clave';
  verificar('T8 la auditoria registra el cambio de la marca', v_n >= 1, to_char(v_n));

  v_c := temporal(v_final, -1);
  verificar('T9 un actor inexistente no asigna claves', v_c = -20155, 'codigo ' || v_c);
  v_c := temporal(-1, v_admin);
  verificar('T10 un usuario inexistente da error', v_c = -20151, 'codigo ' || v_c);
  if v_ajeno is not null then
    v_c := temporal(v_ajeno, v_admin);
    verificar('T11 no asigna claves a usuarios de otra prestadora', v_c = -20155, 'codigo ' || v_c);
  else
    dbms_output.put_line('(T11 omitida: no hay usuarios activos de otra prestadora)');
  end if;
  if v_pend is not null then
    v_c := temporal(v_pend, v_admin);
    verificar('T12 solo a usuarios ACTIVOS', v_c = -20156, 'codigo ' || v_c);
  else
    dbms_output.put_line('(T12 omitida: no hay usuarios pendientes o desactivados)');
  end if;

  -- ---------------------------------------------------------------- cambiar_clave
  -- v_vigente es la clave vigente de prueba_final2
  v_c := cambiar(v_final, 'ClaveEquivocada1', 'NuevaClave2026x');
  verificar('C1 la clave actual debe ser correcta', v_c = -20153, 'codigo ' || v_c);
  v_c := cambiar(v_final, v_vigente, v_vigente);
  verificar('C2 la clave nueva debe ser distinta', v_c = -20154, 'codigo ' || v_c);
  v_c := cambiar(v_final, v_vigente, 'corta');
  verificar('C3 la clave nueva cumple la politica', v_c = -20150, 'codigo ' || v_c);
  v_c := cambiar(v_final, v_vigente, 'todaenminusculas123');
  verificar('C4 exige mayuscula', v_c = -20150, 'codigo ' || v_c);
  verificar('C5 los intentos anteriores no cambiaron nada', pkg_seguridad.debe_cambiar_clave('prueba_final2') = 'S');
  v_c := cambiar(v_final, v_vigente, 'NuevaClave2026x');
  verificar('C6 cambia la clave', v_c = 0, 'codigo ' || v_c);
  verificar('C7 la marca vuelve a N', pkg_seguridad.debe_cambiar_clave('prueba_final2') = 'N');
  verificar('C8 ingresa con la clave nueva', clave_ok(v_final, 'NuevaClave2026x'));
  verificar('C9 la temporal ya no sirve', not clave_ok(v_final, v_vigente));
  v_c := cambiar(-1, 'x', 'NuevaClave2026y');
  verificar('C10 un usuario inexistente da error', v_c = -20151, 'codigo ' || v_c);

  verificar('D1 un nombre inexistente devuelve N', pkg_seguridad.debe_cambiar_clave('no_existe_xyz') = 'N');

  rollback to sp_inicio;
  rollback;
  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
end;
/
