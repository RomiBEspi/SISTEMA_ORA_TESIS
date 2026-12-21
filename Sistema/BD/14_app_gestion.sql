-- =====================================================================
-- AGUATERA - Paso 14: vistas de la aplicacion y paquetes de seguridad, usuarios, conexiones y anulaciones
-- Ejecutar como AGUATERA. Va despues del 13.
-- Consolida los pasos posteriores al 17A; no incluye pruebas (ver despues_de_instalar/, archivos P14* y P17*).
-- =====================================================================
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on
-- ---- Permiso CONEXION_GESTIONAR y vista de conexiones (paso 22A) ----
insert into permiso (codigo, nombre, descripcion)
select 'CONEXION_GESTIONAR', 'Gestionar conexiones',
       'Registra conexiones domiciliarias, modifica su direccion, las activa y las da de baja'
  from dual
 where not exists (select 1 from permiso where codigo = 'CONEXION_GESTIONAR');

insert into rol_permiso (id_rol, id_permiso)
select r.id_rol, p.id_permiso
  from rol r join permiso p on p.codigo = 'CONEXION_GESTIONAR'
 where r.nombre = 'ADMINISTRADOR'
   and not exists (select 1 from rol_permiso rp where rp.id_rol = r.id_rol and rp.id_permiso = p.id_permiso);

create or replace view v_app_conexion as
select cx.id_empresa,
       cx.id_conexion,
       cx.codigo,
       cx.id_persona,
       p.nombre || ' ' || p.apellido as titular,
       p.cedula,
       cx.direccion,
       cx.calle,
       cx.nro_casa,
       cx.manzana,
       cx.lote,
       cx.estado,
       cx.estado_servicio,
       (select count(*) from comprobante c
         where c.id_conexion = cx.id_conexion and c.estado = 'VENCIDO')                     as comprobantes_vencidos,
       (select nvl(sum(c.monto_total_gs), 0) from comprobante c
         where c.id_conexion = cx.id_conexion and c.estado = 'VENCIDO')                     as deuda_vencida_gs,
       cx.fecha_creacion,
       cx.fecha_modificacion
  from conexion cx
  join persona p on p.id_persona = cx.id_persona and p.id_empresa = cx.id_empresa;
commit;
-- ---- Vistas de la aplicacion (pasos 18B, 20A y 23A) ----
create or replace view v_app_comprobante as
select c.id_empresa,
       c.id_comprobante,
       c.numero,
       c.tipo,
       c.periodo,
       cx.id_conexion,
       cx.codigo                                  as codigo_conexion,
       p.nombre || ' ' || p.apellido              as titular,
       cx.calle,
       cx.nro_casa,
       c.monto_total_gs,
       fn_saldo_comprobante(c.id_comprobante)     as saldo_gs,
       c.estado,
       c.fecha_emision,
       c.fecha_vencimiento,
       case when c.estado in ('EMITIDO', 'VENCIDO') and c.fecha_vencimiento < trunc(sysdate)
            then trunc(sysdate) - c.fecha_vencimiento else 0 end as dias_atraso
  from comprobante c
  join conexion cx on cx.id_conexion = c.id_conexion
  join persona p   on p.id_persona = c.id_persona;

create or replace view v_app_moroso as
select cx.id_empresa,
       cx.id_conexion,
       cx.codigo                                  as codigo_conexion,
       p.nombre || ' ' || p.apellido              as titular,
       cx.calle,
       cx.nro_casa,
       cx.manzana,
       cx.lote,
       cx.estado_servicio,
       d.meses_adeudados,
       d.deuda_gs,
       pkg_mora.deuda_vencida_gs(cx.id_conexion)  as deuda_vencida_gs,
       d.mora_desde
  from conexion cx
  join persona p on p.id_persona = cx.id_persona
  join (select id_conexion,
               count(*)                  as meses_adeudados,
               sum(fn_saldo_comprobante(id_comprobante)) as deuda_gs,
               min(case when estado = 'VENCIDO' then fecha_vencimiento end) as mora_desde
          from comprobante
         where estado in ('EMITIDO', 'VENCIDO')
         group by id_conexion) d on d.id_conexion = cx.id_conexion
 where d.deuda_gs > 0;
create or replace view v_app_plan_pago as
select pl.id_empresa,
       pl.id_plan_pago,
       pl.id_conexion,
       cx.codigo                     as codigo_conexion,
       p.nombre || ' ' || p.apellido as titular,
       pl.estado,
       pl.deuda_total_gs,
       pl.entrega_pct,
       pl.entrega_gs,
       pl.saldo_financiado_gs,
       pl.cantidad_cuotas,
       pl.interes_anual_pct,
       pl.fecha_creacion,
       pl.fecha_inicio,
       pl.fecha_cierre,
       pl.motivo_cierre
  from plan_pago pl
  join conexion cx on cx.id_conexion = pl.id_conexion
  join persona  p  on p.id_persona   = cx.id_persona;
create or replace view v_app_pago as
select pg.id_empresa,
       pg.id_pago,
       pg.id_conexion,
       cx.codigo                      as codigo_conexion,
       p.nombre || ' ' || p.apellido  as titular,
       pg.monto_gs,
       pg.medio_pago,
       pg.referencia_externa,
       pg.estado,
       pg.fecha_pago,
       u.nombre_usuario               as registrado_por,
       (select nvl(sum(a.monto_aplicado_gs), 0) from pago_aplicacion a
         where a.id_pago = pg.id_pago and a.estado = 'VIGENTE') as aplicado_gs,
       (select max(pe.id_pedido) from pedido_pago pe
         where pe.id_pago = pg.id_pago and pe.estado = 'APROBADO') as id_pedido_aprobado,
       pg.motivo_anulacion,
       pg.fecha_anulacion
  from pago pg
  join conexion cx on cx.id_conexion = pg.id_conexion and cx.id_empresa = pg.id_empresa
  join persona  p  on p.id_persona   = cx.id_persona  and p.id_empresa  = cx.id_empresa
  join usuario  u  on u.id_usuario   = pg.id_usuario;
-- ---- PKG_SEGURIDAD (paso 18A) ----
create or replace package pkg_seguridad as
  c_max_intentos constant pls_integer := 5;

  function  hash_clave(p_clave in varchar2, p_sal in varchar2 default null) return varchar2;
  function  verificar_clave(p_clave in varchar2, p_hash in varchar2) return boolean;
  procedure establecer_clave(p_id_usuario in number, p_clave in varchar2);

  -- Para APEX: esquema de autenticacion propio (devuelve verdadero si puede ingresar)
  function  autenticar(p_username in varchar2, p_password in varchar2) return boolean;

  -- Para APEX: esquemas de autorizacion (un permiso del catalogo) y datos de la sesion
  function  tiene_permiso(p_nombre_usuario in varchar2, p_codigo_permiso in varchar2) return boolean;
  function  id_usuario_de(p_nombre_usuario in varchar2) return number;
  function  id_empresa_de(p_nombre_usuario in varchar2) return number;

  -- Clave temporal: la genera el sistema, se muestra una sola vez a quien la entrega y obliga al
  -- usuario a cambiarla en su primer ingreso. Devuelve la clave en claro (no se guarda en ningun lado).
  function  asignar_clave_temporal(p_id_usuario in number, p_id_actor in number) return varchar2;
  -- El propio usuario cambia su clave (verifica la actual y aplica la politica). Quita la marca de cambio obligatorio.
  procedure cambiar_clave(p_id_usuario in number, p_clave_actual in varchar2, p_clave_nueva in varchar2);
  -- 'S' si el usuario debe cambiar su clave antes de usar el sistema
  function  debe_cambiar_clave(p_nombre_usuario in varchar2) return varchar2;
end pkg_seguridad;
/

