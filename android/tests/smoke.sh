#!/usr/bin/env bash
set -eu
mkdir -p capturas
trap 'adb logcat -d -b crash | tail -100' ERR
# El lanzador puede mostrar un diálogo de espera en el arranque en frío.
# Solo se descarta el de Quickstep. Los fallos de VelaGod deben fallar la prueba.
snapshot() {
  for attempt in 1 2 3; do
    adb shell uiautomator dump /sdcard/view.xml
    adb exec-out cat /sdcard/view.xml > /tmp/view.xml
    if ! grep -q 'Quickstep' /tmp/view.xml; then return 0; fi
    python3 - <<'PYTHON' | xargs adb shell input tap
import re
import xml.etree.ElementTree as ET
nodes = ET.parse("/tmp/view.xml").iter("node")
wait = next(n for n in nodes if n.get("text") == "Wait")
x, y, a, b = map(int, re.findall(r"\d+", wait.get("bounds")))
print((x+a)//2, (y+b)//2)
PYTHON
    sleep 4
  done
  return 1
}
sleep 12
adb install --no-incremental android/build/VelaGod.apk
adb shell am start -W app.velagod/.Main
sleep 2
snapshot
adb exec-out screencap -p > capturas/intro.png
grep -qi 'aviso legal' /tmp/view.xml
adb shell am force-stop app.velagod
adb shell run-as app.velagod mkdir -p shared_prefs
adb shell run-as app.velagod sh -c "'cat > shared_prefs/vela.xml'" < /tmp/vela.xml
for theme in no yes; do
  adb shell cmd uimode night "$theme"
  adb shell am start -W app.velagod/.Main
  sleep 2
  for i in 0 1 2 3 4; do
    snapshot
    read -r x y < <(python3 android/tests/center.py "$i")
    adb shell input tap "$x" "$y"
    sleep 1
    adb exec-out screencap -p > "capturas/$theme-$i.png"
    snapshot
    python3 android/tests/center.py "$i" check
  done
done
