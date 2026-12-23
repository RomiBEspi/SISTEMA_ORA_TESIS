import json
import sys

import serial

from ords_cliente import enviar_lectura
from paquete import PaqueteInvalido, descifrar, leer_cabecera

PUERTO = sys.argv[1] if len(sys.argv) > 1 else "/dev/ttyUSB0"

with open("nodos.json") as f:
    NODOS = {int(k): v for k, v in json.load(f).items()}
for nodo in NODOS.values():
    nodo["clave_bytes"] = bytes.fromhex(nodo["clave"])

ultimo_contador = {}

with serial.Serial(PUERTO, 115200, timeout=1) as ser:
    print(f"Escuchando el gateway en {PUERTO} (Ctrl+C para salir)")
    while True:
        crudo = ser.readline()
        if not crudo:
            continue
        linea = crudo.decode("utf-8", errors="replace").strip()

        if linea.startswith("#"):
            print("[gateway]", linea[1:].strip())
            continue
        if not linea.startswith("{"):
            continue

        try:
            d = json.loads(linea)
            raw = bytes.fromhex(d["hex"])
        except (json.JSONDecodeError, KeyError, ValueError):
            print("[descartada] linea invalida:", linea)
            continue

        try:
            id_lora, contador = leer_cabecera(raw)
            nodo = NODOS.get(id_lora)
            if nodo is None:
                print(f"[descartado] nodo desconocido id_lora={id_lora}")
                continue
            lectura = descifrar(raw, nodo["clave_bytes"])
        except PaqueteInvalido as e:
            print(f"[descartado] {e}")
            continue

        if contador <= ultimo_contador.get(id_lora, 0):
            print(f"[descartado] contador repetido {contador}")
            continue
        ultimo_contador[id_lora] = contador

        resultado, detalle = enviar_lectura(
            nodo["codigo_nodo"], contador, lectura["litros_acumulados"],
            estado_valvula=lectura["estado_valvula"],
            rssi_dbm=d["rssi"], snr_db=d["snr"],
            bateria_mv=lectura["bateria_mv"],
            version_firmware=lectura["version_firmware"])

        print(f"{nodo['codigo_nodo']} cnt={contador} litros={lectura['litros_acumulados']} "
              f"-> {resultado} {'' if resultado == 'ok' else detalle}")
