#!/bin/bash
# recorrer.sh <nombre> <prueba> [prueba…]: corre esas pruebas en el iPhone simulado y junta fotos, video y registro en sal/<nombre>
set -u
N="$1"; shift
S="sal/$N"; mkdir -p "$S"
SOLO=(); for t in "$@"; do SOLO+=("-only-testing:PruebasBajador/Pruebas/$t"); done
[ -n "${COPIAR:-}" ] && printf '%s' "$COPIAR" | xcrun simctl pbcopy "$U"
xcrun simctl io "$U" recordVideo --codec=h264 --force "$S/pantalla.mov" > /tmp/grab.txt 2>&1 & G=$!
xcrun simctl spawn "$U" log stream --level info --predicate 'process == "Bajador" AND (eventMessage CONTAINS "motor" OR eventMessage CONTAINS "vista previa" OR eventMessage CONTAINS "PRUEBA")' > "$S/registro.txt" 2>&1 & L=$!
xcodebuild -project Bajador.xcodeproj -scheme Bajador -configuration Debug -destination "platform=iOS Simulator,id=$U" -derivedDataPath build/sim \
  -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 900 "${SOLO[@]}" \
  -resultBundlePath "/tmp/$N.xcresult" ARCHS="$ARQ" CODE_SIGN_IDENTITY=- test-without-building > "$S/recorrido.log" 2>&1 || MAL=1
kill -INT $G; kill $L; sleep 5
grep -E "PRUEBA|error:|passed|failed|crash" "$S/recorrido.log" | head -120
mkdir -p "$S/fotos"; xcrun xcresulttool export attachments --path "/tmp/$N.xcresult" --output-path "$S/fotos" > /dev/null 2>&1
cp ~/Library/Logs/DiagnosticReports/Bajador*.ips "$S/" 2>/dev/null
D=$(xcrun simctl get_app_container "$U" com.jairo.bajador data 2>/dev/null) && (cd "$D" && find Documents "Library/Application Support" -type f | grep -v -i webkit | head -80 | while read -r f; do ls -l "$f"; done) > "$S/archivos.txt" 2>&1
[ -z "${MAL:-}" ]
