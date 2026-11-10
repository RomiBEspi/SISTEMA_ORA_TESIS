#!/usr/bin/env python3
"""Genera los triggers de auditoria automatica de AGUATERA (Paso 11M).

Lee las tablas de 01_esquema.sql (y, si se indican, de scripts adicionales con
create table / alter table ... add) y escribe un script con un trigger
AFTER INSERT/UPDATE/DELETE por tabla auditada. Cada cambio de columna queda como
una fila en AUDITORIA_APLICATIVO (quien, cuando, que columna, valor anterior y nuevo).

Uso:  python3 generar_auditoria.py salida.sql [01_esquema.sql extra1.sql extra2.sql ...]
Si cambia el esquema, se vuelve a ejecutar y se vuelve a correr el script generado.
"""
import re
import sys

# --------------------------------------------------------------------------
# Que se audita. ev: I=insert U=update D=delete.
#   excl: columnas que no se auditan (ruido).   mask: se audita que cambiaron, sin mostrar el valor.
#   solo: unicamente estas columnas.            motivo: columna que se copia al campo MOTIVO.
#   emp: de donde sale la empresa cuando la tabla no tiene id_empresa ('usuario' o 'sistema').
# --------------------------------------------------------------------------
RUIDO = ['fecha_modificacion', 'fecha_creacion']
CONFIG = {
    'usuario':             dict(ev='IUD', mask=['clave_hash'], excl=['ultimo_acceso', 'intentos_fallidos'] + RUIDO),
    'usuario_rol':         dict(ev='ID', emp='usuario'),
    'persona':             dict(ev='IUD', excl=RUIDO),
    'documento_usuario':   dict(ev='IU'),
    'tarifa':              dict(ev='IU', excl=RUIDO),
    'tarifa_cargo':        dict(ev='IUD'),
    'lectura':             dict(ev='U', solo=['consumo_corregido_l'], motivo='motivo_correccion'),
    'pago':                dict(ev='IUD'),
    'pago_aplicacion':     dict(ev='IU'),
    'comprobante':         dict(ev='UD', excl=RUIDO),
    'evento_servicio':     dict(ev='IU'),
    'empresa':             dict(ev='IU'),
    'suscripcion':         dict(ev='IU'),
    'conexion':            dict(ev='IUD', excl=RUIDO),
    'nodo':                dict(ev='IUD', excl=['ultimo_contador_orden'] + RUIDO),
    'dispositivo':         dict(ev='IUD', mask=['clave_lora'], excl=RUIDO),
    'pasarela':            dict(ev='IUD', excl=['ultimo_contacto'] + RUIDO),
    'calibracion':         dict(ev='IU'),
    'orden_nodo':          dict(ev='IU', excl=RUIDO),
    'egreso':              dict(ev='IU', excl=RUIDO),
    'plan_pago':           dict(ev='IU', excl=RUIDO),
    'plan_pago_cuota':     dict(ev='IU'),
    'intimacion':          dict(ev='IU', excl=RUIDO),
    'config_pago_empresa': dict(ev='IUD', mask=['clave_privada_cifrada'], excl=RUIDO),
    'pedido_pago':         dict(ev='IU', excl=RUIDO),
    'plantilla_notificacion': dict(ev='IU', excl=RUIDO),
    'tasa_retributiva':    dict(ev='IU', emp='sistema', excl=RUIDO),
    'feriado':             dict(ev='ID', emp='sistema', excl=RUIDO),
    'proveedor_pago':      dict(ev='IU', emp='sistema'),
    'plan_servicio':       dict(ev='U', emp='sistema'),
    'parametro':           dict(ev='U', emp='sistema'),
}
MOTIVOS = ['motivo_anulacion', 'motivo_correccion', 'motivo_reversion', 'motivo_rechazo',
           'motivo_cierre', 'motivo_falla', 'motivo']
TIPOS_TEXTO_LARGO = ('clob', 'blob', 'raw', 'long')


