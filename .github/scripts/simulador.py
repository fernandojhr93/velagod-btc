"""Elige un iPhone del simulador con el iOS más reciente que admite el Xcode activo y escribe su UDID.

Uso: xcrun simctl list devices available -j | python3 simulador.py <versión del SDK, p. ej. 27.2>
"""
import json
import re
import sys

PREFERIDOS = ["iPhone 17 Pro", "iPhone 18 Pro", "iPhone 17", "iPhone 16 Pro", "iPhone 16", "iPhone 15 Pro"]

sdk = tuple(int(x) for x in sys.argv[1].split("."))
devices = json.load(sys.stdin)["devices"]
runtimes = []
for key, devs in devices.items():
    m = re.search(r"iOS-(\d+)-(\d+)", key)
    if not m:
        continue
    version = (int(m.group(1)), int(m.group(2)))
    if version <= sdk[:2]:
        runtimes.append((version, devs))
runtimes.sort(key=lambda r: r[0], reverse=True)
for version, devs in runtimes:
    phones = [d for d in devs if d["name"].startswith("iPhone") and d.get("isAvailable", True)]
    if not phones:
        continue
    phones.sort(key=lambda d: PREFERIDOS.index(d["name"]) if d["name"] in PREFERIDOS else 99)
    d = phones[0]
    print(f"{d['udid']} {d['name']} (iOS {version[0]}.{version[1]})", file=sys.stderr)
    print(d["udid"])
    sys.exit(0)
sys.exit("No hay ningún iPhone disponible en el simulador")
