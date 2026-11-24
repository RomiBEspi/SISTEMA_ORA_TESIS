-- =====================================================================
-- AGUATERA - Paso 16B_3: historial de comprobantes y pagos de Pytyvora (hasta septiembre de 2026)
-- Generado por generar_carga_pytyvora.py desde la planilla de deudores.
-- Cada periodo se emite con PKG_FACTURACION (como el 1 del mes siguiente) y, si la planilla lo
-- da por pagado, se registra un pago en efectivo y se imputa con PKG_PAGOS. Octubre lo emite
-- la corrida diaria real (paso 16C). No repetible. Las fechas de los pagos son las de la carga.
-- Cadena de periodos: 1 = pagado, 0 = impago; empieza en el alta y termina en septiembre de 2026.
-- =====================================================================
set serveroutput on size unlimited
set define off

declare
  v_id_empresa      number;
  v_id_conexion     number;
  v_id_comprobante  number;
  v_id_pago         number;
  v_aplicado_gs     number;
  v_saldo_favor_gs  number;
  v_cantidad        number;
  v_emitidos        number := 0;
  v_pagos           number := 0;
  v_errores         number := 0;

  procedure cargar(p_codigo varchar2, p_anio_alta number, p_cadena varchar2) is
    v_periodo date;
  begin
    select id_conexion into v_id_conexion from conexion where id_empresa = v_id_empresa and codigo = p_codigo;
    select count(*) into v_cantidad from comprobante where id_conexion = v_id_conexion;
    if v_cantidad > 0 then
      raise_application_error(-20999, p_codigo || ' ya tiene comprobantes: la carga no se repite');
    end if;
    for v_indice in 1 .. length(p_cadena) loop
      v_periodo := add_months(to_date(p_anio_alta || '-01-01', 'YYYY-MM-DD'), v_indice - 1);
      v_id_comprobante := pkg_facturacion.emitir_comprobante(v_id_conexion, v_periodo,
                            cast(add_months(v_periodo, 1) + 8/24 as timestamp));
      v_emitidos := v_emitidos + 1;
      if substr(p_cadena, v_indice, 1) = '1' then
        v_id_pago := pkg_pagos.registrar_pago(v_id_conexion, 20000, 'EFECTIVO', null,
                       'Carga inicial: pago historico de ' || to_char(v_periodo, 'YYYY-MM') || ' segun la planilla');
        pkg_pagos.imputar_pago(v_id_pago, v_aplicado_gs, v_saldo_favor_gs);
        v_pagos := v_pagos + 1;
      end if;
    end loop;
  end;
