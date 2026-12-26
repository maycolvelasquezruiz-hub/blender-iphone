#!/bin/bash
# Muestra lo que lleva dentro el archivo para instalar.
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); T=$(mktemp -d); unzip -q "$R/sal/Xash3D-CS16Client.ipa" -d "$T"; A="$T/Payload/Launcher.app"
/usr/libexec/PlistBuddy -c Print "$A/Info.plist"
echo "--- archivos"; (cd "$A" && find . -type f -exec ls -l {} \; | awk '{print $5, $9}' | sort -k2)
echo "--- piezas de programa"
find "$A" -type f | while read -r f; do
  if file -b "$f" | grep -q Mach-O; then
    printf '%s | %s | %s\n' "${f#"$A"/}" "$(lipo -archs "$f")" "$(vtool -show-build "$f" 2>/dev/null | awk '/platform|minos|sdk/{printf "%s ", $2}')"
    otool -L "$f" | tail -n +2 | awk '{print "     " $1}'
  fi
done
echo "--- sobrantes que siboot no acepta"; find "$A" \( -name '*.o' -o -name '*.a' \) | sed "s#$A/##"
shasum -a 256 "$R/sal/Xash3D-CS16Client.ipa"; ls -l "$R/sal/Xash3D-CS16Client.ipa"
