#!/bin/bash
# Abre la app oficial de CSMoE en un iPhone simulado y saca fotos.
set -uo pipefail
cd "$(dirname "$0")/.."; mkdir -p sal; A=/tmp/moe/Payload/CSMoE.app; ID=com.moemod.citrus3
# el archivo es para iPhone de verdad: se cambia la marca para que lo acepte el simulado (el código es el mismo)
xcrun vtool -arch arm64 -set-build-version iossim 14.0 16.2 -replace -output /tmp/CSMoE $A/CSMoE && mv /tmp/CSMoE $A/CSMoE && chmod +x $A/CSMoE
xcrun vtool -show-build $A/CSMoE
plutil -replace CFBundleSupportedPlatforms -json '["iPhoneSimulator"]' $A/Info.plist
rm -rf $A/_CodeSignature $A/embedded.mobileprovision
time codesign -f -s - $A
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
time xcrun simctl install "$U" $A || exit 1
D=$(xcrun simctl get_app_container "$U" $ID data)
abrir() { # nombre, segundos entre fotos...
  n=$1; shift
  xcrun simctl launch --console-pty --terminate-running-process "$U" $ID > "sal/$n.txt" 2>&1 & P=$!
  t=0; for s in "$@"; do sleep $((s - t)); t=$s; xcrun simctl io "$U" screenshot "sal/$n-$s.png" 2>/dev/null; echo "$n $s s: abierta $(xcrun simctl spawn "$U" launchctl list 2>/dev/null | grep -c $ID)"; done
  xcrun simctl terminate "$U" $ID; wait $P 2>/dev/null; tail -c 3000 "sal/$n.txt"
}
abrir menu 5 15 30 45 60
mkdir -p "$D/Documents/csmoe/userconfig.d"
for j in "zombis zb3 zm_dust" "escenario zbs zs_lostcity"; do set -- $j
  echo "maxplayers 12; deathmatch 1; mp_gamemode $2; bot_quota 8; map $3" > "$D/Documents/csmoe/userconfig.d/auto.cfg"
  abrir $1 20 40 70 100
done
cp ~/Library/Logs/DiagnosticReports/CSMoE*.ips sal/ 2>/dev/null
(cd "$D/Documents" && find . -type f -size -4000k | head -200 | tee /dev/stderr | grep -E "\.(log|txt|cfg)$" | tar cf - -T -) 2>/tmp/lista.txt | tar xf - -C sal; cp /tmp/lista.txt sal/documentos.txt
ls sal; xcrun simctl shutdown "$U"