create or replace package body pkg_seguridad as
  c_formato      constant varchar2(8)  := 'SHA512$';
  c_vueltas      constant pls_integer  := 2000;

  -- Calcula el hash con sal: SHA-512 encadenado "vueltas" veces
  function calcular(p_sal in varchar2, p_clave in varchar2, p_vueltas in pls_integer) return varchar2 is
    v_base  raw(2000) := utl_raw.cast_to_raw(p_sal || ':' || p_clave);
    v_hash  raw(64);
  begin
    select standard_hash(v_base, 'SHA512') into v_hash from dual;
    for v_i in 2 .. p_vueltas loop
      select standard_hash(utl_raw.concat(v_hash, v_base), 'SHA512') into v_hash from dual;
    end loop;
    return lower(rawtohex(v_hash));
  end;

  function hash_clave(p_clave in varchar2, p_sal in varchar2 default null) return varchar2 is
    v_sal varchar2(64);
  begin
    if p_clave is null then
      raise_application_error(-20150, 'La clave no puede estar vacia');
    end if;
    v_sal := p_sal;
    if v_sal is null then
      select substr(lower(rawtohex(standard_hash(
               sys_guid() || to_char(systimestamp, 'FF9') || dbms_random.value, 'SHA256'))), 1, 32)
        into v_sal from dual;
    end if;
    return c_formato || c_vueltas || '$' || v_sal || '$' || calcular(v_sal, p_clave, c_vueltas);
  end;

  function verificar_clave(p_clave in varchar2, p_hash in varchar2) return boolean is
    v_vueltas pls_integer;
    v_sal     varchar2(64);
    v_esperado varchar2(200);
  begin
    if p_clave is null or p_hash is null or p_hash not like c_formato || '%' then
      return false;
    end if;
    v_vueltas  := to_number(regexp_substr(p_hash, '^SHA512\$([0-9]+)\$', 1, 1, null, 1));
    v_sal      := regexp_substr(p_hash, '^SHA512\$[0-9]+\$([0-9a-f]+)\$', 1, 1, null, 1);
    v_esperado := regexp_substr(p_hash, '\$([0-9a-f]+)$', 1, 1, null, 1);
    if v_vueltas is null or v_sal is null or v_esperado is null then
      return false;
    end if;
    return calcular(v_sal, p_clave, v_vueltas) = v_esperado;
  exception when others then
    return false;
  end;

  procedure validar_politica(p_clave in varchar2) is
  begin
    if p_clave is null or length(p_clave) < 10 or length(p_clave) > 60
       or p_clave = lower(p_clave)      -- no tiene ninguna mayuscula
       or p_clave = upper(p_clave)      -- no tiene ninguna minuscula
       or regexp_instr(p_clave, '[0-9]') = 0 then
      raise_application_error(-20150,
        'La clave debe tener de 10 a 60 caracteres, con mayuscula, minuscula y numero');
    end if;
  end;

  procedure establecer_clave(p_id_usuario in number, p_clave in varchar2) is
    v_cantidad number;
  begin
    validar_politica(p_clave);
    update usuario
       set clave_hash = hash_clave(p_clave), intentos_fallidos = 0, debe_cambiar_clave = 'N', fecha_modificacion = sysdate
     where id_usuario = p_id_usuario;
    v_cantidad := sql%rowcount;
    if v_cantidad = 0 then
      raise_application_error(-20151, 'El usuario no existe');
    end if;
  end;

  -- Registra el resultado del intento en su propia transaccion, para que el contador de
  -- intentos fallidos no se pierda aunque APEX deshaga la transaccion de la pagina de ingreso
  procedure registrar_resultado(p_id_usuario in number, p_exito in boolean) is
    pragma autonomous_transaction;
  begin
    if p_exito then
      update usuario set intentos_fallidos = 0, ultimo_acceso = sysdate where id_usuario = p_id_usuario;
    else
      update usuario set intentos_fallidos = intentos_fallidos + 1 where id_usuario = p_id_usuario;
    end if;
    commit;
  end;

  function autenticar(p_username in varchar2, p_password in varchar2) return boolean is
    v_id        usuario.id_usuario%type;
    v_hash      usuario.clave_hash%type;
    v_estado    usuario.estado%type;
    v_intentos  usuario.intentos_fallidos%type;
    v_correcta  boolean;
  begin
    begin
      select id_usuario, clave_hash, estado, intentos_fallidos
        into v_id, v_hash, v_estado, v_intentos
        from usuario where upper(nombre_usuario) = upper(trim(p_username));
    exception when no_data_found then
      -- Usuario inexistente: se hace el mismo trabajo que con uno real y se devuelve falso
      v_correcta := verificar_clave(p_password, hash_clave('Relleno-Sin-Usuario-1'));
      return false;
    end;

    -- El usuario de los procesos no tiene una clave real: nunca ingresa
    if v_hash not like c_formato || '%' then
      return false;
    end if;

    -- Cuenta pendiente o desactivada: no ingresa. Solo si la clave es correcta se le explica el motivo
    -- (quien no conoce la clave sigue viendo el mensaje generico). Se verifica la clave en ambos casos,
    -- asi la demora no delata el estado de la cuenta.
    if v_estado in ('PENDIENTE', 'DESACTIVADO') then
      v_correcta := verificar_clave(p_password, v_hash);
      if v_correcta then
        begin
          apex_util.set_custom_auth_status(case v_estado
            when 'PENDIENTE' then 'Tu cuenta esta pendiente de aprobacion. La prestadora te avisara cuando este habilitada.'
            else 'Tu cuenta esta desactivada. Comunicate con la prestadora.' end);
        exception when others then
          null;  -- fuera de una sesion APEX (pruebas desde SQL) no hay donde mostrarlo
        end;
      end if;
      return false;
    end if;

    -- Solo ingresa una cuenta ACTIVA y no bloqueada
    if v_estado <> 'ACTIVO' or v_intentos >= c_max_intentos then
      return false;
    end if;

    v_correcta := verificar_clave(p_password, v_hash);
    registrar_resultado(v_id, v_correcta);
    return v_correcta;
  end;

  function id_usuario_de(p_nombre_usuario in varchar2) return number is
    v_id number;
  begin
    select id_usuario into v_id from usuario where upper(nombre_usuario) = upper(p_nombre_usuario);
    return v_id;
  exception when no_data_found then
    return null;
  end;

  function id_empresa_de(p_nombre_usuario in varchar2) return number is
    v_id number;
  begin
    select id_empresa into v_id from usuario where upper(nombre_usuario) = upper(p_nombre_usuario);
    return v_id;
  exception when no_data_found then
    return null;
  end;

  function tiene_permiso(p_nombre_usuario in varchar2, p_codigo_permiso in varchar2) return boolean is
    v_cantidad number;
  begin
    select count(*) into v_cantidad
      from usuario u
      join usuario_rol ur on ur.id_usuario = u.id_usuario
      join rol_permiso rp on rp.id_rol = ur.id_rol
      join permiso p on p.id_permiso = rp.id_permiso
     where upper(u.nombre_usuario) = upper(p_nombre_usuario)
       and u.estado = 'ACTIVO'
       and p.codigo = p_codigo_permiso;
    return v_cantidad > 0;
  end;

  -- Clave aleatoria de 14 caracteres (sin letras ni numeros ambiguos) con mayuscula, minuscula y numero
  function generar_clave return varchar2 is
    c_mayus  constant varchar2(24) := 'ABCDEFGHJKLMNPQRSTUVWXYZ';
    c_minus  constant varchar2(30) := 'abcdefghijkmnopqrstuvwxyz';
    c_todo   constant varchar2(60) := 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
    v_bytes  raw(64);
    v_clave  varchar2(14);
    v_pos    pls_integer;
  begin
    select standard_hash(sys_guid() || to_char(systimestamp, 'FF9') || dbms_random.value || dbms_random.value, 'SHA512')
      into v_bytes from dual;
    for v_i in 1 .. 14 loop
      v_pos := utl_raw.cast_to_binary_integer(utl_raw.substr(v_bytes, v_i * 2 - 1, 2)) ;
      v_pos := mod(abs(v_pos), case when v_i = 1 then 24 when v_i = 2 then 25 when v_i = 3 then 8 else 57 end) + 1;
      v_clave := v_clave || case
        when v_i = 1 then substr(c_mayus, v_pos, 1)
        when v_i = 2 then substr(c_minus, v_pos, 1)
        when v_i = 3 then substr('23456789', v_pos, 1)
        else substr(c_todo, v_pos, 1) end;
    end loop;
    return v_clave;
  end;

  function asignar_clave_temporal(p_id_usuario in number, p_id_actor in number) return varchar2 is
    v_empresa_actor  number;
    v_empresa_user   number;
    v_estado         usuario.estado%type;
    v_clave          varchar2(14);
  begin
    begin
      select id_empresa into v_empresa_actor from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    exception when no_data_found then
      raise_application_error(-20155, 'El usuario que actua no existe o no esta activo');
    end;
    begin
      select id_empresa, estado into v_empresa_user, v_estado
        from usuario where id_usuario = p_id_usuario for update;
    exception when no_data_found then
      raise_application_error(-20151, 'El usuario no existe');
    end;
    if v_empresa_user <> v_empresa_actor then
      raise_application_error(-20155, 'El usuario no es de la prestadora de quien actua');
    end if;
    if v_estado <> 'ACTIVO' then
      raise_application_error(-20156, 'Solo se asigna una clave temporal a un usuario ACTIVO (estado actual: ' || v_estado || ')');
    end if;
    v_clave := generar_clave;
    validar_politica(v_clave);
    update usuario
       set clave_hash = hash_clave(v_clave), intentos_fallidos = 0, debe_cambiar_clave = 'S', fecha_modificacion = sysdate
     where id_usuario = p_id_usuario;
    return v_clave;
  end;

  procedure cambiar_clave(p_id_usuario in number, p_clave_actual in varchar2, p_clave_nueva in varchar2) is
    v_hash usuario.clave_hash%type;
  begin
    begin
      select clave_hash into v_hash from usuario where id_usuario = p_id_usuario and estado = 'ACTIVO' for update;
    exception when no_data_found then
      raise_application_error(-20151, 'El usuario no existe o no esta activo');
    end;
    if v_hash not like c_formato || '%' or not verificar_clave(p_clave_actual, v_hash) then
      raise_application_error(-20153, 'La clave actual no es correcta');
    end if;
    if p_clave_nueva = p_clave_actual then
      raise_application_error(-20154, 'La clave nueva debe ser distinta de la actual');
    end if;
    validar_politica(p_clave_nueva);
    update usuario
       set clave_hash = hash_clave(p_clave_nueva), intentos_fallidos = 0, debe_cambiar_clave = 'N', fecha_modificacion = sysdate
     where id_usuario = p_id_usuario;
  end;

  function debe_cambiar_clave(p_nombre_usuario in varchar2) return varchar2 is
    v_marca varchar2(1);
  begin
    select debe_cambiar_clave into v_marca from usuario where upper(nombre_usuario) = upper(p_nombre_usuario);
    return v_marca;
  exception when no_data_found then
    return 'N';
  end;