def sin_comentarios(t):
    return re.sub(r'--[^\n]*', '', t)


def leer_tablas(archivos):
    tablas = {}
    for ruta in archivos:
        texto = sin_comentarios(open(ruta, encoding='utf-8').read())
        for m in re.finditer(r'create table (\w+)\s*\((.*?)\n\);', texto, re.S):
            cols = []
            for ln in m.group(2).split('\n'):
                mm = re.match(r'^\s{2}(\w+)\s+(number|varchar2|date|timestamp|clob|blob|raw|char)\b', ln)
                if mm and mm.group(1) != 'constraint':
                    cols.append((mm.group(1), mm.group(2)))
            pk = re.findall(r'^\s{2}(\w+)\s+number generated always as identity primary key', m.group(2), re.M)
            if not pk:
                cpk = re.findall(r'primary key\s*\(([^)]*)\)', m.group(2))
                pk = [c.strip() for c in cpk[0].split(',')] if cpk else []
            if not pk:
                cpk = re.findall(r'^\s{2}(\w+)\s+\w+(?:\([^)]*\))?\s+not null\s*$', m.group(2), re.M)
                inline = re.findall(r'^\s{2}(\w+)\s+date not null\s*\n\s+constraint \w+ primary key', m.group(2), re.M)
                pk = inline
            tablas[m.group(1)] = {'cols': cols, 'pk': pk}
        for m in re.finditer(r'alter table (\w+) add \((.*?)\);', texto, re.S):
            t = m.group(1)
            if t not in tablas:
                continue
            for ln in m.group(2).split('\n'):
                mm = re.match(r'^\s*(\w+)\s+(number|varchar2|date|timestamp|clob|blob|raw|char)\b', ln)
                if mm and mm.group(1) != 'constraint' and mm.group(1) not in [c for c, _ in tablas[t]['cols']]:
                    tablas[t]['cols'].append((mm.group(1), mm.group(2)))
    return tablas


def valor(col, tipo, pref):
    if tipo == 'number':
        return f'fn_aud_num({pref}{col})'
    if tipo == 'date':
        return f'fn_aud_fecha({pref}{col})'
    if tipo == 'timestamp':
        return f'fn_aud_ts({pref}{col})'
    return f'{pref}{col}'


def distinto(col):
    return (f'(:old.{col} <> :new.{col} or (:old.{col} is null and :new.{col} is not null)'
            f' or (:old.{col} is not null and :new.{col} is null))')


