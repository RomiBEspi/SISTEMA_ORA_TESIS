-- Pruebas de PKG_PERSONAS (CU-006). Ejecutar como AGUATERA.
-- Incluye casos que deben fallar a proposito. Todo se deshace al final (rollback).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_emp     number;
  v_admin   number;
  v_id      number;
  v_ana     number;      -- persona creada en C1 (v_id se vacia cuando una creacion falla)
  v_otra    number;
  v_final   number;
  v_c       number;
  v_n       number;
  v_txt     varchar2(200);
  v_ok      number := 0;
  v_fallo   number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    if p_condicion then v_ok := v_ok + 1; else v_fallo := v_fallo + 1; end if;
    dbms_output.put_line(case when p_condicion then 'OK     ' else 'FALLO  ' end || p_nombre
                         || case when p_detalle is not null then '  [' || p_detalle || ']' end);
  end;

  -- Cada envoltorio devuelve 0 si salio bien o el codigo de error
  function crear(p_nom varchar2, p_ape varchar2, p_ced varchar2, p_tel varchar2, p_mail varchar2,
                 p_dir varchar2, p_actor number) return number is
  begin
    v_id := pkg_personas.crear_persona(p_nom, p_ape, p_ced, p_tel, p_mail, p_dir, p_actor);
    return 0;
  exception when others then v_id := null; return sqlcode;
  end;

  function modif(p_id number, p_nom varchar2, p_ape varchar2, p_tel varchar2, p_mail varchar2,
                 p_dir varchar2, p_actor number) return number is
  begin
    pkg_personas.modificar_persona(p_id, p_nom, p_ape, p_tel, p_mail, p_dir, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function corr(p_id number, p_ced varchar2, p_motivo varchar2, p_actor number) return number is
  begin
    pkg_personas.corregir_cedula(p_id, p_ced, p_motivo, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function inact(p_id number, p_actor number) return number is
  begin
    pkg_personas.inactivar_persona(p_id, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;

  function react(p_id number, p_actor number) return number is
  begin
    pkg_personas.reactivar_persona(p_id, p_actor);
    return 0;
  exception when others then return sqlcode;
  end;
begin
  select id_empresa into v_emp from empresa where nombre = 'Pytyvora';
  select id_usuario into v_admin from usuario where nombre_usuario = 'admin_pytyvora';
  -- persona de la cuenta de prueba (tiene un usuario ACTIVO)
  select id_persona into v_final from persona where id_empresa = v_emp and cedula = '9000101';
  -- una persona de otra prestadora (puede no haber ninguna)
  select min(id_persona) into v_otra from persona where id_empresa <> v_emp;

  savepoint sp_inicio;

  -- ---------------------------------------------------------------- crear
  v_c := crear('  Ana ', 'Prueba Personas', '9000201', '0981 000 201', ' Ana.Prueba@Example.com ', 'Calle 5 casa 10', v_admin);
  verificar('C1 crea una persona', v_c = 0 and v_id is not null, 'codigo ' || v_c);
  v_ana := v_id;
  select nombre || '|' || email || '|' || estado into v_txt from persona where id_persona = v_ana;
  verificar('C2 limpia espacios, pasa el correo a minusculas y queda ACTIVA', v_txt = 'Ana|ana.prueba@example.com|ACTIVA', v_txt);
  select id_empresa into v_n from persona where id_persona = v_ana;
  verificar('C3 queda en la prestadora del actor', v_n = v_emp);
  v_c := crear('Otra', 'Persona', '9000201', null, null, null, v_admin);
  verificar('C4 no repite la cedula en la prestadora', v_c = -20195, 'codigo ' || v_c);
  v_c := crear('Otra', 'Persona', '90.002', null, null, null, v_admin);
  verificar('C5 rechaza una cedula con puntos', v_c = -20194, 'codigo ' || v_c);
  v_c := crear('Otra', 'Persona', null, null, null, null, v_admin);
  verificar('C6 la cedula es obligatoria al crear', v_c = -20194, 'codigo ' || v_c);
  v_c := crear(' ', 'Persona', '9000202', null, null, null, v_admin);
  verificar('C7 el nombre es obligatorio', v_c = -20194, 'codigo ' || v_c);
  v_c := crear('Otra', 'Persona', '9000202', null, 'no-es-correo', null, v_admin);
  verificar('C8 rechaza un correo mal formado', v_c = -20194, 'codigo ' || v_c);
  v_c := crear('Otra', 'Persona', '9000202', 'abc', null, null, v_admin);
  verificar('C9 rechaza un telefono con letras', v_c = -20194, 'codigo ' || v_c);
  v_c := crear('Otra', 'Persona', '9000202', null, null, null, -1);
  verificar('C10 un actor inexistente no puede crear', v_c = -20191, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- modificar
  v_c := modif(v_ana, 'Ana Maria', 'Prueba Personas', '0982111222', 'ana.nueva@example.com', 'Calle 7', v_admin);
  verificar('M1 modifica los datos', v_c = 0, 'codigo ' || v_c);
  select nombre || '|' || telefono || '|' || cedula into v_txt from persona where id_persona = v_ana;
  verificar('M2 cambian los datos y la cedula no', v_txt = 'Ana Maria|0982111222|9000201', v_txt);
  select count(*) into v_n from auditoria_aplicativo
   where entidad = 'PERSONA' and id_registro = to_char(v_ana) and accion = 'UPDATE';
  verificar('M3 la auditoria registro los cambios (trigger)', v_n >= 1, to_char(v_n));
  v_c := modif(v_ana, '', 'Prueba', null, null, null, v_admin);
  verificar('M4 no deja el nombre vacio', v_c = -20194, 'codigo ' || v_c);
  v_c := modif(-5, 'A', 'B', null, null, null, v_admin);
  verificar('M5 una persona inexistente da error', v_c = -20192, 'codigo ' || v_c);
  if v_otra is not null then
    v_c := modif(v_otra, 'A', 'B', null, null, null, v_admin);
    verificar('M6 no modifica personas de otra prestadora', v_c = -20193, 'codigo ' || v_c);
  else
    dbms_output.put_line('(M6 omitida: no hay personas de otra prestadora)');
  end if;

  -- ---------------------------------------------------------------- corregir cedula
  v_c := corr(v_ana, '9000203', null, v_admin);
  verificar('K1 corregir una cedula cargada exige motivo', v_c = -20198, 'codigo ' || v_c);
  v_c := corr(v_ana, '9000203', 'corto', v_admin);
  verificar('K2 un motivo muy corto no alcanza', v_c = -20198, 'codigo ' || v_c);
  v_c := corr(v_ana, '9000101', 'Error de tipeo en la carga inicial', v_admin);
  verificar('K3 no usa una cedula de otra persona', v_c = -20195, 'codigo ' || v_c);
  v_c := corr(v_ana, '9000201', 'Error de tipeo en la carga inicial', v_admin);
  verificar('K4 rechaza la misma cedula', v_c = -20194, 'codigo ' || v_c);
  v_c := corr(v_ana, '12-34', 'Error de tipeo en la carga inicial', v_admin);
  verificar('K5 rechaza una cedula mal formada', v_c = -20194, 'codigo ' || v_c);
  v_c := corr(v_ana, '9000203', 'Error de tipeo en la carga inicial', v_admin);
  verificar('K6 corrige la cedula con motivo', v_c = 0, 'codigo ' || v_c);
  select cedula into v_txt from persona where id_persona = v_ana;
  verificar('K7 la cedula quedo cambiada', v_txt = '9000203', v_txt);
  select count(*) into v_n from auditoria_aplicativo
   where entidad = 'PERSONA' and id_registro = to_char(v_ana) and accion = 'CORRECCION_CEDULA'
     and valor_anterior = '9000201' and valor_nuevo = '9000203' and motivo like 'Error de tipeo%';
  verificar('K8 la auditoria guarda anterior, nueva y motivo', v_n = 1, to_char(v_n));
  -- completar una cedula que faltaba (no exige motivo)
  update persona set cedula = null where id_persona = v_ana;
  v_c := corr(v_ana, '9000204', null, v_admin);
  verificar('K9 completar una cedula vacia no exige motivo', v_c = 0, 'codigo ' || v_c);

  -- ---------------------------------------------------------------- inactivar / reactivar
  v_c := inact(v_final, v_admin);
  verificar('I1 no inactiva a quien tiene un usuario activo', v_c = -20197, 'codigo ' || v_c);
  v_c := inact(v_ana, v_admin);
  verificar('I2 inactiva una persona sin conexiones ni usuario', v_c = 0, 'codigo ' || v_c);
  v_c := modif(v_ana, 'Ana', 'Prueba', null, null, null, v_admin);
  verificar('I3 una persona inactiva no se modifica', v_c = -20196, 'codigo ' || v_c);
  v_c := inact(v_ana, v_admin);
  verificar('I4 no se inactiva dos veces', v_c = -20196, 'codigo ' || v_c);
  v_c := react(v_ana, v_admin);
  verificar('I5 reactiva la persona', v_c = 0, 'codigo ' || v_c);
  select estado into v_txt from persona where id_persona = v_ana;
  verificar('I6 vuelve a ACTIVA', v_txt = 'ACTIVA', v_txt);
  v_c := react(v_ana, v_admin);
  verificar('I7 no se reactiva una persona activa', v_c = -20196, 'codigo ' || v_c);

  rollback to sp_inicio;
  rollback;
  dbms_output.put_line('----');
  dbms_output.put_line(v_ok || ' pruebas correctas, ' || v_fallo || ' con fallo. Todo se deshizo (rollback).');
end;
/