begin
  select id_empresa into v_id_empresa from empresa where nombre = 'Pytyvora';

  begin
    cargar('PYT-001', 2024, '100000000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-001: ' || sqlerrm);
  end;
  begin
    cargar('PYT-002', 2024, '110000000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-002: ' || sqlerrm);
  end;
  begin
    cargar('PYT-003', 2024, '111000000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-003: ' || sqlerrm);
  end;
  begin
    cargar('PYT-004', 2024, '111100000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-004: ' || sqlerrm);
  end;
  begin
    cargar('PYT-005', 2024, '111111100000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-005: ' || sqlerrm);
  end;
  begin
    cargar('PYT-006', 2024, '111111110000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-006: ' || sqlerrm);
  end;
  begin
    cargar('PYT-007', 2024, '111111111000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-007: ' || sqlerrm);
  end;
  begin
    cargar('PYT-008', 2025, '000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-008: ' || sqlerrm);
  end;
  begin
    cargar('PYT-009', 2025, '100000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-009: ' || sqlerrm);
  end;
  begin
    cargar('PYT-010', 2025, '100000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-010: ' || sqlerrm);
  end;
  begin
    cargar('PYT-011', 2025, '111000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-011: ' || sqlerrm);
  end;
  begin
    cargar('PYT-012', 2025, '111111000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-012: ' || sqlerrm);
  end;
  begin
    cargar('PYT-013', 2025, '111111100000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-013: ' || sqlerrm);
  end;
  begin
    cargar('PYT-014', 2025, '111111100000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-014: ' || sqlerrm);
  end;
  begin
    cargar('PYT-015', 2025, '111111110000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-015: ' || sqlerrm);
  end;
  begin
    cargar('PYT-016', 2025, '111111111000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-016: ' || sqlerrm);
  end;
  begin
    cargar('PYT-017', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-017: ' || sqlerrm);
  end;
  begin
    cargar('PYT-018', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-018: ' || sqlerrm);
  end;
  begin
    cargar('PYT-019', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-019: ' || sqlerrm);
  end;
  begin
    cargar('PYT-020', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-020: ' || sqlerrm);
  end;
  begin
    cargar('PYT-021', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-021: ' || sqlerrm);
  end;
  begin
    cargar('PYT-022', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-022: ' || sqlerrm);
  end;
  begin
    cargar('PYT-023', 2026, '100000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-023: ' || sqlerrm);
  end;
  begin
    cargar('PYT-024', 2026, '110000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-024: ' || sqlerrm);
  end;
  begin
    cargar('PYT-025', 2026, '110000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-025: ' || sqlerrm);
  end;
  begin
    cargar('PYT-026', 2026, '111000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-026: ' || sqlerrm);
  end;
  begin
    cargar('PYT-027', 2026, '111000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-027: ' || sqlerrm);
  end;
  begin
    cargar('PYT-028', 2026, '111000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-028: ' || sqlerrm);
  end;
  begin
    cargar('PYT-029', 2026, '111110000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-029: ' || sqlerrm);
  end;
  begin
    cargar('PYT-030', 2026, '111111100');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-030: ' || sqlerrm);
  end;
  begin
    cargar('PYT-031', 2026, '111111100');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-031: ' || sqlerrm);
  end;
  begin
    cargar('PYT-032', 2026, '111111110');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-032: ' || sqlerrm);
  end;
  begin
    cargar('PYT-033', 2026, '111111110');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-033: ' || sqlerrm);
  end;
  begin
    cargar('PYT-034', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-034: ' || sqlerrm);
  end;
  begin
    cargar('PYT-035', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-035: ' || sqlerrm);
  end;
  begin
    cargar('PYT-036', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-036: ' || sqlerrm);
  end;
  begin
    cargar('PYT-037', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-037: ' || sqlerrm);
  end;
  begin
    cargar('PYT-038', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-038: ' || sqlerrm);
  end;
  begin
    cargar('PYT-039', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-039: ' || sqlerrm);
  end;
  begin
    cargar('PYT-040', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-040: ' || sqlerrm);
  end;
  begin
    cargar('PYT-041', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-041: ' || sqlerrm);
  end;
  begin
    cargar('PYT-042', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-042: ' || sqlerrm);
  end;
  begin
    cargar('PYT-043', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-043: ' || sqlerrm);
  end;
  begin
    cargar('PYT-044', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-044: ' || sqlerrm);
  end;
  begin
    cargar('PYT-045', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-045: ' || sqlerrm);
  end;
  begin
    cargar('PYT-046', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-046: ' || sqlerrm);
  end;
  begin
    cargar('PYT-047', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-047: ' || sqlerrm);
  end;
  begin
    cargar('PYT-048', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-048: ' || sqlerrm);
  end;
  begin
    cargar('PYT-049', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-049: ' || sqlerrm);
  end;
  begin
    cargar('PYT-050', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-050: ' || sqlerrm);
  end;
  begin
    cargar('PYT-051', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-051: ' || sqlerrm);
  end;
  begin
    cargar('PYT-052', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-052: ' || sqlerrm);
  end;
  begin
    cargar('PYT-053', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-053: ' || sqlerrm);
  end;
  begin
    cargar('PYT-054', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-054: ' || sqlerrm);
  end;
  begin
    cargar('PYT-055', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-055: ' || sqlerrm);
  end;
  begin
    cargar('PYT-056', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-056: ' || sqlerrm);
  end;
  begin
    cargar('PYT-057', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-057: ' || sqlerrm);
  end;
  begin
    cargar('PYT-058', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-058: ' || sqlerrm);
  end;
  begin
    cargar('PYT-059', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-059: ' || sqlerrm);
  end;
  begin
    cargar('PYT-060', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-060: ' || sqlerrm);
  end;
  begin
    cargar('PYT-061', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-061: ' || sqlerrm);
  end;
  begin
    cargar('PYT-062', 2024, '110000000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-062: ' || sqlerrm);
  end;
  begin
    cargar('PYT-063', 2025, '000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-063: ' || sqlerrm);
  end;
  begin
    cargar('PYT-064', 2025, '111000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-064: ' || sqlerrm);
  end;
  begin
    cargar('PYT-065', 2025, '111100000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-065: ' || sqlerrm);
  end;
  begin
    cargar('PYT-066', 2025, '111110000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-066: ' || sqlerrm);
  end;
  begin
    cargar('PYT-067', 2025, '111111110000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-067: ' || sqlerrm);
  end;
  begin
    cargar('PYT-068', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-068: ' || sqlerrm);
  end;
  begin
    cargar('PYT-069', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-069: ' || sqlerrm);
  end;
  begin
    cargar('PYT-070', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-070: ' || sqlerrm);
  end;
  begin
    cargar('PYT-071', 2026, '000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-071: ' || sqlerrm);
  end;
  begin
    cargar('PYT-072', 2026, '111110000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-072: ' || sqlerrm);
  end;
  begin
    cargar('PYT-073', 2026, '111111000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-073: ' || sqlerrm);
  end;
  begin
    cargar('PYT-074', 2026, '111111100');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-074: ' || sqlerrm);
  end;
  begin
    cargar('PYT-075', 2026, '111111110');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-075: ' || sqlerrm);
  end;
  begin
    cargar('PYT-076', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-076: ' || sqlerrm);
  end;
  begin
    cargar('PYT-077', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-077: ' || sqlerrm);
  end;
  begin
    cargar('PYT-078', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-078: ' || sqlerrm);
  end;
  begin
    cargar('PYT-079', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-079: ' || sqlerrm);
  end;
  begin
    cargar('PYT-080', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-080: ' || sqlerrm);
  end;
  begin
    cargar('PYT-081', 2024, '110000000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-081: ' || sqlerrm);
  end;
  begin
    cargar('PYT-082', 2024, '110000000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-082: ' || sqlerrm);
  end;
  begin
    cargar('PYT-083', 2024, '111000000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-083: ' || sqlerrm);
  end;
  begin
    cargar('PYT-084', 2024, '111000000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-084: ' || sqlerrm);
  end;
  begin
    cargar('PYT-085', 2024, '111100000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-085: ' || sqlerrm);
  end;
  begin
    cargar('PYT-086', 2024, '111110000000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-086: ' || sqlerrm);
  end;
  begin
    cargar('PYT-087', 2024, '111111111000000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-087: ' || sqlerrm);
  end;
  begin
    cargar('PYT-088', 2025, '000000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-088: ' || sqlerrm);
  end;
  begin
    cargar('PYT-089', 2025, '100000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-089: ' || sqlerrm);
  end;
  begin
    cargar('PYT-090', 2025, '110000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-090: ' || sqlerrm);
  end;
  begin
    cargar('PYT-091', 2025, '110000000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-091: ' || sqlerrm);
  end;
  begin
    cargar('PYT-092', 2025, '111100000000000000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-092: ' || sqlerrm);
  end;
  begin
    cargar('PYT-093', 2026, '100000000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-093: ' || sqlerrm);
  end;
  begin
    cargar('PYT-094', 2026, '111110000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-094: ' || sqlerrm);
  end;
  begin
    cargar('PYT-095', 2026, '111111000');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-095: ' || sqlerrm);
  end;
  begin
    cargar('PYT-096', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-096: ' || sqlerrm);
  end;
  begin
    cargar('PYT-097', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-097: ' || sqlerrm);
  end;
  begin
    cargar('PYT-098', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-098: ' || sqlerrm);
  end;
  begin
    cargar('PYT-099', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-099: ' || sqlerrm);
  end;
  begin
    cargar('PYT-100', 2026, '111111111');
  exception when others then
    v_errores := v_errores + 1;
    dbms_output.put_line('ERROR en PYT-100: ' || sqlerrm);
  end;

  if v_errores = 0 then
    commit;
    dbms_output.put_line('Comprobantes emitidos: ' || v_emitidos || ' | pagos registrados: ' || v_pagos);
    dbms_output.put_line('Esperado: 1488 comprobantes y 564 pagos');
  else
    rollback;
    dbms_output.put_line('Con errores: no se confirmo nada (' || v_errores || ')');
  end if;
end;
/

prompt === Verificacion ===
select count(*) as comprobantes, sum(case when estado = 'PAGADO' then 1 else 0 end) as pagados,
       sum(case when estado <> 'PAGADO' then 1 else 0 end) as con_saldo
  from comprobante where id_conexion in (select id_conexion from conexion where codigo like 'PYT-%');
select count(*) as usuarios_con_deuda, sum(saldo) as deuda_gs from (
  select cx.id_conexion, pkg_pagos.deuda_conexion(cx.id_conexion) as saldo
    from conexion cx where cx.codigo like 'PYT-%') where saldo > 0;
