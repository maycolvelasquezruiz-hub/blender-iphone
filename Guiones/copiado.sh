#!/bin/bash
# copiado.sh <carpeta>: copia un enlace fuera de la app, la abre, y luego vuelve a ella con otro enlace. Deja fotos y lo que contó la app.
S="$1"; mkdir -p "$S/fotos"
copiar() { for i in $(seq 1 12); do printf '%s' "$1" | xcrun simctl pbcopy "$U" && return; sleep 6; done; echo "no se pudo copiar"; }
foto() { for i in 1 2 3 4; do xcrun simctl io "$U" screenshot --type=jpeg "$S/fotos/$1.jpg" 2>/dev/null && return; sleep 4; done; }
hasta() { for i in $(seq 1 "$2"); do grep -aq "$1" "$S/copiado.txt" && return; sleep 1; done; echo "no salió: $1"; }
copiar 'Mira este video https://www.tiktok.com/@ichuyfamilia/video/7722942246592744705 jaja'
xcrun simctl launch --console-pty --terminate-running-process "$U" com.jairo.bajador > "$S/copiado.txt" 2>&1 & L=$!
hasta "portapapeles: detect" 60; sleep 12; foto 70-copiar-y-abrir
xcrun simctl launch "$U" com.apple.mobilesafari; sleep 8
copiar 'https://www.tiktok.com/@barbrusa_social/photo/7655373207515663639'
echo "----- vuelve" >> "$S/copiado.txt"
xcrun simctl launch "$U" com.jairo.bajador; sleep 18; foto 71-copiar-y-volver
grep -aE "PRUEBA|-----" "$S/copiado.txt"
xcrun simctl terminate "$U" com.jairo.bajador; wait $L; true
