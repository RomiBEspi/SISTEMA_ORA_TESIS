import os
import time
from datetime import datetime, timezone

import requests
from dotenv import load_dotenv

load_dotenv()
HOST = os.environ["ORDS_HOST"].rstrip("/")
CLIENT_ID = os.environ["ORDS_CLIENT_ID"]
CLIENT_SECRET = os.environ["ORDS_CLIENT_SECRET"]
ID_EMPRESA = int(os.environ.get("ID_EMPRESA", "1"))
BASE = f"{HOST}/ords/aguatera"
TIMEOUT = 15

_token = {"valor": None, "vence": 0.0}


def _pedir_token():
    r = requests.post(f"{BASE}/oauth/token", auth=(CLIENT_ID, CLIENT_SECRET),
                      data={"grant_type": "client_credentials"}, timeout=TIMEOUT)
    r.raise_for_status()
    j = r.json()
    _token["valor"] = j["access_token"]
    _token["vence"] = time.time() + int(j.get("expires_in", 3600)) - 60


def _token_vigente():
    if _token["valor"] is None or time.time() >= _token["vence"]:
        _pedir_token()
    return _token["valor"]


def enviar_lectura(codigo_nodo, contador, litros_acumulados, estado_valvula=None,
                   rssi_dbm=None, snr_db=None, bateria_mv=None, version_firmware=None,
                   fecha_medicion=None):
    """Devuelve (resultado, detalle).
    resultado: 'ok' (200), 'descartada' (422, no reintentar),
               'error_formato' (400, es un bug nuestro),
               'reintentar' (sin red, 5xx o falla de autenticacion)."""
    cuerpo = {
        "id_empresa": ID_EMPRESA,
        "codigo_nodo": codigo_nodo,
        "contador": contador,
        "litros_acumulados": litros_acumulados,
        "fecha_medicion": fecha_medicion or datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    }
    opcionales = {
        "estado_valvula": estado_valvula,
        "rssi_dbm": None if rssi_dbm is None else int(round(rssi_dbm)),
        "snr_db": snr_db,
        "bateria_mv": bateria_mv,
        "version_firmware": version_firmware,
    }
    cuerpo.update({k: v for k, v in opcionales.items() if v is not None})

    r = None
    for intento in (1, 2):
        try:
            r = requests.post(f"{BASE}/v1/lecturas", json=cuerpo, timeout=TIMEOUT,
                              headers={"Authorization": f"Bearer {_token_vigente()}"})
        except requests.RequestException as e:
            return "reintentar", f"sin conexion o token: {e}"
        if r.status_code == 401 and intento == 1:
            _token["valor"] = None  # token vencido o revocado: pedir otro y repetir
            continue
        break

    if r.status_code == 200:
        return "ok", r.text
    if r.status_code == 422:
        return "descartada", r.text
    if r.status_code == 400:
        return "error_formato", r.text
    return "reintentar", f"HTTP {r.status_code}: {r.text[:200]}"