def generar(tabla, info, cfg):
    cols = dict(info['cols'])
    pk = info['pk']
    if not pk:
        raise SystemExit(f'No se encontro la clave primaria de {tabla}')
    mask = cfg.get('mask', [])
    excl = set(cfg.get('excl', []))
    solo = cfg.get('solo')
    auditables = []
    for c, t in info['cols']:
        if c in excl:
            continue
        if solo is not None and c not in solo:
            continue
        if t in TIPOS_TEXTO_LARGO and c not in mask:
            continue
        auditables.append(c)
    motivo = cfg.get('motivo') or next((m for m in MOTIVOS if m in cols), None)
    ent = tabla.upper()
    tiene_usuario = 'id_usuario' in cols

    def emp(pref):
        if 'id_empresa' in cols:
            return f'{pref}id_empresa'
        if cfg.get('emp') == 'usuario':
            return f'fn_empresa_de_usuario({pref}id_usuario)'
        return 'fn_empresa_sistema'

    def pk_expr(pref):
        return " || '/' || ".join(valor(c, cols[c], pref) for c in pk)

    def respaldo(pref):
        return f'{pref}id_usuario' if tiene_usuario else 'null'

    def resumen(pref):
        partes = []
        for c in auditables:
            v = "'***'" if c in mask else valor(c, cols[c], pref)
            partes.append(f"'{c}=' || {v}")
        return " || '; ' ||\n        ".join(partes) if partes else "null"

    ev = cfg['ev']
    eventos = []
    if 'I' in ev:
        eventos.append('insert')
    if 'U' in ev:
        eventos.append('update' + (f' of {", ".join(solo)}' if solo else ''))
    if 'D' in ev:
        eventos.append('delete')
    cabecera = ' or '.join(eventos)

    L = []
    L.append(f'create or replace trigger trg_aud_{tabla}')
    L.append(f'after {cabecera} on {tabla}')
    L.append('for each row')
    L.append('begin')
    primero = True

    def abre(cond):
        nonlocal primero
        L.append(('  if ' if primero else '  elsif ') + cond + ' then')
        primero = False

    if 'I' in ev:
        abre('inserting')
        L.append(f"    pr_auditar({emp(':new.')}, '{ent}', {pk_expr(':new.')}, 'INSERT', 'Alta del registro', null,")
        L.append(f"      {resumen(':new.')},")
        mot = f':new.{motivo}' if motivo else 'null'
        L.append(f"      {mot}, {respaldo(':new.')});")
    if 'D' in ev:
        abre('deleting')
        L.append(f"    pr_auditar({emp(':old.')}, '{ent}', {pk_expr(':old.')}, 'DELETE', 'Baja del registro',")
        L.append(f"      {resumen(':old.')},")
        L.append(f"      null, null, {respaldo(':old.')});")
    if 'U' in ev:
        L.append('  else' if not primero else '  if updating then')
        for c in auditables:
            L.append(f'    if {distinto(c)} then')
            if c in mask:
                ant, nue = "'***'", "'***'"
            else:
                ant, nue = valor(c, cols[c], ':old.'), valor(c, cols[c], ':new.')
            mot = f':new.{motivo}' if motivo else 'null'
            L.append(f"      pr_auditar({emp(':new.')}, '{ent}', {pk_expr(':new.')}, 'UPDATE', '{c}',")
            L.append(f"        {ant}, {nue}, {mot}, {respaldo(':new.')});")
            L.append('    end if;')
    L.append('  end if;')
    L.append('end;')
    L.append('/')
    return '\n'.join(L), len(auditables)


def main():
    salida = sys.argv[1]
    archivos = sys.argv[2:] or ['01_esquema.sql']
    tablas = leer_tablas(archivos)
    faltan = [t for t in CONFIG if t not in tablas]
    if faltan:
        raise SystemExit('Tablas configuradas que no existen en los scripts: ' + ', '.join(faltan))
    cab = ['-- =====================================================================',
           '-- AGUATERA - Paso 11M: triggers de auditoria automatica',
           '-- Generado por generar_auditoria.py a partir del esquema. No editar a mano:',
           '-- si cambia el esquema, volver a generar. Cada cambio queda en AUDITORIA_APLICATIVO.',
           '-- Requiere: 11M_1 (funciones y procedimiento de auditoria).',
           '-- ====================================================================='
           , '', 'set sqlblanklines on', 'set define off', '']
    partes = []
    resumen = []
    for t, cfg in CONFIG.items():
        txt, n = generar(t, tablas[t], cfg)
        partes.append(txt)
        resumen.append((t, cfg['ev'], n))
    pie = ['', 'begin',
           '  for r in (select object_type, object_name from user_objects',
           "             where status <> 'VALID' and object_type = 'TRIGGER') loop",
           "    execute immediate 'alter trigger ' || r.object_name || ' compile';",
           '  end loop;', 'end;', '/', '']
    open(salida, 'w', encoding='utf-8').write('\n'.join(cab) + '\n\n'.join(partes) + '\n' + '\n'.join(pie))
    print(f'{len(CONFIG)} triggers escritos en {salida}')
    for t, ev, n in resumen:
        print(f'  trg_aud_{t:<24} eventos={ev:<4} columnas auditadas={n}')


if __name__ == '__main__':
    main()
