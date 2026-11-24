-- =====================================================================
-- AGUATERA - Paso 17A_2: pruebas de los ajustes de la pasarela (repite las pruebas de 17A_1)
-- Ejecutar como AGUATERA. Crea su propia conexion de prueba y lo deshace todo con rollback.
-- =====================================================================
set serveroutput on size unlimited
set define off
set sqlblanklines on

prompt
prompt === Pruebas 17A (se deshacen al final) ===
declare
  v_id_empresa        number;
  v_id_usuario        number;
  v_id_proveedor_banc number;
  v_id_proveedor_sim  number;
  v_id_config_banc    number;
  v_id_config_sim     number;
  v_id_conexion       number;
  v_id_pedido         number;
  v_cantidad          number;
  v_codigo_error      number;

  procedure resultado(p_prueba varchar2, p_correcto boolean, p_detalle varchar2 default null) is
  begin
    dbms_output.put_line(case when p_correcto then 'OK   ' else 'FALLA' end || ' ' || p_prueba || nvl2(p_detalle, ' -> ' || p_detalle, ''));
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select id_usuario into v_id_usuario from usuario where nombre_usuario = 'proceso_sistema';
  select id_proveedor into v_id_proveedor_banc from proveedor_pago where codigo = 'BANCARD_VPOS';
  select id_proveedor into v_id_proveedor_sim  from proveedor_pago where codigo = 'SIMULADOR';
  -- Conexion de prueba propia (todavia puede no haber usuarios cargados); se deshace con el rollback
  insert into persona (id_empresa, nombre, apellido) values (v_id_empresa, 'Persona', 'Prueba17A');
  insert into conexion (id_empresa, id_persona, codigo, direccion)
    select v_id_empresa, id_persona, 'CON-17A', 'Prueba 17A' from persona
     where id_empresa = v_id_empresa and apellido = 'Prueba17A';
  select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = 'CON-17A';

  -- 1 la configuracion de Bancard guarda las URL nuevas y queda auditada
  insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, url_base, url_confirmacion, url_retorno,
                                   url_cancelacion, estado, id_usuario)
    values (v_id_empresa, v_id_proveedor_banc, 'PRUEBA', 'https://vpos.infonet.com.py:8888',
            'https://ejemplo.invalid/confirmacion', 'https://ejemplo.invalid/retorno', 'https://ejemplo.invalid/cancelacion',
            'INACTIVA', v_id_usuario);
  select id_config into v_id_config_banc from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_banc and ambiente = 'PRUEBA';
  select count(*) into v_cantidad from auditoria_aplicativo
   where entidad = 'CONFIG_PAGO_EMPRESA' and id_registro = to_char(v_id_config_banc) and accion = 'INSERT'
     and valor_nuevo like '%url_retorno=https://ejemplo.invalid/retorno%';
  resultado('1 configuracion Bancard con return_url y cancel_url, auditada', v_cantidad = 1);

  -- configuracion activa del simulador para poder crear pedidos
  select count(*) into v_cantidad from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_sim and ambiente = 'PRUEBA';
  if v_cantidad = 0 then
    insert into config_pago_empresa (id_empresa, id_proveedor, ambiente, clave_publica, url_base, estado, id_usuario)
      values (v_id_empresa, v_id_proveedor_sim, 'PRUEBA', 'SIM-17A', 'https://simulador.local', 'ACTIVA', v_id_usuario);
  end if;
  select id_config into v_id_config_sim from config_pago_empresa
   where id_empresa = v_id_empresa and id_proveedor = v_id_proveedor_sim and ambiente = 'PRUEBA';

  -- 2 un pedido guarda los datos de seguridad y queda auditado
  insert into pedido_pago (id_empresa, id_conexion, id_config, id_usuario, monto_gs, descripcion,
                           tipo_medio, origen_tarjeta, indice_riesgo)
    values (v_id_empresa, v_id_conexion, v_id_config_sim, v_id_usuario, 20000, 'Prueba 17A', 'credit', 'L', 3);
  select max(id_pedido) into v_id_pedido from pedido_pago where id_config = v_id_config_sim and descripcion = 'Prueba 17A';
  select count(*) into v_cantidad from auditoria_aplicativo
   where entidad = 'PEDIDO_PAGO' and id_registro = to_char(v_id_pedido) and accion = 'INSERT'
     and valor_nuevo like '%indice_riesgo=3%' and valor_nuevo like '%origen_tarjeta=L%';
  resultado('2 pedido con tipo de medio, origen e indice de riesgo, auditado', v_cantidad = 1);

  -- 3 origen de tarjeta invalido (debe fallar)
  v_codigo_error := 0;
  begin
    update pedido_pago set origen_tarjeta = 'X' where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('3 origen de tarjeta distinto de L o I (debe fallar con ORA-02290)', v_codigo_error = -2290, 'codigo=' || v_codigo_error);

  -- 4 indice de riesgo fuera de 0 a 9 (debe fallar). El 10 no cabe en la columna (ORA-01438); el -1 lo frena el control
  v_codigo_error := 0;
  begin
    update pedido_pago set indice_riesgo = 10 where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('4a indice de riesgo 10 (debe fallar con ORA-01438)', v_codigo_error = -1438, 'codigo=' || v_codigo_error);
  v_codigo_error := 0;
  begin
    update pedido_pago set indice_riesgo = -1 where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('4b indice de riesgo -1 (debe fallar con ORA-02290)', v_codigo_error = -2290, 'codigo=' || v_codigo_error);

  -- 5 tipo de reversa en un pedido que no esta revertido (debe fallar)
  v_codigo_error := 0;
  begin
    update pedido_pago set tipo_reversa = 'ROLLBACK' where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('5 tipo de reversa en un pedido no revertido (debe fallar con ORA-02290)', v_codigo_error = -2290, 'codigo=' || v_codigo_error);

  -- 6 tipo de reversa con valor desconocido (debe fallar)
  v_codigo_error := 0;
  begin
    update pedido_pago set estado = 'REVERTIDO', motivo_cierre = 'prueba', tipo_reversa = 'OTRO' where id_pedido = v_id_pedido;
  exception when others then v_codigo_error := sqlcode; end;
  resultado('6 revertir con un tipo de reversa desconocido (debe fallar)', v_codigo_error <> 0, 'codigo=' || v_codigo_error);

  rollback;
  dbms_output.put_line('Rollback hecho: no queda nada de las pruebas.');
exception when others then
  dbms_output.put_line('ERROR INESPERADO: ' || sqlerrm);
  rollback;
end;
/

prompt
prompt === Verificacion ===
column column_name format a18
select table_name, column_name, nullable from user_tab_columns
 where (table_name = 'CONFIG_PAGO_EMPRESA' and column_name in ('URL_RETORNO','URL_CANCELACION'))
    or (table_name = 'PEDIDO_PAGO' and column_name in ('TIPO_MEDIO','ORIGEN_TARJETA','INDICE_RIESGO','TIPO_REVERSA'))
 order by table_name, column_name;
select constraint_name, status from user_constraints
 where constraint_name in ('CK_PEDPAGO_ORIGEN','CK_PEDPAGO_RIESGO','CK_PEDPAGO_REVERSA') order by 1;
select count(*) as objetos_invalidos from user_objects where status <> 'VALID';
select count(*) as indices from user_indexes;
select count(*) as pedidos_de_prueba_restantes from pedido_pago where descripcion = 'Prueba 17A';
select count(*) as conexiones_de_prueba_restantes from conexion where codigo = 'CON-17A';
