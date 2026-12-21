"""Crea la caché de datos que leen las capturas (sin red) a partir de los datos fijos de las pruebas.

Uso: python3 cache_capturas.py <yahoo-dxy.json> <yahoo-btc.json> <salida.json>
Las fechas van en segundos desde el 1 de enero de 2001, como las codifica JSONEncoder.
"""
import json
import sys
from datetime import datetime, timezone

REF = 978307200  # 2001-01-01 en tiempo Unix


def points(path):
    with open(path) as f:
        r = json.load(f)["chart"]["result"][0]
    closes = r["indicators"]["quote"][0]["close"]
    return [{"date": t - REF, "close": c} for t, c in zip(r["timestamp"], closes) if c]


# Descargado hace dos horas, para que la app no muestre una fecha futura.
fetched = datetime.now(timezone.utc).timestamp() - 2 * 3600 - REF
payload = {"dxy": points(sys.argv[1]), "btc": points(sys.argv[2]), "fetchedAt": fetched}
with open(sys.argv[3], "w") as f:
    json.dump(payload, f)
print(f"DXY {len(payload['dxy'])} semanas, BTC {len(payload['btc'])} semanas")
