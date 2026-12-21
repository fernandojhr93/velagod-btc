import re
import sys
import xml.etree.ElementTree as ET

index = int(sys.argv[1])
tab = ["¿Compro?", "¿Vendo?", "Señal", "Gráficos", "Histórico"][index]
nodes = list(ET.parse("/tmp/view.xml").iter("node"))
button = next(n for n in nodes if n.get("content-desc") == tab)
if len(sys.argv) > 2:
    assert button.get("selected") == "true", tab
    text = " ".join(n.get("text", "") for n in nodes)
    assert ["Espera, se acerca", "Mantén", "Espera, se acerca", "Semana seleccionada", "Compras"][index] in text, text
else:
    x, y, a, b = map(int, re.findall(r"\d+", button.get("bounds")))
    print((x+a)//2, (y+b)//2)
