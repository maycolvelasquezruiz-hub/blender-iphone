#!/bin/bash
# Un iPhone simulado recién salido de la caja, con las fotos de muestra. Deja cuál es en /tmp/u2.
[ -f /tmp/u2 ] && exit 0
xcrun simctl shutdown "$U" 2>/dev/null
T=$(xcrun simctl list devices -j | python3 -c "
import json,sys
d=json.load(sys.stdin)['devices']
for r,l in d.items():
    for x in l:
        if x['udid']=='$U': print(x['deviceTypeIdentifier'], r)")
N=$(xcrun simctl create limpio $T) || exit 1
P=~/Library/Developer/CoreSimulator/Devices/$N/data/Library/Preferences; mkdir -p "$P"
defaults write "$P/.GlobalPreferences.plist" AppleLanguages -array es-PE; defaults write "$P/.GlobalPreferences.plist" AppleLocale es_PE
date +%T; perl -e 'alarm shift; exec @ARGV' 900 xcrun simctl bootstatus "$N" -b | tail -1; date +%T
xcrun simctl ui "$N" appearance dark
xcrun simctl status_bar "$N" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularMode active --cellularBars 4 --wifiBars 3
xcrun simctl addmedia "$N" Pruebas/medios/*.jpg Pruebas/medios/*.mov && echo "$N" > /tmp/u2
echo "iPhone nuevo: $N"; sleep 200
