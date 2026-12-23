import sqlite3
from pathlib import Path

RUTA = Path(__file__).with_name("cola.db")

ESQUEMA = """
CREATE TABLE IF NOT EXISTS pendientes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    codigo_nodo TEXT NOT NULL,
    contador INTEGER NOT NULL,
    litros REAL NOT NULL,
    fecha_medicion TEXT NOT NULL,
    estado_valvula TEXT,
    rssi REAL,
    snr REAL,
    bateria_mv INTEGER,
    version_fw TEXT,
    intentos INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS rechazadas (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    codigo_nodo TEXT,
    contador INTEGER,
    litros REAL,
    fecha_medicion TEXT,
    resultado TEXT,
    detalle TEXT,
    fecha_rechazo TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE TABLE IF NOT EXISTS contadores (
    id_lora INTEGER PRIMARY KEY,
    ultimo INTEGER NOT NULL
);
"""


def conectar():
    con = sqlite3.connect(RUTA)
    con.row_factory = sqlite3.Row
    con.executescript(ESQUEMA)
    return con


def ultimo_contador(con, id_lora):
    fila = con.execute("SELECT ultimo FROM contadores WHERE id_lora=?", (id_lora,)).fetchone()
    return fila["ultimo"] if fila else 0


def aceptar(con, id_lora, codigo_nodo, contador, lectura, fecha_medicion, rssi, snr):
    """Guarda el contador y encola la lectura en UNA transaccion."""
    with con:
        con.execute(
            "INSERT INTO contadores (id_lora, ultimo) VALUES (?, ?) "
            "ON CONFLICT(id_lora) DO UPDATE SET ultimo=excluded.ultimo",
            (id_lora, contador))
        con.execute(
            "INSERT INTO pendientes (codigo_nodo, contador, litros, fecha_medicion, "
            "estado_valvula, rssi, snr, bateria_mv, version_fw) VALUES (?,?,?,?,?,?,?,?,?)",
            (codigo_nodo, contador, lectura["litros_acumulados"], fecha_medicion,
             lectura["estado_valvula"], rssi, snr, lectura["bateria_mv"],
             lectura["version_firmware"]))


def contar(con):
    return con.execute("SELECT COUNT(*) FROM pendientes").fetchone()[0]


def siguientes(con, limite):
    return con.execute("SELECT * FROM pendientes ORDER BY id LIMIT ?", (limite,)).fetchall()


def eliminar(con, id_):
    with con:
        con.execute("DELETE FROM pendientes WHERE id=?", (id_,))


def sumar_intento(con, id_):
    with con:
        con.execute("UPDATE pendientes SET intentos = intentos + 1 WHERE id=?", (id_,))


def rechazar(con, fila, resultado, detalle):
    with con:
        con.execute(
            "INSERT INTO rechazadas (codigo_nodo, contador, litros, fecha_medicion, "
            "resultado, detalle) VALUES (?,?,?,?,?,?)",
            (fila["codigo_nodo"], fila["contador"], fila["litros"],
             fila["fecha_medicion"], resultado, detalle))
        con.execute("DELETE FROM pendientes WHERE id=?", (fila["id"],))