end pkg_seguridad;
/

show errors package pkg_seguridad
show errors package body pkg_seguridad

whenever sqlerror continue
-- ---- PKG_USUARIOS (paso 21A) ----
create or replace package pkg_usuarios as
  -- Cantidad de documentos obligatorios (de tipos activos) que el usuario todavia no tiene aprobados
  function documentos_faltantes(p_id_usuario in number) return number;

  procedure revisar_documento(p_id_documento in number, p_estado in varchar2,
                              p_motivo in varchar2, p_id_revisor in number);
  procedure aprobar_usuario  (p_id_usuario in number, p_id_revisor in number);
  procedure rechazar_usuario (p_id_usuario in number, p_id_revisor in number);

  procedure desactivar_usuario (p_id_usuario in number, p_id_actor in number);
  procedure reactivar_usuario  (p_id_usuario in number, p_id_actor in number);
  procedure desbloquear_usuario(p_id_usuario in number, p_id_actor in number);

  -- CU-001: alta publica de una solicitud de usuario (queda PENDIENTE hasta que se apruebe, CU-002).
  -- Usa la persona existente de esa cedula si no tiene cuenta; si no existe, la crea.
  procedure registrar_solicitud(p_id_empresa in number, p_nombre in varchar2, p_apellido in varchar2,
                                p_cedula in varchar2, p_telefono in varchar2, p_email in varchar2,
                                p_direccion in varchar2, p_nombre_usuario in varchar2, p_clave in varchar2,
                                p_id_usuario out number);
  -- CU-001: presenta (o vuelve a presentar, si fue rechazado) un documento de una solicitud pendiente.
  -- Se identifica con el usuario y la clave de la solicitud.
  procedure adjuntar_documento(p_nombre_usuario in varchar2, p_clave in varchar2, p_id_tipo_documento in number,
                               p_nombre_archivo in varchar2, p_tipo_mime in varchar2, p_archivo in blob);

  -- CU-005: alta de un usuario administrativo (empleado de la prestadora) sobre una persona ya registrada.
  -- Queda ACTIVO con el rol ADMINISTRADOR y una clave temporal que debe cambiar en su primer ingreso.
  procedure crear_usuario_administrativo(p_id_persona in number, p_nombre_usuario in varchar2, p_email in varchar2,
                                         p_id_actor in number, p_id_usuario out number, p_clave_temporal out varchar2);
  -- Corrige el correo del usuario (el nombre de usuario no se modifica)
  procedure modificar_email(p_id_usuario in number, p_email in varchar2, p_id_actor in number);
  -- Otorga o quita el rol administrativo (ADMINISTRADOR; ADMIN_PLATAFORMA en la prestadora de la plataforma)
  procedure asignar_rol(p_id_usuario in number, p_rol in varchar2, p_id_actor in number);
  procedure quitar_rol (p_id_usuario in number, p_rol in varchar2, p_id_actor in number);
  -- Genera una clave temporal nueva para un usuario que olvido la suya (la devuelve una sola vez)
  function  restablecer_clave(p_id_usuario in number, p_id_actor in number) return varchar2;
end pkg_usuarios;
/

