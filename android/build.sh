#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
sdk="${ANDROID_HOME:-}"
jar="${ANDROID_JAR:-$sdk/platforms/android-35/android.jar}"
tools="${BUILD_TOOLS:-$sdk/build-tools/35.0.0}"
export PATH="$tools:$PATH"
mkdir -p build
work=$(mktemp -d "$PWD/build/run.XXXXXXXX")
mkdir -p "$work"/{classes,gen}
aapt2 compile --dir res -o "$work/res.zip"
aapt2 link -I "$jar" --manifest AndroidManifest.xml --java "$work/gen" -o "$work/app.apk" "$work/res.zip"
javac -encoding UTF-8 -source 8 -target 8 -bootclasspath "$jar" -classpath "$tools/core-lambda-stubs.jar" -d "$work/classes" src/*.java "$work/gen/app/velagod/R.java"
jar cf "$work/classes.jar" -C "$work/classes" .
d8 --release --min-api 26 --lib "$jar" --output "$work" "$work/classes.jar"
(cd "$work" && zip -q app.apk classes.dex)
zipalign -f -p 4 "$work/app.apk" "$work/aligned.apk"
: "${VELA_KEYSTORE:?Indica la ruta de la clave de firma}"
apksigner sign --ks "$VELA_KEYSTORE" --ks-pass env:VELA_PASSWORD --out build/VelaGod.apk "$work/aligned.apk"
apksigner verify --verbose --print-certs build/VelaGod.apk
aapt dump badging build/VelaGod.apk | head -n 6 || true
