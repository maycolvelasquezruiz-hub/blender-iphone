# Piezas para las órdenes del taller. Se usa con: source taller/cosas.sh
S=$PWD/sal; mkdir -p "$S/fotos"
APP=com.jairo.galeria
DD=build/sim
motor() {   # vuelve a juntar el motor de descargas solo si cambió
  local h; h=$(cat $(find Motor Pruebas/motor Guiones/python_zip.py Guiones/piezas.txt -type f | sort) | shasum | cut -c1-12)
  [ "$(cat build/python/huella 2>/dev/null)" = "$h" ] && return
  CON_PRUEBAS=1 python3 Guiones/python_zip.py build/Python.xcframework build/python > "$S/motor.log" 2>&1 || { tail -5 "$S/motor.log"; return 1; }
  echo "$h" > build/python/huella
}
compilar() {
  local t=$SECONDS
  motor || return 1
  /tmp/xcodegen/bin/xcodegen generate > "$S/xcodegen.log" 2>&1 || { cat "$S/xcodegen.log"; return 1; }
  xcodebuild -project Galeria.xcodeproj -scheme Galeria -configuration Debug -destination "platform=iOS Simulator,id=$U" -derivedDataPath $DD \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- "$@" ${COMO:-build} > "$S/compilar.log" 2>&1; local r=$?
  grep -E "error:|\*\* (TEST )?BUILD|Undefined|ld: " "$S/compilar.log" | sed "s#$PWD/##g" | sort -u | head -80
  grep -E "warning:" "$S/compilar.log" | grep -v "MotorNativo\|xcframework\|AppIntents\|Run script" | sed "s#$PWD/##g" | sort -u | head -40 > "$S/avisos.txt"
  echo "compilar: $((SECONDS - t)) s"
  return $r
}
instalar() {
  xcrun simctl install "$U" $DD/Build/Products/Debug-iphonesimulator/Galeria.app || return 1
  for p in photos photos-add; do xcrun simctl privacy "$U" grant $p $APP; done
}
mirar() { python3 -u Guiones/mirar.py "$U" "$S" "$@"; }   # mirar <segundos> <parte…>
foto() { xcrun simctl io "$U" screenshot --type=jpeg "$S/fotos/$1.jpg" > /dev/null 2>&1; }
datos() { xcrun simctl get_app_container "$U" $APP data; }
salidas() { mkdir -p "$S/salidas"; cp "$(datos)"/tmp/salidas/* "$S/salidas/" 2>/dev/null; ls -l "$S/salidas"; }
toques() {   # toques <prueba…>: recorre la app tocando la pantalla
  for t in "$@"; do
    rm -rf /tmp/r.xcresult
    perl -e 'alarm shift; exec @ARGV' 1500 xcodebuild -project Galeria.xcodeproj -scheme Galeria -configuration ${CONF:-Debug} -destination "platform=iOS Simulator,id=$U" -derivedDataPath $DD \
      -parallel-testing-enabled NO -resultBundlePath /tmp/r.xcresult -only-testing:PruebasGaleria/Pruebas/$t ARCHS=arm64 CODE_SIGN_IDENTITY=- test-without-building > "$S/$t.log" 2>&1
    grep -E "PRUEBA:|measured|Test Case.*(passed|failed)|crash" "$S/$t.log" | grep -v "^objc" | cut -c1-420
    xcrun simctl spawn "$U" log show --style compact --last 8m --predicate 'process == "Galeria" AND (eventMessage CONTAINS "editor:" OR eventMessage CONTAINS "biblioteca:" OR eventMessage CONTAINS "película:" OR eventMessage CONTAINS "canción para")' 2>/dev/null | tail -n +2 | cut -c1-600 | tail -12
    rm -rf /tmp/adj; mkdir -p /tmp/adj; xcrun xcresulttool export attachments --path /tmp/r.xcresult --output-path /tmp/adj > /dev/null 2>&1
    python3 - "$S/fotos" <<'PY'
import json, sys, subprocess, re, os
m = '/tmp/adj/manifest.json'
if os.path.exists(m):
    for t in json.load(open(m)):
        for a in t.get('attachments', []):
            n = re.sub(r'_\d+_[0-9A-F-]{36}(?=\.)', '', a.get('suggestedHumanReadableName', a['exportedFileName']))
            if n.lower().endswith(('.png', '.jpeg', '.jpg')) and not n.startswith('UI Snapshot'):
                subprocess.run(['sips', '-s', 'format', 'jpeg', '-s', 'formatOptions', '80', '/tmp/adj/' + a['exportedFileName'], '--out', f"{sys.argv[1]}/{os.path.splitext(n)[0].replace(' ', '-')}.jpg"], capture_output=True)
PY
  done
}
rapida() {   # la app como la de verdad (optimizada), pero contando lo que hace
  local t=$SECONDS
  xcodebuild -project Galeria.xcodeproj -scheme Galeria -configuration Release -destination "platform=iOS Simulator,id=$U" -derivedDataPath build/rap \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG build > "$S/rapida.log" 2>&1 || { grep -E "error:" "$S/rapida.log" | sort -u | head -20; return 1; }
  echo "rapida: $((SECONDS - t)) s"
  xcrun simctl install "$U" build/rap/Build/Products/Release-iphonesimulator/Galeria.app
  for p in photos photos-add; do xcrun simctl privacy "$U" grant $p $APP; done
}
ipa() { local t=$SECONDS; Guiones/armar.sh "$S/ipa"; local r=$?; rm -f "$S/ipa/armado.log.gz"; gzip -9 "$S/ipa/armado.log"; echo "ipa: $((SECONDS - t)) s"; return $r; }
canciones() {   # las canciones de muestra, como si las hubiera traído de Archivos
  local d; d="$(datos)/Documents/Música"; mkdir -p "$d"; cp Pruebas/sonidos/demo* "$d/"; ls "$d"
}
bonitas() {   # fotos de paisajes para las capturas
  [ -f /tmp/bonitas.ok ] && return
  mkdir -p /tmp/b; for i in 1084 1039 1003 1036 1016 1069 1043 1025 237 1018 1041 1074 1022 1011 1015; do curl -sSL -m 60 -o /tmp/b/p$i.jpg "https://picsum.photos/id/$i/4032/3024.jpg" || rm -f /tmp/b/p$i.jpg; done
  ls -l /tmp/b | awk '{print $5, $9}'; for f in $(ls -tr /tmp/b/*.jpg); do xcrun simctl addmedia "$U" "$f"; done; touch /tmp/bonitas.ok
}
verdadera() {   # verdadera <prueba…>: la app tal cual se instala (optimizada y sin nada de pruebas adentro), recorrida con toques
  local t=$SECONDS
  xcodebuild -project Galeria.xcodeproj -scheme Galeria -configuration Release -destination "platform=iOS Simulator,id=$U" -derivedDataPath build/ver \
    ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGN_IDENTITY=- ENABLE_TESTABILITY=YES build-for-testing > "$S/verdadera.log" 2>&1 || { grep -E "error:" "$S/verdadera.log" | sort -u | head -20; return 1; }
  echo "verdadera: $((SECONDS - t)) s"
  CONF=Release DD=build/ver toques "$@"
}
