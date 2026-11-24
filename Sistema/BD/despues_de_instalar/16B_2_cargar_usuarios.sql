-- =====================================================================
-- AGUATERA - Paso 16B_2: carga de los 100 usuarios de Pytyvora (persona + conexion)
-- Generado por generar_carga_pytyvora.py desde la planilla de deudores.
-- Ejecutar como AGUATERA. No repetible: si ya hay conexiones PYT-xxx se detiene.
-- Fecha de alta = 1 de enero del primer anio con deuda (1/1/2026 si no debe antes).
-- La cedula queda vacia: se completa despues.
-- =====================================================================
set serveroutput on size unlimited
set define off

declare
  v_id_empresa  number;
  v_id_persona  number;
  v_cantidad    number;

  procedure cargar(p_codigo varchar2, p_nombre varchar2, p_apellido varchar2, p_calle varchar2,
                   p_nro_casa varchar2, p_manzana varchar2, p_lote varchar2, p_alta date) is
  begin
    insert into persona (id_empresa, nombre, apellido) values (v_id_empresa, p_nombre, p_apellido)
      returning id_persona into v_id_persona;
    insert into conexion (id_empresa, id_persona, codigo, direccion, calle, nro_casa, manzana, lote)
      values (v_id_empresa, v_id_persona, p_codigo,
              p_calle || ', manzana ' || p_manzana || ', lote ' || p_lote, p_calle, p_nro_casa, p_manzana, p_lote);
    update conexion set estado = 'ACTIVA', fecha_creacion = p_alta
     where id_empresa = v_id_empresa and codigo = p_codigo;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';
  select count(*) into v_cantidad from conexion where id_empresa = v_id_empresa and codigo like 'PYT-%';
  if v_cantidad > 0 then
    raise_application_error(-20999, 'Ya hay ' || v_cantidad || ' conexiones PYT: la carga no se repite');
  end if;

  cargar('PYT-001', 'WILMA', 'PAREDES', 'CALLE PRINCIPAL', '4', '1', '9', date '2024-01-01');
  cargar('PYT-002', 'GLORIA', 'CHENA', 'CALLE PRINCIPAL', '5', '5', '5', date '2024-01-01');
  cargar('PYT-003', 'ARMANDO', 'BENÍTEZ', 'CALLE PRINCIPAL', '6', '3', '4-B', date '2024-01-01');
  cargar('PYT-004', 'BLÁSIDA', 'CABRAL', 'CALLE PRINCIPAL', '7', '6', '6', date '2024-01-01');
  cargar('PYT-005', 'GLORIA', 'FLORES', 'CALLE PRINCIPAL', '1', '2', '1', date '2024-01-01');
  cargar('PYT-006', 'RAMÓN', 'OCAMPO', 'CALLE PRINCIPAL', '8', '1', '16', date '2024-01-01');
  cargar('PYT-007', 'BLANCA', 'CONTRERAS', 'CALLE PRINCIPAL', '6', '5', '5-B', date '2024-01-01');
  cargar('PYT-008', 'RAMONA', 'AQUINO', 'CALLE PRINCIPAL', '2', '3', '2', date '2025-01-01');
  cargar('PYT-009', 'LIBRADO', 'FLECHA', 'CALLE PRINCIPAL', '3', '1', '7', date '2025-01-01');
  cargar('PYT-010', 'JORGELINA', 'LEITE', 'CALLE PRINCIPAL', '19', '6', '6-B', date '2025-01-01');
  cargar('PYT-011', 'MARCIANO', 'FLECHA', 'CALLE PRINCIPAL', '2', '1', '6', date '2025-01-01');
  cargar('PYT-012', 'CARMER', 'LÓPEZ', 'CALLE PRINCIPAL', '10', '6', '6-B', date '2025-01-01');
  cargar('PYT-013', 'ROSSANA', 'BRUTNA', 'CALLE PRINCIPAL', '5', '1', '10', date '2025-01-01');
  cargar('PYT-014', 'MARÍA', 'GARCÍA', 'CALLE PRINCIPAL', '6', '1', '14', date '2025-01-01');
  cargar('PYT-015', 'CELSO', 'CENTURIÓN', 'CALLE PRINCIPAL', '7', '2', '12', date '2025-01-01');
  cargar('PYT-016', 'WILFRIDO', 'ZARATE', 'CALLE PRINCIPAL', '5', '3', '3-B', date '2025-01-01');
  cargar('PYT-017', 'ROSSANA', 'CANO', 'CALLE PRINCIPAL', '5', '2', '8', date '2026-01-01');
  cargar('PYT-018', 'IGLESIA', 'REY DE REYES', 'CALLE PRINCIPAL', '1', '3', '1', date '2026-01-01');
  cargar('PYT-019', 'ALICIA', 'GÓNZALEZ', 'CALLE PRINCIPAL', '2', '4', '16', date '2026-01-01');
  cargar('PYT-020', 'PEDRO', 'INSAURRALDE', 'CALLE PRINCIPAL', '2', '5', '2', date '2026-01-01');
  cargar('PYT-021', 'ÁNGEL', 'CENTURIÓN', 'CALLE PRINCIPAL', '7', '7', '7', date '2026-01-01');
  cargar('PYT-022', 'VICTOR', 'BALBUENA', 'CALLE PRINCIPAL', '1', '8', '1', date '2026-01-01');
  cargar('PYT-023', 'ISIDORA', 'MARTÍNEZ', 'CALLE PRINCIPAL', '1', '1', '1-B', date '2026-01-01');
  cargar('PYT-024', 'ALICE', 'MARTÍNEZ', 'CALLE PRINCIPAL', '12', '5', '12', date '2026-01-01');
  cargar('PYT-025', 'MIGUEL ÁNGEL', 'DÍAZ', 'CALLE PRINCIPAL', '14', '6', '11', date '2026-01-01');
  cargar('PYT-026', 'ISABEL', 'GALEANO', 'CALLE PRINCIPAL', '7', '4', '24', date '2026-01-01');
  cargar('PYT-027', 'ESTELVINA', 'ROSA', 'CALLE PRINCIPAL', '5', '6', '4', date '2026-01-01');
  cargar('PYT-028', 'NORMA', 'ESCOBAR', 'CALLE PRINCIPAL', '20', '6', '17', date '2026-01-01');
  cargar('PYT-029', 'MARCY', 'ALVARENGA', 'CALLE PRINCIPAL', '17', '5', '16', date '2026-01-01');
  cargar('PYT-030', 'ESTELA', 'ACOSTA', 'CALLE PRINCIPAL', '4', '3', '6', date '2026-01-01');
  cargar('PYT-031', 'CRECENCIO', 'FLORENTÍN', 'CALLE PRINCIPAL', '9', '7', '9', date '2026-01-01');
  cargar('PYT-032', 'CARMEN ROCIO', 'ALVARENGA', 'CALLE PRINCIPAL', '13', '5', '13', date '2026-01-01');
  cargar('PYT-033', 'FELIPE', 'SOTELO', 'CALLE PRINCIPAL', '8', '7', '8', date '2026-01-01');
  cargar('PYT-034', 'VICTOR ANDRÉS', 'PAREDES', 'CALLE PRINCIPAL', '2', '7', '1', date '2026-01-01');
  cargar('PYT-035', 'VALERIA', 'GÓMEZ', 'CALLE PRINCIPAL', '1', '6', '1', date '2026-01-01');
  cargar('PYT-036', 'NORA', 'ESPINOLA', 'CALLE PRINCIPAL', '1', '7', '7-B', date '2026-01-01');
  cargar('PYT-037', 'GLORIA', 'ALFONZO', 'CALLE PRINCIPAL', '2', '8', '2', date '2026-01-01');
  cargar('PYT-038', 'EUGENIA', 'ESPINOLA', 'CALLE PRINCIPAL', '4', '2', '6', date '2026-01-01');
  cargar('PYT-039', 'MARÍA', 'AUXILIADORA', 'CALLE PRINCIPAL', '8', '2', '13', date '2026-01-01');
  cargar('PYT-040', 'CLAUDIA', 'SAMUDIO', 'CALLE PRINCIPAL', '9', '2', '16', date '2026-01-01');
  cargar('PYT-041', 'TEODORINA', 'PRIETO', 'CALLE PRINCIPAL', '3', '3', '3', date '2026-01-01');
  cargar('PYT-042', 'PERLA AIDEE', 'OVIEDO', 'CALLE PRINCIPAL', '1', '4', '15', date '2026-01-01');
  cargar('PYT-043', 'ANA DE JESÚS', 'DÍAZ', 'CALLE PRINCIPAL', '3', '4', '17', date '2026-01-01');
  cargar('PYT-044', 'ARNALDO', 'RIQUELME', 'CALLE PRINCIPAL', '6', '4', '23', date '2026-01-01');
  cargar('PYT-045', 'SOLEDAD', 'SANABRIA', 'CALLE PRINCIPAL', '8', '4', '4-B', date '2026-01-01');
  cargar('PYT-046', 'IGNACIA', 'GALEANO', 'CALLE PRINCIPAL', '1', '5', '5-B', date '2026-01-01');
  cargar('PYT-047', 'PETRONA', 'TROCHE', 'CALLE PRINCIPAL', '3', '5', '3', date '2026-01-01');
  cargar('PYT-048', 'LUCÍA', 'CAÑETE', 'CALLE PRINCIPAL', '4', '5', '4', date '2026-01-01');
  cargar('PYT-049', 'RAMÓN', 'ESCALANTE', 'CALLE PRINCIPAL', '7', '5', '6', date '2026-01-01');
  cargar('PYT-050', 'MARÍA', 'ESCALANTE', 'CALLE PRINCIPAL', '8', '5', '7', date '2026-01-01');
  cargar('PYT-051', 'SERGIO', 'FLORENTÍN', 'CALLE PRINCIPAL', '9', '5', '8', date '2026-01-01');
  cargar('PYT-052', 'JACINTA', 'ALVARENGA', 'CALLE PRINCIPAL', '10', '5', '9', date '2026-01-01');
  cargar('PYT-053', 'CATALINO', 'ALVARENGA', 'CALLE PRINCIPAL', '14', '5', '14', date '2026-01-01');
  cargar('PYT-054', 'DERLIS', 'NÚÑEZ', 'CALLE PRINCIPAL', '6', '6', '5', date '2026-01-01');
  cargar('PYT-055', 'ERIKA', 'CABRAL', 'CALLE PRINCIPAL', '8', '6', '7', date '2026-01-01');
  cargar('PYT-056', 'JUANA', 'MIRANDA', 'CALLE PRINCIPAL', '9', '6', '6-B', date '2026-01-01');
  cargar('PYT-057', 'ANDREA', 'NOCEDA', 'CALLE PRINCIPAL', '17', '6', '14', date '2026-01-01');
  cargar('PYT-058', 'JOSEFINA', 'LÓPEZ', 'CALLE PRINCIPAL', '6', '7', '6', date '2026-01-01');
  cargar('PYT-059', 'CARLOS', 'AREVALOS', 'CALLE PRINCIPAL', '11', '7', '7-B', date '2026-01-01');
  cargar('PYT-060', 'CINTHIA', 'PEREIRA', 'CALLE PRINCIPAL', '12', '7', '15', date '2026-01-01');
  cargar('PYT-061', 'LOURDES', 'GÓNZALEZ FUNEZ', 'CALLE PRINCIPAL', '13', '7', '16', date '2026-01-01');
  cargar('PYT-062', 'CAROLINA', 'MAIDANA', 'MARTILLO', '6', '1', '6', date '2024-01-01');
  cargar('PYT-063', 'MARTA', 'CORONEL', 'MARTILLO', '6', '11', '6', date '2025-01-01');
  cargar('PYT-064', 'NESTOR', 'ORTEGA', 'MARTILLO', '4', '1', '4', date '2025-01-01');
  cargar('PYT-065', 'ROMINA', 'RESQUIN', 'MARTILLO', '13', '11', '13', date '2025-01-01');
  cargar('PYT-066', 'MABEL', 'DE LEON', 'MARTILLO', '1', '11', '1', date '2025-01-01');
  cargar('PYT-067', 'LAURA', 'DÍAZ', 'MARTILLO', '1', '1', '1', date '2025-01-01');
  cargar('PYT-068', 'CLETO', 'PORTILLO', 'MARTILLO', '1', '2', '1', date '2026-01-01');
  cargar('PYT-069', 'FRANCISCO', 'VERA', 'MARTILLO', '12', '2', '12', date '2026-01-01');
  cargar('PYT-070', 'YOLANDA', 'ARANDA', 'MARTILLO', '13', '2', '13', date '2026-01-01');
  cargar('PYT-071', 'MICAELA', 'RUIZ', 'MARTILLO', '9', '11', '9', date '2026-01-01');
  cargar('PYT-072', 'AGUSTÍN', 'TORALES', 'MARTILLO', '5', '2', '5', date '2026-01-01');
  cargar('PYT-073', 'CELSO', 'BENÍTEZ', 'MARTILLO', '5', '11', '5', date '2026-01-01');
  cargar('PYT-074', 'ELIAS', 'PEREIRA', 'MARTILLO', '5', '1', '5', date '2026-01-01');
  cargar('PYT-075', 'LILIANA', 'AMARILLA', 'MARTILLO', '11', '11', '11', date '2026-01-01');
  cargar('PYT-076', 'MIGUELA', 'ZÁRATE', 'MARTILLO', '9', '2', '9', date '2026-01-01');
  cargar('PYT-077', 'JORGELINA', 'SANTA CRUZ', 'MARTILLO', '11', '2', '11', date '2026-01-01');
  cargar('PYT-078', 'ARNALO', 'IQUELME', 'MARTILLO', '3', '1', '3', date '2026-01-01');
  cargar('PYT-079', 'GLADYS', 'DELOSANTO', 'MARTILLO', '10', '11', '10', date '2026-01-01');
  cargar('PYT-080', 'ANIANA', 'FERREIRA', 'MARTILLO', '12', '11', '12', date '2026-01-01');
  cargar('PYT-081', 'MARÍA', 'IRALA', 'YVYRATY', '10', '3', '10', date '2024-01-01');
  cargar('PYT-082', 'HERMENEGILDA', 'ROJAS', 'YVYRATY', '19', '10', '19', date '2024-01-01');
  cargar('PYT-083', 'ÁNGELA', 'ACOSTA', 'YVYRATY', '5', '2', '5', date '2024-01-01');
  cargar('PYT-084', 'CLAUDIA', 'IRALA', 'YVYRATY', '20', '3', '20', date '2024-01-01');
  cargar('PYT-085', 'MARIANA', 'VERA', 'YVYRATY', '9', '10', '9', date '2024-01-01');
  cargar('PYT-086', 'MARCIANO', 'MARTÍNEZ', 'YVYRATY', '23', '3', '23', date '2024-01-01');
  cargar('PYT-087', 'VALENTINA', 'ROMERO', 'YVYRATY', '15', '10', '15', date '2024-01-01');
  cargar('PYT-088', 'VIVIANA', 'MARTÍNEZ', 'YVYRATY', '17', '10', '17', date '2025-01-01');
  cargar('PYT-089', 'EDGAR', 'IRALA', 'YVYRATY', '6', '3', '6', date '2025-01-01');
  cargar('PYT-090', 'DAVID', 'VEGA', 'YVYRATY', '11', '3', '11', date '2025-01-01');
  cargar('PYT-091', 'SANDRAS', 'GÓNZALEZ', 'YVYRATY', '20', '10', '20', date '2025-01-01');
  cargar('PYT-092', 'CELIA', 'CABALLERO CHAVEZ', 'YVYRATY', '18', '3', '18', date '2025-01-01');
  cargar('PYT-093', 'CECILIO', 'FARIÑA', 'YVYRATY', '19', '3', '19', date '2026-01-01');
  cargar('PYT-094', 'PATRICIA', 'BARRETO', 'YVYRATY', '21', '10', '21', date '2026-01-01');
  cargar('PYT-095', 'PERLA', 'GÓNZALEZ', 'YVYRATY', '2', '3', '2', date '2026-01-01');
  cargar('PYT-096', 'FULGENCIO', 'CABALLERO', 'YVYRATY', '21', '3', '21', date '2026-01-01');
  cargar('PYT-097', 'MARIELA MARLENE', 'ROJAS', 'YVYRATY', '3', '3', '3', date '2026-01-01');
  cargar('PYT-098', 'CIRILO', 'BARRETO', 'YVYRATY', '8', '3', '8', date '2026-01-01');
  cargar('PYT-099', 'FRANCISCA', 'BALBUENA', 'YVYRATY', '3', '10', '3', date '2026-01-01');
  cargar('PYT-100', 'VICTOR', 'RECALDE', 'YVYRATY', '11', '10', '11', date '2026-01-01');

  commit;
  select count(*) into v_cantidad from conexion where id_empresa = v_id_empresa and codigo like 'PYT-%';
  dbms_output.put_line('Usuarios cargados: ' || v_cantidad);
exception when others then
  dbms_output.put_line('ERROR: ' || sqlerrm);
  rollback;
end;
/

prompt === Verificacion ===
select count(*) as personas from persona where id_empresa = (select id_empresa from empresa where nombre = 'Pytyvora') and cedula is null;
select count(*) as conexiones_activas from conexion where codigo like 'PYT-%' and estado = 'ACTIVA';
select calle, count(*) as conexiones from conexion where codigo like 'PYT-%' group by calle order by 2 desc;
select extract(year from fecha_creacion) as anio_alta, count(*) as conexiones from conexion where codigo like 'PYT-%' group by extract(year from fecha_creacion) order by 1;