create or replace package body pkg_usuarios as

  procedure datos_usuario(p_id_usuario in number, p_id_empresa out number, p_id_persona out number,
                          p_estado out varchar2, p_nombre out varchar2, p_intentos out number) is
  begin
    select id_empresa, id_persona, estado, nombre_usuario, intentos_fallidos
      into p_id_empresa, p_id_persona, p_estado, p_nombre, p_intentos
      from usuario where id_usuario = p_id_usuario;
  exception when no_data_found then
    raise_application_error(-20170, 'El usuario no existe');
  end;

  procedure validar_actor(p_id_actor in number, p_id_empresa in number) is
    v_id_empresa_actor number;
  begin
    select id_empresa into v_id_empresa_actor from usuario where id_usuario = p_id_actor;
    if v_id_empresa_actor <> p_id_empresa then
      raise_application_error(-20172, 'Quien revisa no pertenece a la prestadora del usuario');
    end if;
  exception when no_data_found then
    raise_application_error(-20172, 'Quien revisa no existe');
  end;

  function documentos_faltantes(p_id_usuario in number) return number is
    v_faltantes number;
  begin
    select count(*) into v_faltantes
      from tipo_documento td
      join usuario u on u.id_empresa = td.id_empresa
     where u.id_usuario = p_id_usuario
       and td.obligatorio = 'S' and td.estado = 'ACTIVO'
       and not exists (select 1 from documento_usuario d
                        where d.id_usuario = u.id_usuario
                          and d.id_tipo_documento = td.id_tipo_documento
                          and d.estado = 'APROBADO');
    return v_faltantes;
  end;

  procedure revisar_documento(p_id_documento in number, p_estado in varchar2,
                              p_motivo in varchar2, p_id_revisor in number) is
    v_id_usuario number;
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
  begin
    begin
      select id_usuario into v_id_usuario from documento_usuario where id_documento = p_id_documento;
    exception when no_data_found then
      raise_application_error(-20173, 'El documento no existe');
    end;
    if p_estado not in ('APROBADO', 'RECHAZADO') then
      raise_application_error(-20173, 'El estado del documento debe ser APROBADO o RECHAZADO');
    end if;
    datos_usuario(v_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_revisor, v_id_empresa);
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20171, 'Solo se revisan documentos de usuarios pendientes');
    end if;
    if p_estado = 'RECHAZADO' and trim(p_motivo) is null then
      raise_application_error(-20174, 'Rechazar un documento exige indicar el motivo');
    end if;
    update documento_usuario
       set estado = p_estado,
           motivo_rechazo = case when p_estado = 'RECHAZADO' then substr(trim(p_motivo), 1, 250) end,
           id_usuario_revisor = p_id_revisor,
           fecha_revision = sysdate
     where id_documento = p_id_documento;
  end;

  procedure aprobar_usuario(p_id_usuario in number, p_id_revisor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
    v_id_rol     number;
    v_valores    pkg_notificacion.t_valores;
    v_id_notif   number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_revisor, v_id_empresa);
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20171, 'Solo se aprueban usuarios pendientes');
    end if;
    if documentos_faltantes(p_id_usuario) > 0 then
      raise_application_error(-20175, 'Faltan documentos obligatorios aprobados');
    end if;

    update usuario set estado = 'ACTIVO', fecha_modificacion = sysdate where id_usuario = p_id_usuario;
    select id_rol into v_id_rol from rol where nombre = 'USUARIO_FINAL';
    insert into usuario_rol (id_usuario, id_rol)
      select p_id_usuario, v_id_rol from dual
       where not exists (select 1 from usuario_rol where id_usuario = p_id_usuario and id_rol = v_id_rol);

    v_valores('usuario') := v_nombre;
    v_id_notif := pkg_notificacion.crear(v_id_empresa, v_id_persona, 'CUENTA_APROBADA', 'USUARIO', p_id_usuario, v_valores);
  end;

  procedure rechazar_usuario(p_id_usuario in number, p_id_revisor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
    v_motivos    varchar2(2000);
    v_valores    pkg_notificacion.t_valores;
    v_id_notif   number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_revisor, v_id_empresa);
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20171, 'Solo se rechazan solicitudes de usuarios pendientes');
    end if;

    -- Motivos: documentos rechazados con su motivo y documentos obligatorios que faltan
    select listagg(motivo, '; ') within group (order by motivo) into v_motivos
      from (select td.nombre || ': ' || d.motivo_rechazo as motivo
              from documento_usuario d
              join tipo_documento td on td.id_tipo_documento = d.id_tipo_documento
             where d.id_usuario = p_id_usuario and d.estado = 'RECHAZADO'
            union all
            select td.nombre || ': falta presentar o aprobar' as motivo
              from tipo_documento td
             where td.id_empresa = v_id_empresa and td.obligatorio = 'S' and td.estado = 'ACTIVO'
               and not exists (select 1 from documento_usuario d
                                where d.id_usuario = p_id_usuario
                                  and d.id_tipo_documento = td.id_tipo_documento
                                  and d.estado in ('APROBADO', 'RECHAZADO')));
    if v_motivos is null then
      raise_application_error(-20176, 'No hay motivo para rechazar: los documentos obligatorios estan aprobados');
    end if;

    update usuario set fecha_modificacion = sysdate where id_usuario = p_id_usuario;
    v_valores('usuario') := v_nombre;
    v_valores('motivo')  := substr(v_motivos, 1, 450);
    -- La clave de idempotencia incluye el minuto: cada decision se notifica, pero no se duplica el mismo aviso
    v_id_notif := pkg_notificacion.crear(v_id_empresa, v_id_persona, 'CUENTA_RECHAZADA', 'USUARIO',
                                         to_number(p_id_usuario || to_char(sysdate, 'YYMMDDHH24MI')), v_valores);
  end;

  procedure desactivar_usuario(p_id_usuario in number, p_id_actor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
    v_es_admin   number;
    v_otros_admin number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_actor, v_id_empresa);
    if p_id_usuario = p_id_actor then
      raise_application_error(-20177, 'No puede desactivar su propio usuario');
    end if;
    if v_estado <> 'ACTIVO' then
      raise_application_error(-20179, 'Solo se desactivan usuarios activos');
    end if;
    select count(*) into v_es_admin
      from usuario_rol ur join rol r on r.id_rol = ur.id_rol
     where ur.id_usuario = p_id_usuario and r.nombre = 'ADMINISTRADOR';
    if v_es_admin > 0 then
      select count(*) into v_otros_admin
        from usuario u
        join usuario_rol ur on ur.id_usuario = u.id_usuario
        join rol r on r.id_rol = ur.id_rol
       where u.id_empresa = v_id_empresa and u.estado = 'ACTIVO'
         and r.nombre = 'ADMINISTRADOR' and u.id_usuario <> p_id_usuario;
      if v_otros_admin = 0 then
        raise_application_error(-20178, 'No se puede desactivar al ultimo administrador activo');
      end if;
    end if;
    update usuario set estado = 'DESACTIVADO', fecha_modificacion = sysdate where id_usuario = p_id_usuario;
  end;

  procedure reactivar_usuario(p_id_usuario in number, p_id_actor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_actor, v_id_empresa);
    if v_estado <> 'DESACTIVADO' then
      raise_application_error(-20179, 'Solo se reactivan usuarios desactivados');
    end if;
    update usuario set estado = 'ACTIVO', intentos_fallidos = 0, fecha_modificacion = sysdate
     where id_usuario = p_id_usuario;
  end;

  procedure desbloquear_usuario(p_id_usuario in number, p_id_actor in number) is
    v_id_empresa number; v_id_persona number; v_estado varchar2(12); v_nombre varchar2(60); v_intentos number;
  begin
    datos_usuario(p_id_usuario, v_id_empresa, v_id_persona, v_estado, v_nombre, v_intentos);
    validar_actor(p_id_actor, v_id_empresa);
    if v_estado <> 'ACTIVO' then
      raise_application_error(-20179, 'Solo se desbloquean usuarios activos');
    end if;
    if v_intentos < pkg_seguridad.c_max_intentos then
      raise_application_error(-20180, 'El usuario no esta bloqueado');
    end if;
    update usuario set intentos_fallidos = 0, fecha_modificacion = sysdate where id_usuario = p_id_usuario;
  end;

  procedure registrar_solicitud(p_id_empresa in number, p_nombre in varchar2, p_apellido in varchar2,
                                p_cedula in varchar2, p_telefono in varchar2, p_email in varchar2,
                                p_direccion in varchar2, p_nombre_usuario in varchar2, p_clave in varchar2,
                                p_id_usuario out number) is
    v_estado_emp  empresa.estado%type;
    v_es_sistema  empresa.es_sistema%type;
    v_cuenta      number;
    v_nombre      varchar2(100) := substr(trim(p_nombre), 1, 100);
    v_apellido    varchar2(100) := substr(trim(p_apellido), 1, 100);
    v_cedula      varchar2(20)  := trim(p_cedula);
    v_telefono    varchar2(30)  := trim(p_telefono);
    v_email       varchar2(120) := lower(trim(p_email));
    v_direccion   varchar2(250) := substr(trim(p_direccion), 1, 250);
    v_usuario     varchar2(60)  := trim(p_nombre_usuario);
    v_id_persona  number;
    v_estado_pers persona.estado%type;
    v_hash        varchar2(255);
  begin
    p_id_usuario := null;

    -- Prestadora: debe existir, estar activa, no ser la de la plataforma y tener una suscripcion vigente
    begin
      select estado, es_sistema into v_estado_emp, v_es_sistema from empresa where id_empresa = p_id_empresa;
    exception when no_data_found then
      raise_application_error(-20181, 'La prestadora no existe');
    end;
    select count(*) into v_cuenta from suscripcion where id_empresa = p_id_empresa and fecha_fin is null;
    if v_estado_emp <> 'ACTIVA' or v_es_sistema = 'S' or v_cuenta = 0 then
      raise_application_error(-20181, 'La prestadora no esta disponible para registrar usuarios');
    end if;

    -- Formato de los datos
    if v_nombre is null or v_apellido is null then
      raise_application_error(-20182, 'Complete el nombre y el apellido');
    end if;
    if v_cedula is null or not regexp_like(v_cedula, '^[0-9]{5,10}$') then
      raise_application_error(-20182, 'La cedula debe tener entre 5 y 10 digitos, sin puntos ni guiones');
    end if;
    if v_email is null and v_telefono is null then
      raise_application_error(-20182, 'Indique al menos un correo electronico o un telefono');
    end if;
    if v_email is not null and not regexp_like(v_email, '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$') then
      raise_application_error(-20182, 'El correo electronico no tiene un formato valido');
    end if;
    if v_telefono is not null and not regexp_like(v_telefono, '^[0-9+() -]{6,30}$') then
      raise_application_error(-20182, 'El telefono solo admite digitos, espacios y los signos + ( ) -');
    end if;
    if v_usuario is null or not regexp_like(v_usuario, '^[A-Za-z0-9._-]{4,30}$') then
      raise_application_error(-20182, 'El usuario debe tener entre 4 y 30 caracteres: letras, numeros, punto, guion o guion bajo');
    end if;
    if p_clave is null or length(p_clave) < 8 or length(p_clave) > 64 or upper(p_clave) = upper(v_usuario) then
      raise_application_error(-20182, 'La clave debe tener entre 8 y 64 caracteres y ser distinta del usuario');
    end if;

    -- Unicidad: el ingreso no distingue mayusculas
    select count(*) into v_cuenta from usuario where upper(nombre_usuario) = upper(v_usuario);
    if v_cuenta > 0 then
      raise_application_error(-20183, 'El nombre de usuario ya esta en uso');
    end if;

    -- Persona: se usa la existente de esa cedula (si no tiene cuenta) o se crea una nueva
    begin
      select id_persona, estado into v_id_persona, v_estado_pers
        from persona where id_empresa = p_id_empresa and cedula = v_cedula;
      if v_estado_pers <> 'ACTIVA' then
        raise_application_error(-20185, 'La persona esta inactiva: comuniquese con la prestadora');
      end if;
      select count(*) into v_cuenta from usuario where id_persona = v_id_persona;
      if v_cuenta > 0 then
        raise_application_error(-20184, 'Ya existe una cuenta para esa cedula en la prestadora');
      end if;
      -- Solo se completan los datos de contacto que faltaban; los existentes no se pisan
      update persona
         set email = coalesce(email, v_email), telefono = coalesce(telefono, v_telefono),
             direccion = coalesce(direccion, v_direccion), fecha_modificacion = sysdate
       where id_persona = v_id_persona;
    exception when no_data_found then
      insert into persona (id_empresa, nombre, apellido, cedula, telefono, email, direccion)
        values (p_id_empresa, v_nombre, v_apellido, v_cedula, v_telefono, v_email, v_direccion)
        returning id_persona into v_id_persona;
    end;

    v_hash := pkg_seguridad.hash_clave(p_clave);
    begin
      insert into usuario (id_empresa, id_persona, nombre_usuario, email, clave_hash, estado)
        values (p_id_empresa, v_id_persona, v_usuario, v_email, v_hash, 'PENDIENTE')
        returning id_usuario into p_id_usuario;
    exception when dup_val_on_index then
      raise_application_error(-20183, 'El nombre de usuario o la persona ya tienen una cuenta');
    end;
  end;

  procedure adjuntar_documento(p_nombre_usuario in varchar2, p_clave in varchar2, p_id_tipo_documento in number,
                               p_nombre_archivo in varchar2, p_tipo_mime in varchar2, p_archivo in blob) is
    c_max_bytes constant number := 5 * 1024 * 1024;
    v_id_usuario  usuario.id_usuario%type;
    v_id_empresa  usuario.id_empresa%type;
    v_hash        usuario.clave_hash%type;
    v_estado      usuario.estado%type;
    v_correcta    boolean;
    v_cuenta      number;
    v_cab         raw(4);
    v_formato_ok  boolean;
    v_nombre_arch varchar2(255);
    v_estado_doc  documento_usuario.estado%type;
    v_id_doc      documento_usuario.id_documento%type;
  begin
    -- Identificacion: el mismo mensaje si el usuario no existe o la clave no coincide
    begin
      select id_usuario, id_empresa, clave_hash, estado
        into v_id_usuario, v_id_empresa, v_hash, v_estado
        from usuario where upper(nombre_usuario) = upper(trim(p_nombre_usuario));
    exception when no_data_found then
      v_correcta := pkg_seguridad.verificar_clave(p_clave, pkg_seguridad.hash_clave('Relleno-Sin-Usuario-1'));
      raise_application_error(-20186, 'Usuario o clave incorrectos');
    end;
    if v_hash not like 'SHA512$%' or not pkg_seguridad.verificar_clave(p_clave, v_hash) then
      raise_application_error(-20186, 'Usuario o clave incorrectos');
    end if;
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20187, 'Solo se presentan documentos mientras la solicitud esta pendiente');
    end if;

    select count(*) into v_cuenta from tipo_documento
     where id_tipo_documento = p_id_tipo_documento and id_empresa = v_id_empresa and estado = 'ACTIVO';
    if v_cuenta = 0 then
      raise_application_error(-20188, 'El tipo de documento no corresponde a la prestadora');
    end if;

    -- Archivo: tamano, tipo declarado y contenido real (los primeros bytes) deben coincidir
    if p_archivo is null or dbms_lob.getlength(p_archivo) = 0 or dbms_lob.getlength(p_archivo) > c_max_bytes then
      raise_application_error(-20189, 'El archivo debe pesar entre 1 byte y 5 MB');
    end if;
    v_cab := dbms_lob.substr(p_archivo, 4, 1);
    v_formato_ok :=
         (p_tipo_mime = 'application/pdf' and v_cab = utl_raw.cast_to_raw('%PDF'))
      or (p_tipo_mime = 'image/jpeg'      and substr(rawtohex(v_cab), 1, 6) = 'FFD8FF')
      or (p_tipo_mime = 'image/png'       and rawtohex(v_cab) = '89504E47');
    if v_formato_ok is null or not v_formato_ok then
      raise_application_error(-20189, 'Solo se admiten archivos PDF, JPG o PNG validos');
    end if;
    v_nombre_arch := coalesce(regexp_replace(substr(trim(p_nombre_archivo), 1, 255), '[^A-Za-z0-9._ -]', '_'), 'documento');

    -- Un documento por tipo: se reemplaza el presentado o rechazado, nunca el aprobado
    begin
      select id_documento, estado into v_id_doc, v_estado_doc
        from documento_usuario where id_usuario = v_id_usuario and id_tipo_documento = p_id_tipo_documento;
      if v_estado_doc = 'APROBADO' then
        raise_application_error(-20190, 'Ese documento ya fue aprobado y no se puede reemplazar');
      end if;
      update documento_usuario
         set nombre_archivo = v_nombre_arch, tipo_mime = p_tipo_mime, archivo = p_archivo,
             estado = 'PRESENTADO', motivo_rechazo = null, id_usuario_revisor = null,
             fecha_revision = null, fecha_presentacion = sysdate
       where id_documento = v_id_doc;
    exception when no_data_found then
      insert into documento_usuario (id_empresa, id_usuario, id_tipo_documento, nombre_archivo, tipo_mime, archivo)
        values (v_id_empresa, v_id_usuario, p_id_tipo_documento, v_nombre_arch, p_tipo_mime, p_archivo);
    end;
  end;

  -- ---------------------------------------------------------------- CU-005: administracion de usuarios
  -- Prestadora del actor (debe existir y estar ACTIVO) y si es la prestadora de la plataforma
  procedure datos_actor(p_id_actor in number, p_id_empresa out number, p_es_sistema out varchar2) is
  begin
    select u.id_empresa, e.es_sistema into p_id_empresa, p_es_sistema
      from usuario u join empresa e on e.id_empresa = u.id_empresa
     where u.id_usuario = p_id_actor and u.estado = 'ACTIVO';
  exception when no_data_found then
    raise_application_error(-20162, 'El usuario que actua no existe o no esta activo');
  end;

  -- Rol que ese actor puede otorgar o quitar
  function rol_gestionable(p_rol in varchar2, p_es_sistema in varchar2) return number is
    v_id_rol number;
  begin
    if upper(trim(p_rol)) <> case when p_es_sistema = 'S' then 'ADMIN_PLATAFORMA' else 'ADMINISTRADOR' end then
      raise_application_error(-20161, 'Ese rol no se asigna aqui. USUARIO_FINAL se asigna al aprobar la solicitud');
    end if;
    select id_rol into v_id_rol from rol where nombre = upper(trim(p_rol));
    return v_id_rol;
  exception when no_data_found then
    raise_application_error(-20161, 'El rol no existe');
  end;

  -- Bloquea al usuario y comprueba que sea de la prestadora del actor
  procedure cargar_usuario_de_actor(p_id_usuario in number, p_id_empresa_actor in number,
                                    p_estado out varchar2) is
    v_empresa number;
  begin
    select id_empresa, estado into v_empresa, p_estado from usuario where id_usuario = p_id_usuario for update;
    if v_empresa <> p_id_empresa_actor then
      raise_application_error(-20162, 'El usuario no es de la prestadora de quien actua');
    end if;
  exception when no_data_found then
    raise_application_error(-20162, 'El usuario no existe');
  end;

  procedure validar_email_usuario(p_email in varchar2) is
  begin
    if p_email is not null and not regexp_like(p_email, '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$') then
      raise_application_error(-20159, 'El correo electronico no tiene un formato valido');
    end if;
  end;

  procedure crear_usuario_administrativo(p_id_persona in number, p_nombre_usuario in varchar2, p_email in varchar2,
                                         p_id_actor in number, p_id_usuario out number, p_clave_temporal out varchar2) is
    v_empresa  number;
    v_sistema  varchar2(1);
    v_estado   persona.estado%type;
    v_email_p  persona.email%type;
    v_nombre   varchar2(60) := trim(p_nombre_usuario);
    v_email    varchar2(120);
    v_id_rol   number;
    v_n        number;
  begin
    datos_actor(p_id_actor, v_empresa, v_sistema);
    begin
      select estado, email into v_estado, v_email_p
        from persona where id_persona = p_id_persona and id_empresa = v_empresa for update;
    exception when no_data_found then
      raise_application_error(-20157, 'La persona no existe en la prestadora');
    end;
    if v_estado <> 'ACTIVA' then
      raise_application_error(-20157, 'La persona esta inactiva: reactivela primero');
    end if;
    select count(*) into v_n from usuario where id_persona = p_id_persona;
    if v_n > 0 then
      raise_application_error(-20158, 'La persona ya tiene un usuario');
    end if;
    if v_nombre is null or not regexp_like(v_nombre, '^[A-Za-z0-9._-]{4,30}$') then
      raise_application_error(-20159, 'El usuario debe tener entre 4 y 30 caracteres: letras, numeros, punto, guion o guion bajo');
    end if;
    v_email := lower(trim(nvl(p_email, v_email_p)));
    validar_email_usuario(v_email);
    select count(*) into v_n from usuario where upper(nombre_usuario) = upper(v_nombre);
    if v_n > 0 then
      raise_application_error(-20160, 'Ese nombre de usuario ya existe');
    end if;
    v_id_rol := rol_gestionable(case when v_sistema = 'S' then 'ADMIN_PLATAFORMA' else 'ADMINISTRADOR' end, v_sistema);
    begin
      -- La clave definitiva es la temporal que se asigna a continuacion; esta es solo un relleno
      insert into usuario (id_empresa, id_persona, nombre_usuario, email, clave_hash, estado)
      values (v_empresa, p_id_persona, v_nombre, v_email,
              pkg_seguridad.hash_clave('Relleno-' || sys_guid() || '-Aa1'), 'ACTIVO')
      returning id_usuario into p_id_usuario;
    exception when dup_val_on_index then
      raise_application_error(-20160, 'Ese nombre de usuario ya existe');
    end;
    insert into usuario_rol (id_usuario, id_rol) values (p_id_usuario, v_id_rol);
    p_clave_temporal := pkg_seguridad.asignar_clave_temporal(p_id_usuario, p_id_actor);
  end;

  procedure modificar_email(p_id_usuario in number, p_email in varchar2, p_id_actor in number) is
    v_empresa number;
    v_sistema varchar2(1);
    v_estado  usuario.estado%type;
    v_email   varchar2(120) := lower(trim(p_email));
  begin
    datos_actor(p_id_actor, v_empresa, v_sistema);
    cargar_usuario_de_actor(p_id_usuario, v_empresa, v_estado);
    validar_email_usuario(v_email);
    update usuario set email = v_email, fecha_modificacion = sysdate where id_usuario = p_id_usuario;
  end;

  procedure asignar_rol(p_id_usuario in number, p_rol in varchar2, p_id_actor in number) is
    v_empresa number;
    v_sistema varchar2(1);
    v_estado  usuario.estado%type;
    v_id_rol  number;
    v_n       number;
  begin
    datos_actor(p_id_actor, v_empresa, v_sistema);
    v_id_rol := rol_gestionable(p_rol, v_sistema);
    cargar_usuario_de_actor(p_id_usuario, v_empresa, v_estado);
    if v_estado <> 'ACTIVO' then
      raise_application_error(-20165, 'Solo se asigna un rol administrativo a un usuario ACTIVO (estado actual: ' || v_estado || ')');
    end if;
    select count(*) into v_n from usuario_rol where id_usuario = p_id_usuario and id_rol = v_id_rol;
    if v_n > 0 then
      raise_application_error(-20166, 'El usuario ya tiene ese rol');
    end if;
    insert into usuario_rol (id_usuario, id_rol) values (p_id_usuario, v_id_rol);
  end;

  procedure quitar_rol(p_id_usuario in number, p_rol in varchar2, p_id_actor in number) is
    v_empresa number;
    v_sistema varchar2(1);
    v_estado  usuario.estado%type;
    v_id_rol  number;
    v_n       number;
  begin
    datos_actor(p_id_actor, v_empresa, v_sistema);
    v_id_rol := rol_gestionable(p_rol, v_sistema);
    cargar_usuario_de_actor(p_id_usuario, v_empresa, v_estado);
    if p_id_usuario = p_id_actor then
      raise_application_error(-20163, 'No puede quitarse a si mismo el rol administrativo');
    end if;
    select count(*) into v_n from usuario_rol where id_usuario = p_id_usuario and id_rol = v_id_rol;
    if v_n = 0 then
      raise_application_error(-20166, 'El usuario no tiene ese rol');
    end if;
    -- La prestadora no puede quedarse sin ningun usuario activo con ese rol
    select count(*) into v_n
      from usuario_rol ur join usuario u on u.id_usuario = ur.id_usuario
     where ur.id_rol = v_id_rol and u.id_empresa = v_empresa and u.estado = 'ACTIVO'
       and u.id_usuario <> p_id_usuario;
    if v_n = 0 then
      raise_application_error(-20164, 'Es el ultimo usuario activo con ese rol: la prestadora no puede quedarse sin administrador');
    end if;
    delete from usuario_rol where id_usuario = p_id_usuario and id_rol = v_id_rol;
  end;

  function restablecer_clave(p_id_usuario in number, p_id_actor in number) return varchar2 is
  begin
    return pkg_seguridad.asignar_clave_temporal(p_id_usuario, p_id_actor);
  end;
