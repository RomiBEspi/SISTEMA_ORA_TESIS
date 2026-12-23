import json
import sys
import time
from datetime import datetime, timezone

import serial

import cola
from ords_cliente import enviar_lectura
from paquete import PaqueteInvalido, descifrar, leer_cabecera

PUERTO = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"
REINTENTO_S = 30


def ahora_utc():
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def vaciar_cola(con):
    """Envia en orden las lecturas pendientes; se detiene en el primer fallo de red."""
    for fila in cola.siguientes(con, 50):
        resultado, detalle = enviar_lectura(
            fila["codigo_nodo"], fila["contador"], fila["litros"],
            estado_valvula=fila["estado_valvula"], rssi_dbm=fila["rssi"],
            snr_db=fila["snr"], bateria_mv=fila["bateria_mv"],
            version_firmware=fila["version_fw"],
            fecha_medicion=fila["fecha_medicion"])
        if resultado == "ok":
            cola.eliminar(con, fila["id"])
            print(f"  enviada {fila['codigo_nodo']} cnt={fila['contador']}")
        elif resultado in ("descartada", "error_formato"):
            cola.rechazar(con, fila, resultado, detalle)
            print(f"  [{resultado}] {fila['codigo_nodo']} cnt={fila['contador']}: {detalle}")
        else:
            cola.sumar_intento(con, fila["id"])
            print(f"  [reintentar] {detalle}")
            return


with open("nodos.json") as f:
    NODOS = {int(k): v for k, v in json.load(f).items()}
for nodo in NODOS.values():
    nodo["clave_bytes"] = bytes.fromhex(nodo["clave"])

con = cola.conectar()
ultimo_intento = 0.0

with serial.Serial(PUERTO, 115200, timeout=1) as ser:
    print(f"Pasarela escuchando en {PUERTO} (Ctrl+C para salir)")
    if cola.contar(con):
        print(f"{cola.contar(con)} lecturas pendientes de envio")

    while True:
        intentar = False
        crudo = ser.readline()

        if crudo:
            linea = crudo.decode("utf-8", errors="replace").strip()
            if linea.startswith("#"):
                print("[gateway]", linea[1:].strip())
            elif linea.startswith("{"):
                try:
                    d = json.loads(linea)
                    raw = bytes.fromhex(d["hex"])
                    id_lora, contador = leer_cabecera(raw)
                    nodo = NODOS.get(id_lora)
                    if nodo is None:
                        raise PaqueteInvalido(f"nodo desconocido id_lora={id_lora}")
                    lectura = descifrar(raw, nodo["clave_bytes"])
                except (json.JSONDecodeError, KeyError, ValueError):
                    print("[descartada] linea invalida:", linea)
                except PaqueteInvalido as e:
                    print(f"[descartado] {e}")
                else:
                    if contador <= cola.ultimo_contador(con, id_lora):
                        print(f"[descartado] contador repetido {contador}")
                    else:
                        vacia_antes = cola.contar(con) == 0
                        cola.aceptar(con, id_lora, nodo["codigo_nodo"], contador,
                                     lectura, ahora_utc(), d["rssi"], d["snr"])
                        print(f"{nodo['codigo_nodo']} cnt={contador} "
                              f"litros={lectura['litros_acumulados']} "
                              f"(pendientes: {cola.contar(con)})")
                        intentar = vacia_antes

        if intentar or (cola.contar(con) and time.time() - ultimo_intento >= REINTENTO_S):
            ultimo_intento = time.time()
            vaciar_cola(con)
