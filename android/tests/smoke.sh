#!/usr/bin/env bash
set -eu
mkdir -p capturas
trap 'adb logcat -d -b crash | tail -100' ERR
adb install android/build/VelaGod.apk
adb shell am start -W app.velagod/.Main
sleep 2
adb exec-out screencap -p > capturas/intro.png
adb shell uiautomator dump /sdcard/view.xml
adb exec-out cat /sdcard/view.xml | grep -qi 'aviso legal'
adb shell am force-stop app.velagod
adb shell run-as app.velagod mkdir -p shared_prefs
adb shell run-as app.velagod sh -c "'cat > shared_prefs/vela.xml'" < /tmp/vela.xml
for theme in no yes; do
  adb shell cmd uimode night "$theme"
  adb shell am start -W app.velagod/.Main
  sleep 2
  for i in 0 1 2 3 4; do
    adb shell uiautomator dump /sdcard/view.xml
    adb exec-out cat /sdcard/view.xml > /tmp/view.xml
    read -r x y < <(python3 android/tests/center.py "$i")
    adb shell input tap "$x" "$y"
    sleep 1
    adb exec-out screencap -p > "capturas/$theme-$i.png"
    adb shell uiautomator dump /sdcard/view.xml
    adb exec-out cat /sdcard/view.xml > /tmp/view.xml
    python3 android/tests/center.py "$i" check
  done
done