end pkg_usuarios;
/

show errors
-- ---- PKG_CONEXION (paso 22B) ----
create or replace package pkg_conexion as
  -- Registra una conexion en estado PENDIENTE. Devuelve su id_conexion.
  function crear_conexion(
    p_id_persona in number,
    p_codigo     in varchar2,
    p_direccion  in varchar2,
    p_calle      in varchar2,
    p_nro_casa   in varchar2,
    p_manzana    in varchar2,
    p_lote       in varchar2,
    p_id_actor   in number) return number;

  -- Cambia la direccion de una conexion (no el titular ni el codigo)
  procedure modificar_conexion(
    p_id_conexion in number,
    p_direccion   in varchar2,
    p_calle       in varchar2,
    p_nro_casa    in varchar2,
    p_manzana     in varchar2,
    p_lote        in varchar2,
    p_id_actor    in number);

  -- PENDIENTE -> ACTIVA. Emite el comprobante del cargo de conexion (pago unico) si la tarifa vigente lo define
  procedure activar_conexion(p_id_conexion in number, p_id_actor in number);

  -- PENDIENTE o ACTIVA -> INACTIVA, si no tiene deuda, plan de pago activo ni corte pendiente
  procedure inactivar_conexion(p_id_conexion in number, p_id_actor in number);

  -- INACTIVA -> ACTIVA (no emite un nuevo cargo de conexion)
  procedure reactivar_conexion(p_id_conexion in number, p_id_actor in number);
