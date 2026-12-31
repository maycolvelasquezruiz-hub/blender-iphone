#!/bin/bash
# Arma el archivo para instalar (sin firmar) y revisa lo que lleva dentro.
#   Guiones/armar.sh <carpeta de salida>
# Necesita antes: build/Python.xcframework, build/ffmpeg/iphoneos y xcodegen.
set -uo pipefail
S=${1:-ipa}; mkdir -p "$S"; S=$(cd "$S" && pwd)
cd "$(dirname "$0")/.."
XG=${XCODEGEN_BIN:-/tmp/xcodegen/bin/xcodegen}
rm -rf build/python build/Galeria.xcarchive; mkdir -p build/python
python3 Guiones/python_zip.py build/Python.xcframework build/python > "$S/motor.log" 2>&1 || { tail -5 "$S/motor.log"; exit 1; }
"$XG" generate > "$S/xcodegen.log" 2>&1 || { cat "$S/xcodegen.log"; exit 1; }
xcodebuild -project Galeria.xcodeproj -scheme Galeria -configuration Release -destination 'generic/platform=iOS' \
  -archivePath build/Galeria.xcarchive CODE_SIGNING_ALLOWED=NO archive > "$S/armado.log" 2>&1
MAL=$?
grep -E "error:|\*\* ARCHIVE|Undefined|ld: " "$S/armado.log" | sed "s#$PWD/##g" | sort -u | head -60
[ $MAL = 0 ] || exit 1
A=build/Galeria.xcarchive/Products/Applications/Galeria.app
python3 - "$A" "$S/Galeria.ipa" <<'PY'
import sys, zipfile
from pathlib import Path
o = Path(sys.argv[1])
with zipfile.ZipFile(sys.argv[2], 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for f in sorted(o.rglob('*')):
        if f.is_file():
            z.write(f, Path('Payload/Galeria.app') / f.relative_to(o))
PY

{
  echo "=== Datos de la app"; /usr/libexec/PlistBuddy -c Print "$A/Info.plist"
  echo "=== Archivos"; find "$A" -type f -not -path '*/Frameworks/*' -exec ls -l {} \; | awk '{print $5, $9, $10, $11}' | sed "s#$A/##"
  echo "=== Piezas (nombre, procesador, sistema)"
  for f in "$A"/Frameworks/*.framework "$A"/PlugIns/*.appex "$A"; do n=$(basename "$f"); n=${n%.*}; printf '%s %s %s\n' "$n" "$(lipo -archs "$f/$n")" "$(vtool -show-build "$f/$n" | awk '/platform/{print $2}' | sort -u | tr '\n' ' ')"; done
  echo "=== Partes del iPhone que usa"; otool -L "$A/Galeria" | tail -n +2 | awk '{print $1}' | grep -v swift
  echo "=== Direcciones web dentro del programa"; for f in "$A/Galeria" "$A/Frameworks/MotorBajador.framework/MotorBajador" "$A/PlugIns/Compartir.appex/Compartir"; do echo "-- $(basename "$f")"; strings -a "$f" | grep -oE "https?://[A-Za-z0-9./_%?=&-]+" | sort -u; done
} > "$S/revision.txt" 2>&1

# Lo que no tiene que estar.
FALLA=0
queja() { echo "OJO: $1"; FALLA=1; }
strings -a "$A/Galeria" | grep -q "PRUEBA" && queja "quedaron las pruebas dentro de la app"
[ -d "$A/Frameworks/MotorBajador.framework" ] || queja "falta el motor de descargas"
[ -f "$A/python/python.zip" ] || queja "falta Python"
otool -L "$A/Galeria" | grep -qiE "MotorBajador|Python" && queja "el motor se carga al abrir: haría más lenta la galería"
for f in "$A"/Frameworks/*.framework; do n=$(basename "$f" .framework); [ "$(lipo -archs "$f/$n")" = arm64 ] || queja "$n no es para iPhone"; done
# Claves, llaves o datos de alguien. (python.zip aparte: yt-dlp trae a la vista la llave pública de una página que lee.)
grep -rlaE --exclude=python.zip "ghp_[A-Za-z0-9]{30}|github_pat_[A-Za-z0-9_]{30}|sk-ant-[A-Za-z0-9-]{20}|AKIA[0-9A-Z]{16}|-----BEGIN [A-Z ]*PRIVATE KEY-----|xox[bp]-[0-9A-Za-z-]{20}" "$A" App Motor MotorNativo Compartir Guiones && queja "parece haber una clave"
grep -rnoE "[A-Za-z0-9._%+-]+@(gmail|hotmail|outlook|icloud|yahoo)\.[a-z.]+" App Motor/bajador MotorNativo Compartir Guiones project.yml && queja "hay un correo de alguien"
[ $FALLA = 0 ] && echo "Revisión: sin claves, sin correos, sin pruebas dentro y todo para iPhone."
ls -l "$S/Galeria.ipa"; du -sh "$A"; shasum -a 256 "$S/Galeria.ipa"
exit $FALLA
