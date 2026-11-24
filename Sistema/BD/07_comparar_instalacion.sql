-- =====================================================================
-- AGUATERA - Archivo 07: comparar dos esquemas
-- Ejecutar como ADMIN. Compara el esquema real (AGUATERA) con un esquema
-- de prueba donde se instalaron los archivos 00 a 06 y 09 desde cero
-- (AGUATERA_PRUEBA). Si el consolidado reproduce la base, todas las
-- consultas "solo en ..." devuelven "ninguna fila seleccionada".
--
-- Se ignoran los nombres generados por Oracle (SYS_...), el orden de las
-- columnas y las columnas ocultas de los indices basados en funciones.
-- =====================================================================

set define on
set linesize 220
set pagesize 200
set sqlblanklines on

define esq_a = AGUATERA
define esq_b = AGUATERA_PRUEBA

prompt
prompt === 1. Objetos por tipo (las dos columnas deben coincidir) ===
select object_type,
       sum(case when owner = '&esq_a' then 1 else 0 end) as en_a,
       sum(case when owner = '&esq_b' then 1 else 0 end) as en_b
  from dba_objects
 where owner in ('&esq_a','&esq_b')
   and object_type in ('TABLE','INDEX','TRIGGER','FUNCTION','PROCEDURE','VIEW','SEQUENCE','PACKAGE','PACKAGE BODY')
 group by object_type
 order by object_type;

prompt
prompt === 2. Objetos invalidos (debe dar ninguna fila) ===
select owner, object_type, object_name
  from dba_objects
 where owner in ('&esq_a','&esq_b') and status <> 'VALID';

prompt
prompt === 3. Columnas solo en A ===
select table_name, column_name, data_type, data_length, nvl(data_precision, -1) as prec,
       nvl(data_scale, -1) as escala, nullable, identity_column, virtual_column
  from dba_tab_cols where owner = '&esq_a' and hidden_column = 'NO'
minus
select table_name, column_name, data_type, data_length, nvl(data_precision, -1),
       nvl(data_scale, -1), nullable, identity_column, virtual_column
  from dba_tab_cols where owner = '&esq_b' and hidden_column = 'NO';

prompt
prompt === 4. Columnas solo en B ===
select table_name, column_name, data_type, data_length, nvl(data_precision, -1) as prec,
       nvl(data_scale, -1) as escala, nullable, identity_column, virtual_column
  from dba_tab_cols where owner = '&esq_b' and hidden_column = 'NO'
minus
select table_name, column_name, data_type, data_length, nvl(data_precision, -1),
       nvl(data_scale, -1), nullable, identity_column, virtual_column
  from dba_tab_cols where owner = '&esq_a' and hidden_column = 'NO';

prompt
prompt === 5. Cantidad de PK, UNIQUE y FK por tabla: solo en A ===
select table_name, constraint_type, count(*) as cantidad
  from dba_constraints
 where owner = '&esq_a' and constraint_type in ('P','U','R')
 group by table_name, constraint_type
minus
select table_name, constraint_type, count(*)
  from dba_constraints
 where owner = '&esq_b' and constraint_type in ('P','U','R')
 group by table_name, constraint_type;

prompt
prompt === 6. Cantidad de PK, UNIQUE y FK por tabla: solo en B ===
select table_name, constraint_type, count(*) as cantidad
  from dba_constraints
 where owner = '&esq_b' and constraint_type in ('P','U','R')
 group by table_name, constraint_type
minus
select table_name, constraint_type, count(*)
  from dba_constraints
 where owner = '&esq_a' and constraint_type in ('P','U','R')
 group by table_name, constraint_type;

prompt
prompt === 7. Restricciones con nombre propio: solo en A ===
select table_name, constraint_name, constraint_type, status
  from dba_constraints
 where owner = '&esq_a' and constraint_name not like 'SYS\_%' escape '\'
minus
select table_name, constraint_name, constraint_type, status
  from dba_constraints
 where owner = '&esq_b' and constraint_name not like 'SYS\_%' escape '\';

prompt
prompt === 8. Restricciones con nombre propio: solo en B ===
select table_name, constraint_name, constraint_type, status
  from dba_constraints
 where owner = '&esq_b' and constraint_name not like 'SYS\_%' escape '\'
minus
select table_name, constraint_name, constraint_type, status
  from dba_constraints
 where owner = '&esq_a' and constraint_name not like 'SYS\_%' escape '\';

prompt
prompt === 9. Indices con nombre propio: solo en A ===
select table_name, index_name, uniqueness, index_type
  from dba_indexes
 where owner = '&esq_a' and index_name not like 'SYS\_%' escape '\'
minus
select table_name, index_name, uniqueness, index_type
  from dba_indexes
 where owner = '&esq_b' and index_name not like 'SYS\_%' escape '\';

prompt
prompt === 10. Indices con nombre propio: solo en B ===
select table_name, index_name, uniqueness, index_type
  from dba_indexes
 where owner = '&esq_b' and index_name not like 'SYS\_%' escape '\'
minus
select table_name, index_name, uniqueness, index_type
  from dba_indexes
 where owner = '&esq_a' and index_name not like 'SYS\_%' escape '\';

prompt
prompt === 11. Triggers: solo en A ===
select trigger_name, table_name, trigger_type, triggering_event, status
  from dba_triggers where owner = '&esq_a'
minus
select trigger_name, table_name, trigger_type, triggering_event, status
  from dba_triggers where owner = '&esq_b';

prompt
prompt === 12. Triggers: solo en B ===
select trigger_name, table_name, trigger_type, triggering_event, status
  from dba_triggers where owner = '&esq_b'
minus
select trigger_name, table_name, trigger_type, triggering_event, status
  from dba_triggers where owner = '&esq_a';