end pkg_conexion;
/

create or replace package body pkg_conexion as

  -- Prestadora del actor; el actor debe existir y estar ACTIVO
  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception
    when no_data_found then
      raise_application_error(-20201, 'El usuario que actua no existe o no esta activo');
  end;

  -- Bloquea la conexion y comprueba que sea de la prestadora del actor
  procedure cargar_conexion(
    p_id_conexion in  number,
    p_id_actor    in  number,
    p_id_empresa  out number,
    p_estado      out varchar2) is
    v_empresa_actor number;
  begin
    begin
      select id_empresa, estado into p_id_empresa, p_estado
        from conexion where id_conexion = p_id_conexion for update;
    exception
      when no_data_found then
        raise_application_error(-20200, 'La conexion no existe');
    end;
    v_empresa_actor := empresa_del_actor(p_id_actor);
    if v_empresa_actor <> p_id_empresa then
      raise_application_error(-20202, 'La conexion no es de la prestadora del usuario que actua');
    end if;
  end;

  function crear_conexion(
    p_id_persona in number,
    p_codigo     in varchar2,
    p_direccion  in varchar2,
    p_calle      in varchar2,
    p_nro_casa   in varchar2,
    p_manzana    in varchar2,
    p_lote       in varchar2,
    p_id_actor   in number) return number is
    v_id_empresa  number;
    v_codigo      conexion.codigo%type := substr(upper(trim(p_codigo)), 1, 30);
    v_cantidad    number;
    v_id_conexion number;
  begin
    v_id_empresa := empresa_del_actor(p_id_actor);

    select count(*) into v_cantidad from persona
     where id_persona = p_id_persona and id_empresa = v_id_empresa and estado = 'ACTIVA';
    if v_cantidad = 0 then
      raise_application_error(-20203, 'La persona no existe o esta inactiva en su prestadora');
    end if;
    if v_codigo is null then
      raise_application_error(-20204, 'El codigo de la conexion es obligatorio');
    end if;
    select count(*) into v_cantidad from conexion
     where id_empresa = v_id_empresa and upper(codigo) = v_codigo;
    if v_cantidad > 0 then
      raise_application_error(-20205, 'Ya existe una conexion con el codigo ' || v_codigo);
    end if;
    if trim(p_direccion) is null then
      raise_application_error(-20206, 'La direccion es obligatoria');
    end if;

    insert into conexion (id_empresa, id_persona, codigo, direccion, calle, nro_casa, manzana, lote)
    values (v_id_empresa, p_id_persona, v_codigo, substr(trim(p_direccion), 1, 250),
            substr(trim(p_calle), 1, 60), substr(trim(p_nro_casa), 1, 10),
            substr(trim(p_manzana), 1, 10), substr(trim(p_lote), 1, 10))
    returning id_conexion into v_id_conexion;
    return v_id_conexion;
  end;

  procedure modificar_conexion(
    p_id_conexion in number,
    p_direccion   in varchar2,
    p_calle       in varchar2,
    p_nro_casa    in varchar2,
    p_manzana     in varchar2,
    p_lote        in varchar2,
    p_id_actor    in number) is
    v_id_empresa number;
    v_estado     conexion.estado%type;
  begin
    cargar_conexion(p_id_conexion, p_id_actor, v_id_empresa, v_estado);
    if v_estado = 'INACTIVA' then
      raise_application_error(-20207, 'Una conexion inactiva no se modifica: reactivela primero');
    end if;
    if trim(p_direccion) is null then
      raise_application_error(-20206, 'La direccion es obligatoria');
    end if;
    update conexion
       set direccion = substr(trim(p_direccion), 1, 250),
           calle     = substr(trim(p_calle), 1, 60),
           nro_casa  = substr(trim(p_nro_casa), 1, 10),
           manzana   = substr(trim(p_manzana), 1, 10),
           lote      = substr(trim(p_lote), 1, 10),
           fecha_modificacion = sysdate
     where id_conexion = p_id_conexion;
  end;

  procedure activar_conexion(p_id_conexion in number, p_id_actor in number) is
    v_id_empresa     number;
    v_estado         conexion.estado%type;
    v_id_comprobante number;
    v_con_cargo      number;
  begin
    cargar_conexion(p_id_conexion, p_id_actor, v_id_empresa, v_estado);
    if v_estado <> 'PENDIENTE' then
      raise_application_error(-20207, 'Solo se activa una conexion PENDIENTE (estado actual: ' || v_estado || ')');
    end if;
    -- El cargo de conexion se emite solo si la tarifa vigente lo define; si no, se activa sin cargo
    select count(*) into v_con_cargo
      from tarifa_cargo tc
      join tipo_cargo t on t.id_tipo_cargo = tc.id_tipo_cargo
     where t.codigo = 'CARGO_CONEXION'
       and tc.id_tarifa = pkg_facturacion.tarifa_vigente(v_id_empresa, trunc(sysdate));
    if v_con_cargo > 0 then
      v_id_comprobante := pkg_facturacion.emitir_conexion(p_id_conexion);
    end if;
    update conexion set estado = 'ACTIVA', fecha_modificacion = sysdate where id_conexion = p_id_conexion;
  end;

  procedure inactivar_conexion(p_id_conexion in number, p_id_actor in number) is
    v_id_empresa number;
    v_estado     conexion.estado%type;
    v_cantidad   number;
  begin
    cargar_conexion(p_id_conexion, p_id_actor, v_id_empresa, v_estado);
    if v_estado = 'INACTIVA' then
      raise_application_error(-20207, 'La conexion ya esta inactiva');
    end if;

    select count(*) into v_cantidad from comprobante
     where id_conexion = p_id_conexion and estado in ('EMITIDO', 'VENCIDO');
    if v_cantidad > 0 then
      raise_application_error(-20208, 'La conexion tiene ' || v_cantidad || ' comprobantes sin pagar');
    end if;
    select count(*) into v_cantidad from plan_pago
     where id_conexion = p_id_conexion and estado in ('PENDIENTE', 'VIGENTE');
    if v_cantidad > 0 then
      raise_application_error(-20209, 'La conexion tiene un plan de pago activo');
    end if;
    select count(*) into v_cantidad from evento_servicio
     where id_conexion = p_id_conexion and tipo = 'CORTE' and estado = 'PENDIENTE';
    if v_cantidad > 0 then
      raise_application_error(-20210, 'La conexion tiene un corte pendiente');
    end if;

    update conexion set estado = 'INACTIVA', fecha_modificacion = sysdate where id_conexion = p_id_conexion;
  end;

  procedure reactivar_conexion(p_id_conexion in number, p_id_actor in number) is
    v_id_empresa number;
    v_estado     conexion.estado%type;
  begin
    cargar_conexion(p_id_conexion, p_id_actor, v_id_empresa, v_estado);
    if v_estado <> 'INACTIVA' then
      raise_application_error(-20207, 'Solo se reactiva una conexion INACTIVA (estado actual: ' || v_estado || ')');
    end if;
    update conexion set estado = 'ACTIVA', fecha_modificacion = sysdate where id_conexion = p_id_conexion;
  end;
end pkg_conexion;
/

show errors
-- ---- PKG_ANULACION (paso 23A) ----
create or replace package pkg_anulacion as
  -- Anula un pago de la prestadora del actor, con motivo. Si vino de la pasarela con un pedido aprobado,
  -- revierte el pedido.
  procedure anular_pago(p_id_pago in number, p_motivo in varchar2, p_id_actor in number);

  -- Anula un plan de pago de la prestadora del actor que todavia no esta vigente, con motivo
  procedure anular_plan(p_id_plan_pago in number, p_motivo in varchar2, p_id_actor in number);
end pkg_anulacion;
/

