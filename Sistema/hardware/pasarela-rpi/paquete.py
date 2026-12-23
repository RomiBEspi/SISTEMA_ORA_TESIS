import struct

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

VERSION = 1
LARGO_CABECERA = 7
LARGO_DATOS = 8
LARGO_TAG = 16
LARGO_TOTAL = LARGO_CABECERA + LARGO_DATOS + LARGO_TAG  # 31 bytes

ESTADOS_VALVULA = {0: "DESCONOCIDA", 1: "ABIERTA", 2: "CERRADA"}


class PaqueteInvalido(Exception):
    pass


def _nonce(cabecera: bytes) -> bytes:
    # id_lora (2) + contador (4) + 6 ceros = 12 bytes; no se transmite
    return cabecera[1:7] + bytes(6)


def cifrar(clave: bytes, id_lora: int, contador: int, ml_acumulados: int,
           estado_valvula: int, bateria_mv: int, version_fw: int) -> bytes:
    cabecera = struct.pack("<BHI", VERSION, id_lora, contador)
    datos = struct.pack("<IBHB", ml_acumulados, estado_valvula, bateria_mv, version_fw)
    return cabecera + AESGCM(clave).encrypt(_nonce(cabecera), datos, cabecera)


def leer_cabecera(raw: bytes) -> tuple[int, int]:
    """Devuelve (id_lora, contador) sin descifrar, para elegir la clave."""
    if len(raw) != LARGO_TOTAL:
        raise PaqueteInvalido(f"largo {len(raw)}, se esperaban {LARGO_TOTAL}")
    version, id_lora, contador = struct.unpack("<BHI", raw[:LARGO_CABECERA])
    if version != VERSION:
        raise PaqueteInvalido(f"version {version} no soportada")
    return id_lora, contador


def descifrar(raw: bytes, clave: bytes) -> dict:
    leer_cabecera(raw)
    cabecera = raw[:LARGO_CABECERA]
    try:
        datos = AESGCM(clave).decrypt(_nonce(cabecera), raw[LARGO_CABECERA:], cabecera)
    except InvalidTag:
        raise PaqueteInvalido("firma o cifrado invalido")
    ml, valvula, bateria, fw = struct.unpack("<IBHB", datos)
    _, id_lora, contador = struct.unpack("<BHI", cabecera)
    return {
        "id_lora": id_lora,
        "contador": contador,
        "litros_acumulados": round(ml / 1000, 3),
        "estado_valvula": ESTADOS_VALVULA.get(valvula, "DESCONOCIDA"),
        "bateria_mv": bateria,
        "version_firmware": f"{fw >> 4}.{fw & 0x0F}",
    }


if __name__ == "__main__":
    clave = bytes(range(16))  # clave SOLO de prueba: 000102...0f
    raw = cifrar(clave, id_lora=1, contador=1, ml_acumulados=12345,
                 estado_valvula=1, bateria_mv=3700, version_fw=0x10)
    print("largo:", len(raw), "bytes")
    print("vector de prueba:", raw.hex())

    d = descifrar(raw, clave)
    assert d["litros_acumulados"] == 12.345 and d["bateria_mv"] == 3700
    assert d["estado_valvula"] == "ABIERTA" and d["version_firmware"] == "1.0"
    print("ida y vuelta: OK", d)

    alterado = bytearray(raw)
    alterado[10] ^= 0x01
    try:
        descifrar(bytes(alterado), clave)
        print("ERROR: acepto un paquete alterado")
    except PaqueteInvalido as e:
        print("paquete alterado rechazado: OK (", e, ")")
