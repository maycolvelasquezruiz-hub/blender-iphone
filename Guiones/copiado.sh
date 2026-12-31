#!/bin/bash
# copiado.sh <carpeta>: copia un enlace fuera de la app, la abre, y luego vuelve a ella con otro enlace. Deja fotos y lo que contó la app.
S="$1"; mkdir -p "$S/fotos"
copiar() { for i in $(seq 1 12); do printf '%s' "$1" | xcrun simctl pbcopy "$U" && return; sleep 6; done; echo "no se pudo copiar"; }
foto() { for i in 1 2 3 4; do xcrun simctl io "$U" screenshot --type=jpeg "$S/fotos/$1.jpg" 2>/dev/null && return; sleep 4; done; }
hasta() { for i in $(seq 1 "$2"); do grep -aq "$1" "$S/copiado.txt" && return; sleep 1; done; echo "no salió: $1"; }
# Los simuladores con iOS 27 no pueden preguntar si se deja pegar (les falta un permiso interno): se responde que sí por adelantado,
# igual que cuando en el iPhone se elige Ajustes › Galería › Pegar desde otras apps › Permitir.
sqlite3 ~/Library/Developer/CoreSimulator/Devices/"$U"/data/Library/TCC/TCC.db \
  "INSERT OR REPLACE INTO access (service, client, client_type, auth_value, auth_reason, auth_version, flags) VALUES ('kTCCServicePasteboard', 'com.jairo.galeria', 0, 2, 4, 2, 0)" || echo "no se pudo dar el permiso"
copiar 'Mira este video https://www.tiktok.com/@patroxofficial/video/6742501081818877190 jaja'
xcrun simctl launch --console-pty --terminate-running-process "$U" com.jairo.galeria > "$S/copiado.txt" 2>&1 & L=$!
hasta "portapapeles: detect" 60; sleep 12; foto 70-copiar-y-abrir
xcrun simctl launch "$U" com.apple.mobilesafari; sleep 8
copiar 'https://www.tiktok.com/@barbrusa_social/photo/7655373207515663639'
echo "----- vuelve" >> "$S/copiado.txt"
xcrun simctl launch "$U" com.jairo.galeria; sleep 18; foto 71-copiar-y-volver
grep -aE "PRUEBA|-----" "$S/copiado.txt"
xcrun simctl terminate "$U" com.jairo.galeria; wait $L; true