create or replace package body pkg_anulacion as

  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception
    when no_data_found then
      raise_application_error(-20220, 'El usuario que actua no existe o no esta activo');
  end;

  procedure anular_pago(p_id_pago in number, p_motivo in varchar2, p_id_actor in number) is
    v_empresa_actor number;
    v_id_empresa    number;
    v_id_pedido     number;
    v_pasarela_real number;
  begin
    v_empresa_actor := empresa_del_actor(p_id_actor);
    begin
      select id_empresa into v_id_empresa from pago where id_pago = p_id_pago;
    exception
      when no_data_found then
        raise_application_error(-20221, 'El pago no existe');
    end;
    if v_id_empresa <> v_empresa_actor then
      raise_application_error(-20222, 'El pago no es de la prestadora del usuario que actua');
    end if;

    -- Un pago de una pasarela real (Bancard) no se anula solo en la base: el cliente seguiria cobrado en su
    -- tarjeta. Su reversa (rollback del mismo dia o anulacion manual por el portal) se hace con el adaptador.
    select count(*) into v_pasarela_real
      from pago pg
     where pg.id_pago = p_id_pago and pg.medio_pago = 'PASARELA'
       and not exists (select 1 from pedido_pago pe
                         join config_pago_empresa c on c.id_config = pe.id_config
                         join proveedor_pago pr on pr.id_proveedor = c.id_proveedor
                        where pe.id_pago = pg.id_pago and pr.codigo = 'SIMULADOR');
    if v_pasarela_real > 0 then
      raise_application_error(-20225, 'Un pago por pasarela real no se anula aqui: requiere la reversa en Bancard (rollback del mismo dia o anulacion por el portal de comercios)');
    end if;

    select max(id_pedido) into v_id_pedido from pedido_pago
     where id_pago = p_id_pago and estado = 'APROBADO';
    if v_id_pedido is not null then
      pkg_pago_online.revertir_pedido(v_id_pedido, p_motivo);
    else
      pkg_pagos.anular_pago(p_id_pago, p_motivo);
    end if;
  end;

  procedure anular_plan(p_id_plan_pago in number, p_motivo in varchar2, p_id_actor in number) is
    v_empresa_actor number;
    v_id_empresa    number;
  begin
    v_empresa_actor := empresa_del_actor(p_id_actor);
    begin
      select id_empresa into v_id_empresa from plan_pago where id_plan_pago = p_id_plan_pago;
    exception
      when no_data_found then
        raise_application_error(-20223, 'El plan de pago no existe');
    end;
    if v_id_empresa <> v_empresa_actor then
      raise_application_error(-20224, 'El plan de pago no es de la prestadora del usuario que actua');
    end if;
    pkg_plan_pago.anular_plan(p_id_plan_pago, p_motivo);
  end;
end pkg_anulacion;
/

show errors

-- CU-006: personas (alta, modificacion, correccion de cedula, inactivacion)
create or replace package pkg_personas as
  -- Registra una persona ACTIVA en la prestadora del actor. Devuelve su id_persona.
  function crear_persona(
    p_nombre    in varchar2,
    p_apellido  in varchar2,
    p_cedula    in varchar2,
    p_telefono  in varchar2,
    p_email     in varchar2,
    p_direccion in varchar2,
    p_id_actor  in number) return number;

  -- Modifica nombre, apellido y datos de contacto. NO modifica la cedula.
  procedure modificar_persona(
    p_id_persona in number,
    p_nombre     in varchar2,
    p_apellido   in varchar2,
    p_telefono   in varchar2,
    p_email      in varchar2,
    p_direccion  in varchar2,
    p_id_actor   in number);

  -- Completa la cedula (si no tenia) o la corrige (si ya tenia: el motivo es obligatorio)
  procedure corregir_cedula(
    p_id_persona in number,
    p_cedula     in varchar2,
    p_motivo     in varchar2,
    p_id_actor   in number);

  -- ACTIVA -> INACTIVA, si no tiene conexiones PENDIENTES o ACTIVAS ni un usuario PENDIENTE o ACTIVO
  procedure inactivar_persona(p_id_persona in number, p_id_actor in number);

  -- INACTIVA -> ACTIVA
  procedure reactivar_persona(p_id_persona in number, p_id_actor in number);
end pkg_personas;
/

create or replace package body pkg_personas as

  -- Prestadora del actor; el actor debe existir y estar ACTIVO
  function empresa_del_actor(p_id_actor in number) return number is
    v_id_empresa number;
  begin
    select id_empresa into v_id_empresa from usuario where id_usuario = p_id_actor and estado = 'ACTIVO';
    return v_id_empresa;
  exception
    when no_data_found then
      raise_application_error(-20191, 'El usuario que actua no existe o no esta activo');
  end;

  -- Bloquea la persona y comprueba que sea de la prestadora del actor
  procedure cargar_persona(p_id_persona in number, p_id_actor in number,
                           p_id_empresa out number, p_estado out varchar2, p_cedula out varchar2) is
    v_empresa_actor number;
  begin
    begin
      select id_empresa, estado, cedula into p_id_empresa, p_estado, p_cedula
        from persona where id_persona = p_id_persona for update;
    exception
      when no_data_found then
        raise_application_error(-20192, 'La persona no existe');
    end;
    v_empresa_actor := empresa_del_actor(p_id_actor);
    if v_empresa_actor <> p_id_empresa then
      raise_application_error(-20193, 'La persona no es de la prestadora del usuario que actua');
    end if;
  end;

  -- Validaciones de formato (las mismas que el registro publico, CU-001)
  procedure validar_contacto(p_telefono in varchar2, p_email in varchar2) is
  begin
    if p_email is not null and not regexp_like(p_email, '^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$') then
      raise_application_error(-20194, 'El correo electronico no tiene un formato valido');
    end if;
    if p_telefono is not null and not regexp_like(p_telefono, '^[0-9+() -]{6,30}$') then
      raise_application_error(-20194, 'El telefono solo admite digitos, espacios y los signos + ( ) -');
    end if;
  end;

  procedure validar_cedula(p_cedula in varchar2) is
  begin
    if p_cedula is null or not regexp_like(p_cedula, '^[0-9]{5,10}$') then
      raise_application_error(-20194, 'La cedula debe tener entre 5 y 10 digitos, sin puntos ni guiones');
    end if;
  end;

  -- La cedula no puede estar en otra persona de la misma prestadora
  procedure validar_cedula_libre(p_id_empresa in number, p_cedula in varchar2, p_id_persona in number) is
    v_n number;
  begin
    select count(*) into v_n from persona
     where id_empresa = p_id_empresa and cedula = p_cedula
       and (p_id_persona is null or id_persona <> p_id_persona);
    if v_n > 0 then
      raise_application_error(-20195, 'Ya existe una persona con esa cedula en la prestadora');
    end if;
  end;

  function crear_persona(
    p_nombre    in varchar2,
    p_apellido  in varchar2,
    p_cedula    in varchar2,
    p_telefono  in varchar2,
    p_email     in varchar2,
    p_direccion in varchar2,
    p_id_actor  in number) return number is
    v_id_empresa number;
    v_cedula     varchar2(20) := trim(p_cedula);
    v_telefono   varchar2(30) := trim(p_telefono);
    v_email      varchar2(120) := lower(trim(p_email));
    v_id         number;
  begin
    v_id_empresa := empresa_del_actor(p_id_actor);
    if trim(p_nombre) is null or trim(p_apellido) is null then
      raise_application_error(-20194, 'Complete el nombre y el apellido');
    end if;
    validar_cedula(v_cedula);
    validar_contacto(v_telefono, v_email);
    validar_cedula_libre(v_id_empresa, v_cedula, null);
    begin
      insert into persona (id_empresa, nombre, apellido, cedula, telefono, email, direccion)
      values (v_id_empresa, substr(trim(p_nombre), 1, 100), substr(trim(p_apellido), 1, 100), v_cedula,
              v_telefono, v_email, substr(trim(p_direccion), 1, 250))
      returning id_persona into v_id;
    exception
      when dup_val_on_index then
        raise_application_error(-20195, 'Ya existe una persona con esa cedula en la prestadora');
    end;
    return v_id;
  end;

  procedure modificar_persona(
    p_id_persona in number,
    p_nombre     in varchar2,
    p_apellido   in varchar2,
    p_telefono   in varchar2,
    p_email      in varchar2,
    p_direccion  in varchar2,
    p_id_actor   in number) is
    v_id_empresa number;
    v_estado     persona.estado%type;
    v_cedula     persona.cedula%type;
    v_telefono   varchar2(30) := trim(p_telefono);
    v_email      varchar2(120) := lower(trim(p_email));
  begin
    cargar_persona(p_id_persona, p_id_actor, v_id_empresa, v_estado, v_cedula);
    if v_estado = 'INACTIVA' then
      raise_application_error(-20196, 'Una persona inactiva no se modifica: reactivela primero');
    end if;
    if trim(p_nombre) is null or trim(p_apellido) is null then
      raise_application_error(-20194, 'Complete el nombre y el apellido');
    end if;
    validar_contacto(v_telefono, v_email);
    update persona
       set nombre    = substr(trim(p_nombre), 1, 100),
           apellido  = substr(trim(p_apellido), 1, 100),
           telefono  = v_telefono,
           email     = v_email,
           direccion = substr(trim(p_direccion), 1, 250),
           fecha_modificacion = sysdate
     where id_persona = p_id_persona;
  end;

  procedure corregir_cedula(
    p_id_persona in number,
    p_cedula     in varchar2,
    p_motivo     in varchar2,
    p_id_actor   in number) is
    v_id_empresa number;
    v_estado     persona.estado%type;
    v_anterior   persona.cedula%type;
    v_cedula     varchar2(20) := trim(p_cedula);
  begin
    cargar_persona(p_id_persona, p_id_actor, v_id_empresa, v_estado, v_anterior);
    if v_estado = 'INACTIVA' then
      raise_application_error(-20196, 'Una persona inactiva no se modifica: reactivela primero');
    end if;
    validar_cedula(v_cedula);
    if v_anterior is not null and v_anterior = v_cedula then
      raise_application_error(-20194, 'La cedula indicada es la misma que ya tiene la persona');
    end if;
    if v_anterior is not null and nvl(length(trim(p_motivo)), 0) < 10 then
      raise_application_error(-20198, 'Para corregir una cedula ya cargada indique el motivo (al menos 10 caracteres)');
    end if;
    validar_cedula_libre(v_id_empresa, v_cedula, p_id_persona);
    update persona set cedula = v_cedula, fecha_modificacion = sysdate where id_persona = p_id_persona;
    -- El trigger de auditoria ya registra el cambio de cedula; este registro agrega el motivo
    if v_anterior is not null then
      pr_auditar(v_id_empresa, 'PERSONA', to_char(p_id_persona), 'CORRECCION_CEDULA', 'cedula',
                 v_anterior, v_cedula, trim(p_motivo), p_id_actor);
    end if;
  exception
    when dup_val_on_index then
      raise_application_error(-20195, 'Ya existe una persona con esa cedula en la prestadora');
  end;

  procedure inactivar_persona(p_id_persona in number, p_id_actor in number) is
    v_id_empresa number;
    v_estado     persona.estado%type;
    v_cedula     persona.cedula%type;
    v_n          number;
  begin
    cargar_persona(p_id_persona, p_id_actor, v_id_empresa, v_estado, v_cedula);
    if v_estado <> 'ACTIVA' then
      raise_application_error(-20196, 'Solo se inactiva una persona ACTIVA (estado actual: ' || v_estado || ')');
    end if;
    select count(*) into v_n from conexion
     where id_persona = p_id_persona and id_empresa = v_id_empresa and estado in ('PENDIENTE', 'ACTIVA');
    if v_n > 0 then
      raise_application_error(-20197, 'La persona tiene ' || v_n || ' conexion(es) pendiente(s) o activa(s): inactivelas primero');
    end if;
    select count(*) into v_n from usuario
     where id_persona = p_id_persona and id_empresa = v_id_empresa and estado in ('PENDIENTE', 'ACTIVO');
    if v_n > 0 then
      raise_application_error(-20197, 'La persona tiene un usuario pendiente o activo: desactivelo primero');
    end if;
    update persona set estado = 'INACTIVA', fecha_modificacion = sysdate where id_persona = p_id_persona;
  end;

  procedure reactivar_persona(p_id_persona in number, p_id_actor in number) is
    v_id_empresa number;
    v_estado     persona.estado%type;
    v_cedula     persona.cedula%type;
  begin
    cargar_persona(p_id_persona, p_id_actor, v_id_empresa, v_estado, v_cedula);
    if v_estado <> 'INACTIVA' then
      raise_application_error(-20196, 'Solo se reactiva una persona INACTIVA (estado actual: ' || v_estado || ')');
    end if;
    update persona set estado = 'ACTIVA', fecha_modificacion = sysdate where id_persona = p_id_persona;
  end;
