-- 24C_3: comprueba desde AGUATERA que el cifrado funciona, que la clave cifrada cabe en config_pago_empresa
-- y que AGUATERA NO puede leer la llave maestra. Todo se deshace con rollback.
-- Ejecutar como AGUATERA (connect aguatera@oracloudatp_tp).
set serveroutput on size unlimited
set verify off
set define off
set sqlblanklines on

declare
  v_id_config   number;
  v_cifrado     raw(512);
  v_leido       raw(512);
  v_filas       number;
  v_total number := 0;
  v_bien  number := 0;

  procedure verificar(p_nombre varchar2, p_condicion boolean, p_detalle varchar2 default null) is
  begin
    v_total := v_total + 1;
    if p_condicion then
      v_bien := v_bien + 1;
      dbms_output.put_line('OK     ' || rpad(p_nombre, 66) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    else
      dbms_output.put_line('FALLO  ' || rpad(p_nombre, 66) || nvl2(p_detalle, ' [' || p_detalle || ']', ''));
    end if;
  end;
begin
  select max(c.id_config) into v_id_config
    from config_pago_empresa c join proveedor_pago p on p.id_proveedor = c.id_proveedor
   where p.codigo = 'SIMULADOR';

  v_cifrado := agua_secretos.pkg_secreto.cifrar('ClavePrivadaDePrueba0123456789ABCDEFGH');
  update config_pago_empresa set clave_privada_cifrada = v_cifrado where id_config = v_id_config;
  select clave_privada_cifrada into v_leido from config_pago_empresa where id_config = v_id_config;
  verificar('U1 la clave cifrada se guarda en config_pago_empresa', v_leido = v_cifrado, utl_raw.length(v_leido) || ' bytes');
  verificar('U2 al leerla y descifrarla vuelve la clave original',
            agua_secretos.pkg_secreto.descifrar(v_leido) = 'ClavePrivadaDePrueba0123456789ABCDEFGH');

  begin
    execute immediate 'select count(*) from agua_secretos.llave_maestra' into v_filas;
    verificar('U3 AGUATERA no puede leer la llave maestra', false, 'pudo leerla');
  exception when others then
    verificar('U3 AGUATERA no puede leer la llave maestra', sqlcode = -942, sqlerrm);
  end;
  dbms_output.put_line('Resultado: ' || v_bien || ' de ' || v_total || ' pruebas correctas');
  rollback;
end;
/

prompt === Despues del rollback: la clave de prueba no quedo guardada (esperado: 0) ===
select count(*) as con_clave_cifrada from config_pago_empresa c
  join proveedor_pago p on p.id_proveedor = c.id_proveedor
 where p.codigo = 'SIMULADOR' and c.clave_privada_cifrada is not null;
