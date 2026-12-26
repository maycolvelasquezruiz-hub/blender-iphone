#!/bin/bash
# Abre la app oficial de CSMoE en un iPhone simulado, sin los datos adentro: los datos van en su carpeta, como en el iPhone.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p sal/fotos; A=/tmp/moe/Payload/CSMoE.app; ID=com.moemod.citrus3
mv $A/CSMoE-Full /tmp/datos
# el archivo es para iPhone de verdad: se cambia la marca para que lo acepte el simulado (el código es el mismo)
xcrun vtool -arch arm64 -set-build-version iossim 14.0 16.2 -replace -output /tmp/CSMoE $A/CSMoE && mv /tmp/CSMoE $A/CSMoE && chmod +x $A/CSMoE
plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' $A/Info.plist
rm -rf $A/_CodeSignature $A/embedded.mobileprovision; codesign -f -s - $A; du -sh $A /tmp/datos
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
time xcrun simctl install "$U" $A || exit 1
D=$(xcrun simctl get_app_container "$U" $ID data); mkdir -p "$D/Documents"; time cp -cR /tmp/datos/* "$D/Documents/"; ls "$D/Documents"
C="$D/Documents/csmoe/userconfig.d"; mkdir -p "$C"
prueba() { # nombre, prueba
  xcodebuild $X -destination "platform=iOS Simulator,id=$U" -parallel-testing-enabled NO -only-testing:Pantalla/Pantalla/$2 -resultBundlePath /tmp/$1.xcresult test-without-building > sal/$1.log 2>&1
  grep -E "PRUEBA|error:|passed|failed" sal/$1.log | cut -c1-300; xcrun xcresulttool export attachments --path /tmp/$1.xcresult --output-path sal/fotos/$1 > /dev/null 2>&1
  tail -c 3500k "$D/Documents/engine.log" > sal/$1-motor.log 2>/dev/null
}
prueba menu test1Menu
cat > "$C/auto.cfg" <<'FIN'
alias w10 "wait;wait;wait;wait;wait;wait;wait;wait;wait;wait"
alias w100 "w10;w10;w10;w10;w10;w10;w10;w10;w10;w10"
maxplayers 12
deathmatch 1
mp_gamemode zb3
bot_quota 9
bot_join_after_player 0
map de_dust2
w100
jointeam 5
w100
joinclass 6
FIN
prueba juego test2Partida
cp ~/Library/Logs/DiagnosticReports/CSMoE*.ips sal/ 2>/dev/null
ls -R sal | head -50; xcrun simctl shutdown "$U"
