#!/bin/bash
# Abre la app en un iPhone simulado, con los datos en su carpeta como en el iPhone, y la maneja con toques.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p sal/fotos; A=/tmp/sim/CSMoE.app; ID=com.moemod.citrus3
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
xcrun simctl bootstatus "$U" -b | tail -1
(cd pruebas && /tmp/xcodegen/bin/xcodegen generate --quiet)
X="-project pruebas/Pruebas.xcodeproj -scheme Pruebas -derivedDataPath /tmp/dd CODE_SIGN_IDENTITY=-"
xcodebuild $X -destination "platform=iOS Simulator,id=$U" build-for-testing > sal/compilar.log 2>&1 || { grep -E "error:" sal/compilar.log | head; exit 1; }
xcrun simctl install "$U" $A || exit 1
D=$(xcrun simctl get_app_container "$U" $ID data); mkdir -p "$D/Documents"
# Primero sin datos: tiene que pedir las partes. Después se guardan como lo haría una persona y la app las junta sola,
# en un disco que distingue mayúsculas de minúsculas como el del iPhone
hdiutil create -quiet -size 9g -fs "Case-sensitive APFS" -type SPARSE -volname datos /tmp/datos && mkdir -p "$D/Documents/CSMoE-Full"
hdiutil attach -quiet /tmp/datos.sparseimage -mountpoint "$D/Documents/CSMoE-Full" -nobrowse
xcrun simctl launch "$U" $ID; sleep 10; xcrun simctl io "$U" screenshot sal/fotos/sin-datos.png; xcrun simctl terminate "$U" $ID
cp -c /tmp/partes/*.zip "$D/Documents/"; xcrun simctl launch "$U" $ID; T=$(date +%s)
for i in $(seq 1 120); do sleep 1; [ $i = 5 ] && xcrun simctl io "$U" screenshot sal/fotos/juntando.png; [ -f "$D/Documents/CSMoE-Full/.parte-5" ] && break; done
echo "la app juntó los datos en unos $(($(date +%s) - T)) s"; ls -a "$D/Documents" "$D/Documents/CSMoE-Full"; find "$D/Documents/CSMoE-Full" -type f | wc -l
sleep 15; xcrun simctl io "$U" screenshot sal/fotos/primera-vez.png; cp "$D/Documents/engine.log" sal/primera-motor.log; xcrun simctl terminate "$U" $ID
C="$D/Documents/csmoe/userconfig.d"; mkdir -p "$C"
prueba() { # nombre, prueba
  rm -f "$D/Documents/engine.log"
  xcodebuild $X -destination "platform=iOS Simulator,id=$U" -parallel-testing-enabled NO -only-testing:Pantalla/Pantalla/$2 -resultBundlePath /tmp/$1.xcresult test-without-building > sal/$1.log 2>&1
  grep -E "PRUEBA|error:|passed|failed" sal/$1.log | cut -c1-300; xcrun xcresulttool export attachments --path /tmp/$1.xcresult --output-path sal/fotos/$1 > /dev/null 2>&1
  tail -c 3500k "$D/Documents/engine.log" > sal/$1-motor.log 2>/dev/null
}
partida() { # modo, mapa
  cat > "$C/auto.cfg" <<FIN
alias w10 "wait;wait;wait;wait;wait;wait;wait;wait;wait;wait"
alias w100 "w10;w10;w10;w10;w10;w10;w10;w10;w10;w10"
maxplayers 12
deathmatch 1
mp_gamemode $1
bot_quota 9
bot_join_after_player 0
map $2
w100
jointeam 5
w100
joinclass 6
w100
w100
w100
w100
buy
FIN
}
prueba menu test1Menu
partida zb3 de_dust2
# el iPhone simulado dibuja sin placa de video: la partida se prueba en uno de pantalla chica, con los mismos datos
cp "$C/auto.cfg" /tmp/auto.cfg; hdiutil detach -quiet "$D/Documents/CSMoE-Full" -force; xcrun simctl shutdown "$U"
U=$(xcrun simctl create chico "iPhone SE (3rd generation)" "$(xcrun simctl list runtimes -j | python3 -c "import json,sys; print(sorted([x for x in json.load(sys.stdin)['runtimes'] if x['isAvailable'] and x['platform']=='iOS'], key=lambda x: [int(n) for n in x['version'].split('.')])[-1]['identifier'])")")
xcrun simctl bootstatus "$U" -b | tail -1; xcrun simctl install "$U" $A; D=$(xcrun simctl get_app_container "$U" $ID data); mkdir -p "$D/Documents/CSMoE-Full" "$D/Documents/csmoe/userconfig.d"
hdiutil attach -quiet /tmp/datos.sparseimage -mountpoint "$D/Documents/CSMoE-Full" -nobrowse; cp /tmp/auto.cfg "$D/Documents/csmoe/userconfig.d/"
prueba juego test2Partida
cp ~/Library/Logs/DiagnosticReports/CSMoE*.ips sal/ 2>/dev/null
ls -R sal | head -60; xcrun simctl shutdown "$U"
