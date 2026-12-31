#!/bin/bash
# Crea y prende el iPhone simulado: el mismo modelo que se va a usar, en español y de noche.
set -u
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
echo "U=$U" >> "${GITHUB_ENV:-/dev/null}"
P=~/Library/Developer/CoreSimulator/Devices/$U/data/Library/Preferences; mkdir -p "$P"
defaults write "$P/.GlobalPreferences.plist" AppleLanguages -array es-PE; defaults write "$P/.GlobalPreferences.plist" AppleLocale es_PE
date +%T; xcrun simctl bootstatus "$U" -b | tail -2; date +%T
xcrun simctl ui "$U" appearance dark
xcrun simctl addmedia "$U" Pruebas/medios/*.jpg Pruebas/medios/*.mov && echo "fotos puestas"
