"""Renombra los adjuntos exportados por `xcresulttool export attachments` con el nombre que les dio la prueba.

Uso: python3 adjuntos.py <carpeta exportada> <carpeta de destino>
"""
import json
import os
import shutil
import sys

src, dst = sys.argv[1], sys.argv[2]
os.makedirs(dst, exist_ok=True)
with open(os.path.join(src, "manifest.json")) as f:
    manifest = json.load(f)

count = 0
for test in manifest:
    for a in test.get("attachments", []):
        name = a.get("suggestedHumanReadableName") or a["exportedFileName"]
        base = name.split("_0_")[0]
        if not base.endswith(".png"):
            base = os.path.splitext(base)[0] + ".png"
        shutil.copy(os.path.join(src, a["exportedFileName"]), os.path.join(dst, base))
        count += 1
print(f"{count} adjuntos")