end pkg_personas;
/

show errors



-- ---------------------------------------------------------------------
-- Vistas de la aplicacion creadas despues del 18B (extraidas de la base real el 2026-11-28).
-- V_APP_USUARIO usa PKG_USUARIOS, por eso van al final del script.
-- ---------------------------------------------------------------------

-- v_app_documento_usuario: Documentos presentados por cada usuario (revision de solicitudes)
create or replace view v_app_documento_usuario ("ID_EMPRESA", "ID_DOCUMENTO", "ID_USUARIO", "NOMBRE_USUARIO", "TIPO_DOCUMENTO", "OBLIGATORIO", "NOMBRE_ARCHIVO", "ESTADO", "MOTIVO_RECHAZO", "REVISOR", "FECHA_PRESENTACION", "FECHA_REVISION") AS
  select d.id_empresa,
       d.id_documento,
       d.id_usuario,
       u.nombre_usuario,
       td.nombre as tipo_documento,
       td.obligatorio,
       d.nombre_archivo,
       d.estado,
       d.motivo_rechazo,
       rv.nombre_usuario as revisor,
       d.fecha_presentacion,
       d.fecha_revision
  from documento_usuario d
  join usuario u         on u.id_usuario = d.id_usuario
  join tipo_documento td on td.id_tipo_documento = d.id_tipo_documento
  left join usuario rv   on rv.id_usuario = d.id_usuario_revisor;

-- v_app_evento_servicio: Eventos de servicio (avisos, cortes, reactivaciones) por conexion
create or replace view v_app_evento_servicio ("ID_EMPRESA", "ID_EVENTO", "ID_CONEXION", "CODIGO_CONEXION", "TITULAR", "TIPO", "ESTADO", "MEDIO", "DIAS_MORA", "FECHA_EVENTO", "FECHA_PROGRAMADA", "FECHA_EJECUCION", "DETALLE") AS
  select ev.id_empresa,
       ev.id_evento,
       ev.id_conexion,
       cx.codigo                     as codigo_conexion,
       p.nombre || ' ' || p.apellido as titular,
       ev.tipo,
       ev.estado,
       ev.medio,
       ev.dias_mora,
       ev.fecha_evento,
       ev.fecha_programada,
       ev.fecha_ejecucion,
       ev.detalle
  from evento_servicio ev
  join conexion cx on cx.id_conexion = ev.id_conexion
  join persona  p  on p.id_persona   = cx.id_persona;

-- v_app_mi_comprobante: Comprobantes de la persona (usuario final); filtrar por id_persona
create or replace view v_app_mi_comprobante ("ID_EMPRESA", "ID_COMPROBANTE", "NUMERO", "TIPO", "PERIODO", "ID_CONEXION", "CODIGO_CONEXION", "TITULAR", "CALLE", "NRO_CASA", "MONTO_TOTAL_GS", "SALDO_GS", "ESTADO", "FECHA_EMISION", "FECHA_VENCIMIENTO", "DIAS_ATRASO", "ID_PERSONA") AS
  select v."ID_EMPRESA",v."ID_COMPROBANTE",v."NUMERO",v."TIPO",v."PERIODO",v."ID_CONEXION",v."CODIGO_CONEXION",v."TITULAR",v."CALLE",v."NRO_CASA",v."MONTO_TOTAL_GS",v."SALDO_GS",v."ESTADO",v."FECHA_EMISION",v."FECHA_VENCIMIENTO",v."DIAS_ATRASO", cx.id_persona
  from v_app_comprobante v
  join conexion cx on cx.id_conexion = v.id_conexion;

-- v_app_usuario: Usuarios de la prestadora con roles y documentos faltantes (usa PKG_USUARIOS)
create or replace view v_app_usuario ("ID_EMPRESA", "ID_USUARIO", "NOMBRE_USUARIO", "PERSONA", "EMAIL", "ESTADO", "INTENTOS_FALLIDOS", "BLOQUEADO", "ROLES", "DOCS_FALTANTES", "ULTIMO_ACCESO", "FECHA_CREACION") AS
  select u.id_empresa,
       u.id_usuario,
       u.nombre_usuario,
       p.nombre || ' ' || p.apellido as persona,
       u.email,
       u.estado,
       u.intentos_fallidos,
       -- 5 = intentos maximos de PKG_SEGURIDAD (una constante de paquete no se puede usar dentro de una vista)
       case when u.estado = 'ACTIVO' and u.intentos_fallidos >= 5 then 'S' else 'N' end as bloqueado,
       (select listagg(r.nombre, ', ') within group (order by r.nombre)
          from usuario_rol ur join rol r on r.id_rol = ur.id_rol
         where ur.id_usuario = u.id_usuario) as roles,
       case when u.estado = 'PENDIENTE' then pkg_usuarios.documentos_faltantes(u.id_usuario) end as docs_faltantes,
       u.ultimo_acceso,
       u.fecha_creacion
  from usuario u
  join persona p on p.id_persona = u.id_persona and p.id_empresa = u.id_empresa
 where u.nombre_usuario <> 'proceso_sistema';

create or replace view v_app_persona (
  id_empresa, id_persona, nombre, apellido, nombre_completo, cedula, telefono, email, direccion,
  estado, conexiones, nombre_usuario, estado_usuario, fecha_creacion, fecha_modificacion
) as
select p.id_empresa,
       p.id_persona,
       p.nombre,
       p.apellido,
       p.apellido || ', ' || p.nombre,
       p.cedula,
       p.telefono,
       p.email,
       p.direccion,
       p.estado,
       (select count(*) from conexion c
         where c.id_persona = p.id_persona and c.id_empresa = p.id_empresa),
       u.nombre_usuario,
       u.estado,
       p.fecha_creacion,
       p.fecha_modificacion
  from persona p
  left join usuario u on u.id_persona = p.id_persona and u.id_empresa = p.id_empresa;

prompt Vistas V_APP_*: 10 en este script (17 vistas en total en el esquema)
