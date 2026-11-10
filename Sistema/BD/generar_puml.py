#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
AGUATERA - Generador de diagramas ER (PlantUML) a partir de 01_esquema.sql.

Uso:
    python3 generar_puml.py                 (lee 01_esquema.sql, escribe en ./der)
    python3 generar_puml.py otro.sql carpeta

Como el DER se genera leyendo el mismo DDL que se instala, el diagrama no
puede quedar desactualizado respecto del script: si cambia 01_esquema.sql,
se vuelve a ejecutar este programa.

Para renderizar (Linux Mint):  sudo apt install plantuml graphviz
                               plantuml -tpng der/*.puml  (o: java -jar plantuml.jar -tpng der/*.puml)
"""
import os
import re
import sys

GRUPOS = [
    ('01_empresas_planes', 'Empresas, regímenes y planes',
     ['tipo_prestadora', 'regimen_prestacion', 'empresa', 'plan_servicio', 'suscripcion']),
    ('02_personas_acceso', 'Personas, usuarios, roles y documentos',
     ['persona', 'rol', 'permiso', 'rol_permiso', 'usuario', 'usuario_rol',
      'tipo_documento', 'documento_usuario']),
    ('03_conexiones_dispositivos', 'Conexiones, dispositivos, pasarelas y nodos',
     ['conexion', 'tipo_dispositivo', 'dispositivo', 'pasarela', 'pasarela_dispositivo',
      'nodo', 'nodo_dispositivo', 'calibracion']),
    ('04_medicion_ordenes_alertas', 'Medición, órdenes y alertas del nodo',
     ['lectura', 'orden_nodo', 'tipo_alerta', 'alerta_nodo']),
    ('05_tarifas_tasa', 'Tarifas y tasa retributiva',
     ['tipo_cargo', 'tarifa', 'tarifa_cargo', 'tasa_retributiva']),
    ('06_comprobantes_pagos', 'Comprobantes y pagos',
     ['comprobante', 'detalle_comprobante', 'pago', 'pago_aplicacion', 'pago_conciliacion']),
    ('07_pago_online', 'Pago online (pasarelas de pago)',
     ['proveedor_pago', 'config_pago_empresa', 'pedido_pago', 'evento_pago']),
    ('08_mora_intimacion_corte', 'Mora, intimación y corte',
     ['evento_servicio', 'intimacion']),
    ('09_planes_de_pago', 'Planes de pago del moroso',
     ['plan_pago', 'plan_pago_comprobante', 'plan_pago_cuota']),
    ('10_parametros_calendario_auditoria', 'Parámetros, calendario y auditoría',
     ['parametro', 'parametro_empresa', 'feriado', 'auditoria_aplicativo', 'auditoria_db']),
    ('11_notificaciones', 'Notificaciones',
     ['tipo_notificacion', 'plantilla_notificacion', 'notificacion', 'notificacion_envio']),
    ('12_egresos', 'Egresos de la prestadora',
     ['categoria_egreso', 'beneficiario', 'egreso', 'egreso_cuota', 'detalle_egreso']),
]

# EMPRESA y USUARIO son centros del modelo: casi todas las tablas llevan ID_EMPRESA e ID_USUARIO.
# Esas relaciones no se dibujan como lineas (saturarian cada diagrama); siguen visibles como
# columnas FK en cada tabla y estan listadas en der/RELACIONES.md.
HUBS = {'EMPRESA', 'USUARIO'}
OMITIR_EN_GENERAL = HUBS


def split_top(body):
    items, cur, depth, inq = [], [], 0, False
    for ch in body:
        if ch == "'":
            inq = not inq
        if not inq:
            if ch == '(':
                depth += 1
            elif ch == ')':
                depth -= 1
            elif ch == ',' and depth == 0:
                items.append(''.join(cur).strip())
                cur = []
                continue
        cur.append(ch)
    last = ''.join(cur).strip()
    if last:
        items.append(last)
    return items


def cols(s):
    return [c.strip().upper() for c in s.split(',')]


def leer_ddl(ruta):
    sql = open(ruta, encoding='utf-8').read()
    sql = re.sub(r'--[^\n]*', '', sql)
    tablas, orden = {}, []
    for m in re.finditer(r'create\s+table\s+(\w+)\s*\((.*?)\n\);', sql, re.S | re.I):
        nombre = m.group(1).upper()
        t = {'cols': [], 'pk': [], 'uk': [], 'fk': [], 'notnull': set()}
        for item in split_top(m.group(2)):
            low = item.lower()
            if low.startswith('constraint '):
                mm = re.search(r'primary key\s*\(([^)]*)\)', item, re.I)
                if mm:
                    t['pk'] = cols(mm.group(1))
                mm = re.search(r'^constraint\s+\w+\s+unique\s*\(([^)]*)\)', item, re.I)
                if mm:
                    t['uk'].append(cols(mm.group(1)))
                mm = re.search(r'foreign key\s*\(([^)]*)\)\s*references\s+(\w+)\s*\(([^)]*)\)',
                               item, re.I | re.S)
                if mm:
                    t['fk'].append((cols(mm.group(1)), mm.group(2).upper(), cols(mm.group(3))))
            else:
                nombre_col = item.split(None, 1)[0].upper()
                t['cols'].append(nombre_col)
                if 'primary key' in low:
                    t['pk'] = [nombre_col]
                if 'not null' in low or 'primary key' in low:
                    t['notnull'].add(nombre_col)
                mm = re.search(r'references\s+(\w+)\s*\((\w+)\)', item, re.I)
                if mm:
                    t['fk'].append(([nombre_col], mm.group(1).upper(), [mm.group(2).upper()]))
        tablas[nombre] = t
        orden.append(nombre)
    return tablas, orden


def relaciones(tablas):
    """Devuelve una lista (padre, hijo, etiqueta, padre_opcional, uno_a_uno)."""
    crudas = []
    for hijo, t in tablas.items():
        for fk_cols, padre, _ in t['fk']:
            etiqueta_cols = [c for c in fk_cols if c != 'ID_EMPRESA'] or fk_cols
            opcional = any(c not in t['notnull'] for c in fk_cols)
            claves = [t['pk']] + t['uk']
            uno_a_uno = any(k and set(k) <= set(fk_cols) for k in claves)
            crudas.append((padre, hijo, ' + '.join(etiqueta_cols), opcional, uno_a_uno))
    por_par = {}
    for r in crudas:
        por_par.setdefault((r[0], r[1]), []).append(r)
    resultado = []
    for (padre, hijo), lista in por_par.items():
        vistos = set()
        for r in lista:
            if r[2] in vistos:
                continue
            vistos.add(r[2])
            etiqueta = r[2] if len(lista) > 1 else ''
            resultado.append((padre, hijo, etiqueta, r[3], r[4]))
    return resultado


def entidad(nombre, t):
    fk_cols = {c for fk in t['fk'] for c in fk[0]}
    lineas = ['entity %s {' % nombre]
    for c in t['cols']:
        es_pk, es_fk = c in t['pk'], c in fk_cols
        if es_pk and es_fk:
            lineas.append('  +%s : PK, FK' % c)
        elif es_pk:
            lineas.append('  +%s : PK' % c)
        elif es_fk:
            lineas.append('  %s : FK' % c)
        else:
            lineas.append('  %s' % c)
    lineas.append('}')
    return '\n'.join(lineas)


def flecha(opcional_padre, uno_a_uno):
    izq = '|o' if opcional_padre else '||'
    der = 'o|' if uno_a_uno else 'o{'
    return '%s--%s' % (izq, der)


CABECERA = """@startuml {nombre}
title {titulo}
left to right direction
skinparam linetype ortho
skinparam shadowing false
skinparam dpi 130
skinparam nodesep 40
skinparam ranksep 60
"""

PIE = """
legend bottom
  PK = clave primaria, FK = clave foránea. Las tablas en gris pertenecen a otro grupo.
  ID_EMPRESA (FK a EMPRESA) e ID_USUARIO (FK a USUARIO) figuran como columnas FK y no se dibujan
  como líneas para no saturar el diagrama (ver RELACIONES.md).
endlegend
@enduml
"""


PIE_GENERAL = """
legend bottom
  ID_EMPRESA (FK a EMPRESA) e ID_USUARIO (FK a USUARIO) figuran como columnas FK y no se dibujan
  como líneas para no saturar el diagrama (ver el mapa de grupos y RELACIONES.md).
endlegend
@enduml
"""


def relaciones_del_grupo(miembros_u, rels):
    """Relaciones que se dibujan en el diagrama de un grupo: las que tocan a un miembro,
    en ambos sentidos, salvo las que salen de EMPRESA o USUARIO hacia tablas ajenas."""
    dibujar = []
    for r in rels:
        padre, hijo = r[0], r[1]
        if padre in HUBS and (padre not in miembros_u or hijo not in miembros_u):
            continue
        if padre in miembros_u or hijo in miembros_u:
            dibujar.append(r)
    return dibujar


def diagrama_grupo(nombre, titulo, miembros, tablas, rels):
    miembros_u = [m.upper() for m in miembros]
    usadas = relaciones_del_grupo(miembros_u, rels)
    externas = []
    for padre, hijo, etiqueta, opc, uno in usadas:
        for extremo in (padre, hijo):
            if extremo not in miembros_u and extremo not in externas:
                externas.append(extremo)
    salida = [CABECERA.format(nombre='der_' + nombre, titulo='DER %s - %s' % (nombre[:2], titulo))]
    for m in miembros_u:
        salida.append(entidad(m, tablas[m]))
        salida.append('')
    for e in externas:
        salida.append('entity %s #E0E0E0' % e)
    salida.append('')
    for padre, hijo, etiqueta, opc, uno in sorted(usadas):
        texto = '%s %s %s' % (padre, flecha(opc, uno), hijo)
        if etiqueta:
            texto += ' : %s' % etiqueta
        salida.append(texto)
    salida.append(PIE)
    return '\n'.join(salida)


def diagrama_general(tablas, rels):
    salida = [CABECERA.format(nombre='der_00_general',
                              titulo='DER general - %d tablas en %d grupos (sin líneas hacia EMPRESA y USUARIO)'
                              % (len(tablas), len(GRUPOS)))]
    salida = [x.replace('skinparam ranksep 60', 'skinparam ranksep 40').replace('skinparam nodesep 40', 'skinparam nodesep 20')
              for x in salida]
    for nombre, titulo, miembros in GRUPOS:
        salida.append('package "%s %s" {' % (nombre[:2], titulo))
        for m in miembros:
            salida.append('  entity %s' % m.upper())
        salida.append('}')
        salida.append('')
    for padre, hijo, etiqueta, opc, uno in sorted(rels):
        if padre in OMITIR_EN_GENERAL:
            continue
        salida.append('%s %s %s' % (padre, flecha(opc, uno), hijo))
    salida.append(PIE_GENERAL)
    return '\n'.join(salida)


def grupo_de_tablas():
    return {m.upper(): nombre for nombre, _, ms in GRUPOS for m in ms}


def diagrama_mapa(tablas, rels):
    grupo_de = grupo_de_tablas()
    cuenta = {}
    for padre, hijo, *_ in rels:
        if padre in HUBS:
            continue
        gp, gh = grupo_de[padre], grupo_de[hijo]
        if gp != gh:
            cuenta[(gp, gh)] = cuenta.get((gp, gh), 0) + 1
    salida = [CABECERA.format(nombre='der_00_mapa_de_grupos',
                              titulo='Mapa de grupos: de qué grupo depende cada grupo (número de relaciones)')]
    salida = [x.replace('left to right direction', 'top to bottom direction') for x in salida]
    salida.append('skinparam rectangle {\n  RoundCorner 12\n  BackgroundColor #F5F5F5\n}')
    for nombre, titulo, miembros in GRUPOS:
        lineas = []
        for k in range(0, len(miembros), 3):
            lineas.append(', '.join(m.upper() for m in miembros[k:k + 3]))
        texto = '**%s %s**\\n%s' % (nombre[:2], titulo, '\\n'.join(lineas))
        salida.append('rectangle "%s" as G%s' % (texto, nombre[:2]))
    salida.append('')
    for (gp, gh), n in sorted(cuenta.items()):
        salida.append('G%s --> G%s : %d' % (gp[:2], gh[:2], n))
    salida.append('')
    salida.append('legend bottom\n  La flecha va del grupo que contiene la tabla referenciada (padre) al grupo que la referencia (hijo).\n'
                  '  No se dibujan las referencias a EMPRESA (grupo 01) y USUARIO (grupo 02): casi todas las tablas las llevan.\nendlegend')
    salida.append('@enduml')
    return '\n'.join(salida), cuenta


def matriz_relaciones(tablas, orden, rels):
    """Documento que prueba la coherencia: cada clave foranea y los diagramas donde aparece."""
    grupo_de = grupo_de_tablas()
    dibujada_en = {}
    for nombre, titulo, miembros in GRUPOS:
        mu = [m.upper() for m in miembros]
        for padre, hijo, *_ in relaciones_del_grupo(mu, rels):
            dibujada_en.setdefault((padre, hijo), []).append(nombre[:2])
    filas, sin_dibujo = [], 0
    for hijo in orden:
        t = tablas[hijo]
        for fk_cols, padre, _ in t['fk']:
            cols_txt = ', '.join(c for c in fk_cols if c != 'ID_EMPRESA') or ', '.join(fk_cols)
            opcional = any(c not in t['notnull'] for c in fk_cols)
            claves = [t['pk']] + t['uk']
            uno = any(k and set(k) <= set(fk_cols) for k in claves)
            card = ('1:1' if uno else '1:N') + (' (opcional)' if opcional else '')
            donde = dibujada_en.get((padre, hijo))
            if donde:
                donde_txt = ', '.join(sorted(set(donde)))
            else:
                donde_txt = 'columna FK (no se dibuja: EMPRESA/USUARIO)'
                sin_dibujo += 1
            filas.append((padre, hijo, cols_txt, card, donde_txt))
    md = ['# Relaciones del DER (generado por generar_puml.py)', '',
          'Cada fila es una clave foránea del esquema. La columna final indica en qué diagramas de grupo se dibuja',
          'la relación (siempre en el grupo del hijo y en el del padre). Las relaciones hacia EMPRESA y USUARIO',
          'no se dibujan: figuran como columnas FK en cada tabla.', '',
          '## Tablas por grupo', '', '| Grupo | Tablas |', '|---|---|']
    for nombre, titulo, miembros in GRUPOS:
        md.append('| %s %s | %s |' % (nombre[:2], titulo, ', '.join(m.upper() for m in miembros)))
    md += ['', '## Relaciones (%d claves foráneas)' % len(filas), '',
           '| Padre | Hijo | Columnas | Cardinalidad | Aparece en los diagramas |', '|---|---|---|---|---|']
    for f in sorted(filas):
        md.append('| %s | %s | %s | %s | %s |' % f)
    return '\n'.join(md) + '\n', filas, sin_dibujo


def main():
    base = os.path.dirname(os.path.abspath(__file__))
    ruta_sql = sys.argv[1] if len(sys.argv) > 1 else os.path.join(base, '01_esquema.sql')
    carpeta = sys.argv[2] if len(sys.argv) > 2 else os.path.join(base, 'der')
    os.makedirs(carpeta, exist_ok=True)

    tablas, orden = leer_ddl(ruta_sql)
    en_grupos = [m.upper() for _, _, ms in GRUPOS for m in ms]
    faltan = [t for t in orden if t not in en_grupos]
    sobran = [t for t in en_grupos if t not in tablas]
    if faltan or sobran:
        sys.exit('Tablas sin grupo: %s / grupos con tablas inexistentes: %s' % (faltan, sobran))

    rels = relaciones(tablas)
    archivos = {}
    archivos['der_00_general.puml'] = diagrama_general(tablas, rels)
    mapa, cuenta = diagrama_mapa(tablas, rels)
    archivos['der_00_mapa_de_grupos.puml'] = mapa
    for nombre, titulo, miembros in GRUPOS:
        archivos['der_%s.puml' % nombre] = diagrama_grupo(nombre, titulo, miembros, tablas, rels)
    md, filas, sin_dibujo = matriz_relaciones(tablas, orden, rels)

    # Comprobaciones de coherencia: toda relacion entre tablas que no son EMPRESA/USUARIO se dibuja
    # en el grupo del hijo y en el del padre.
    grupo_de = grupo_de_tablas()
    fallas = []
    for padre, hijo, *_ in rels:
        if padre in HUBS:
            continue
        for extremo in (padre, hijo):
            nombre = grupo_de[extremo]
            mu = [m.upper() for g, _, ms in GRUPOS if g == nombre for m in ms]
            if (padre, hijo) not in {(r[0], r[1]) for r in relaciones_del_grupo(mu, rels)}:
                fallas.append((padre, hijo, nombre))
    if fallas:
        sys.exit('Relaciones que no se dibujan donde deberian: %s' % fallas)

    # Se borran los diagramas de ejecuciones anteriores que ya no corresponden
    for f in os.listdir(carpeta):
        if f.startswith('der_') and f.endswith(('.puml', '.png')) and (f[:-4] + '.puml') not in archivos:
            os.remove(os.path.join(carpeta, f))
            print('borrado (version anterior)', f)

    for nombre, contenido in archivos.items():
        with open(os.path.join(carpeta, nombre), 'w', encoding='utf-8') as f:
            f.write(contenido)
        print('escrito', os.path.join(carpeta, nombre))
    with open(os.path.join(carpeta, 'RELACIONES.md'), 'w', encoding='utf-8') as f:
        f.write(md)
    print('escrito', os.path.join(carpeta, 'RELACIONES.md'))
    print('%d tablas, %d grupos, %d relaciones entre tablas, %d claves foraneas (%d hacia EMPRESA/USUARIO)'
          % (len(tablas), len(GRUPOS), len(rels), len(filas), sin_dibujo))
    print('Coherencia: toda relacion entre tablas ajenas a EMPRESA/USUARIO se dibuja en el grupo del hijo y en el del padre.')


if __name__ == '__main__':
    main()
