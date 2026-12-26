#!/bin/bash
# Prueba la app en un iPhone simulado: la instala, le pone los datos de mentira y la maneja con toques.
# uso: pruebas/simulador.sh   (necesita sal/Launcher.app; deja fotos y registros en sal/prueba)
set -uo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); cd "$R"; S=sal/prueba; mkdir -p "$S/fotos"
U=$(python3 - <<'PY'
import json, subprocess, sys
r = [x for x in json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'runtimes', '-j']))['runtimes'] if x['isAvailable'] and x['platform'] == 'iOS']
r.sort(key=lambda x: [int(n) for n in x['version'].split('.')], reverse=True)
print('sistemas:', [x['version'] for x in r], file=sys.stderr)
for aparato in ('iPhone 13 Pro Max', 'iPhone 14 Plus', 'iPhone 12 Pro Max', 'iPhone 17 Pro Max', 'iPhone 17'):
    for x in r:
        p = subprocess.run(['xcrun', 'simctl', 'create', 'prueba', aparato, x['identifier']], capture_output=True, text=True)
        if p.returncode == 0:
            print(aparato, x['version'], file=sys.stderr); print(p.stdout.strip()); sys.exit()
PY
)
[ -n "$U" ] || { echo "no hay iPhone simulado"; exit 1; }
xcrun simctl bootstatus "$U" -b | tail -2
# primero se arman las pruebas y recién después se abre la app
(cd pruebas && /tmp/xcodegen/bin/xcodegen generate --quiet)
xcodebuild -project pruebas/Pruebas.xcodeproj -scheme Pruebas -destination "platform=iOS Simulator,id=$U" -derivedDataPath obra/dd-pruebas \
  CODE_SIGN_IDENTITY=- build-for-testing > "$S/compilar.log" 2>&1 || { grep -E "error:" "$S/compilar.log" | head; exit 1; }
xcrun simctl install "$U" sal/Launcher.app || exit 1
D=$(xcrun simctl get_app_container "$U" su.xash.engine data)
python3 pruebas/datos_prueba.py obra/juego obra/motor obra/cs16
mkdir -p "$D/Documents"; cp -R obra/juego/* "$D/Documents/"; ls "$D/Documents"
xcrun simctl spawn "$U" log stream --level info --predicate 'process == "Launcher"' > "$S/registro.txt" 2>&1 & L=$!
xcodebuild -project pruebas/Pruebas.xcodeproj -scheme Pruebas -destination "platform=iOS Simulator,id=$U" -derivedDataPath obra/dd-pruebas \
  -parallel-testing-enabled NO -test-timeouts-enabled YES -maximum-test-execution-time-allowance 900 \
  -resultBundlePath /tmp/prueba.xcresult CODE_SIGN_IDENTITY=- test-without-building > "$S/recorrido.log" 2>&1; F=$?
kill $L 2>/dev/null
grep -E "PRUEBA|error:|passed|failed|[Cc]rash" "$S/recorrido.log" | cut -c1-400 | head -150
xcrun xcresulttool export attachments --path /tmp/prueba.xcresult --output-path "$S/fotos" > /dev/null 2>&1
cp ~/Library/Logs/DiagnosticReports/Launcher*.ips "$S/" 2>/dev/null
(cd "$D/Documents" && find . -maxdepth 2 -type f -size -3000k \( -name '*.log' -o -name '*.txt' -o -name '*.cfg' \) | tar cf - -T -) 2>/dev/null | tar xf - -C "$S" 2>/dev/null
ls "$S"; xcrun simctl shutdown "$U"; exit $F