prompt
prompt === 13. Cantidad de filas de datos de referencia (las dos columnas deben coincidir) ===
select 'TIPO_PRESTADORA' as tabla, (select count(*) from &esq_a..tipo_prestadora) as en_a, (select count(*) from &esq_b..tipo_prestadora) as en_b from dual
union all select 'REGIMEN_PRESTACION', (select count(*) from &esq_a..regimen_prestacion), (select count(*) from &esq_b..regimen_prestacion) from dual
union all select 'EMPRESA', (select count(*) from &esq_a..empresa), (select count(*) from &esq_b..empresa) from dual
union all select 'PERSONA', (select count(*) from &esq_a..persona), (select count(*) from &esq_b..persona) from dual
union all select 'USUARIO', (select count(*) from &esq_a..usuario), (select count(*) from &esq_b..usuario) from dual
union all select 'ROL', (select count(*) from &esq_a..rol), (select count(*) from &esq_b..rol) from dual
union all select 'PERMISO', (select count(*) from &esq_a..permiso), (select count(*) from &esq_b..permiso) from dual
union all select 'ROL_PERMISO', (select count(*) from &esq_a..rol_permiso), (select count(*) from &esq_b..rol_permiso) from dual
union all select 'TIPO_DOCUMENTO', (select count(*) from &esq_a..tipo_documento), (select count(*) from &esq_b..tipo_documento) from dual
union all select 'TIPO_DISPOSITIVO', (select count(*) from &esq_a..tipo_dispositivo), (select count(*) from &esq_b..tipo_dispositivo) from dual
union all select 'DISPOSITIVO', (select count(*) from &esq_a..dispositivo), (select count(*) from &esq_b..dispositivo) from dual
union all select 'TIPO_ALERTA', (select count(*) from &esq_a..tipo_alerta), (select count(*) from &esq_b..tipo_alerta) from dual
union all select 'TIPO_NOTIFICACION', (select count(*) from &esq_a..tipo_notificacion), (select count(*) from &esq_b..tipo_notificacion) from dual
union all select 'PLANTILLA_NOTIFICACION', (select count(*) from &esq_a..plantilla_notificacion), (select count(*) from &esq_b..plantilla_notificacion) from dual
union all select 'PLAN_SERVICIO', (select count(*) from &esq_a..plan_servicio), (select count(*) from &esq_b..plan_servicio) from dual
union all select 'SUSCRIPCION', (select count(*) from &esq_a..suscripcion), (select count(*) from &esq_b..suscripcion) from dual
union all select 'TIPO_CARGO', (select count(*) from &esq_a..tipo_cargo), (select count(*) from &esq_b..tipo_cargo) from dual
union all select 'TARIFA', (select count(*) from &esq_a..tarifa), (select count(*) from &esq_b..tarifa) from dual
union all select 'TARIFA_CARGO', (select count(*) from &esq_a..tarifa_cargo), (select count(*) from &esq_b..tarifa_cargo) from dual
union all select 'PARAMETRO', (select count(*) from &esq_a..parametro), (select count(*) from &esq_b..parametro) from dual
union all select 'CATEGORIA_EGRESO', (select count(*) from &esq_a..categoria_egreso), (select count(*) from &esq_b..categoria_egreso) from dual
union all select 'TASA_RETRIBUTIVA', (select count(*) from &esq_a..tasa_retributiva), (select count(*) from &esq_b..tasa_retributiva) from dual
union all select 'FERIADO', (select count(*) from &esq_a..feriado), (select count(*) from &esq_b..feriado) from dual
union all select 'PROVEEDOR_PAGO', (select count(*) from &esq_a..proveedor_pago), (select count(*) from &esq_b..proveedor_pago) from dual;

prompt
prompt === 14. Parametros: limites y valores por defecto distintos (debe dar ninguna fila) ===
select codigo, valor_defecto, valor_minimo, valor_maximo from &esq_a..parametro
minus
select codigo, valor_defecto, valor_minimo, valor_maximo from &esq_b..parametro;

prompt
prompt === 15. Funciones, procedimientos y vistas: solo en A ===
select object_type, object_name from dba_objects
 where owner = '&esq_a' and object_type in ('FUNCTION','PROCEDURE','VIEW')
minus
select object_type, object_name from dba_objects
 where owner = '&esq_b' and object_type in ('FUNCTION','PROCEDURE','VIEW');

prompt
prompt === 16. Funciones, procedimientos y vistas: solo en B ===
select object_type, object_name from dba_objects
 where owner = '&esq_b' and object_type in ('FUNCTION','PROCEDURE','VIEW')
minus
select object_type, object_name from dba_objects
 where owner = '&esq_a' and object_type in ('FUNCTION','PROCEDURE','VIEW');

prompt
prompt === 17. Codigo de paquetes (lineas): solo en A ===
select name, type, line, text from dba_source
 where owner = '&esq_a' and type in ('PACKAGE','PACKAGE BODY')
minus
select name, type, line, text from dba_source
 where owner = '&esq_b' and type in ('PACKAGE','PACKAGE BODY');

prompt
prompt === 18. Codigo de paquetes (lineas): solo en B ===
select name, type, line, text from dba_source
 where owner = '&esq_b' and type in ('PACKAGE','PACKAGE BODY')
minus
select name, type, line, text from dba_source
 where owner = '&esq_a' and type in ('PACKAGE','PACKAGE BODY');

prompt
prompt === 19. Texto de las vistas: debe dar ninguna fila ===
select a.view_name from dba_views a join dba_views b on b.view_name = a.view_name and b.owner = '&esq_b'
 where a.owner = '&esq_a' and a.text_length <> b.text_length;

prompt
prompt Comparacion terminada
