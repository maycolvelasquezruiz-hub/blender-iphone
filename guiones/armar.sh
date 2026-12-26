#!/bin/bash
# Deja la app oficial lista en dos versiones: sal/CSMoE.ipa (iPhone) y /tmp/sim/CSMoE.app (iPhone simulado)
set -euo pipefail
cd "$(dirname "$0")/.."; mkdir -p sal /tmp/sim; A=/tmp/moe/Payload/CSMoE.app
export PYTHONDONTWRITEBYTECODE=1
if [ -f guiones/textos_juego.py ]; then pip3 install --break-system-packages --quiet fonttools; python3 guiones/textos_juego.py /tmp/CSMoE-Full $A/espanol; fi
cp -cR $A /tmp/sim/CSMoE.app
for s in "iphoneos arm64-apple-ios14.0 $A" "iphonesimulator arm64-apple-ios14.0-simulator /tmp/sim/CSMoE.app"; do set -- $s
  xcrun -sdk $1 clang -target $2 -dynamiclib -fobjc-arc -Os -Wall -Wno-deprecated-declarations -framework UIKit -framework Foundation -lz \
    -install_name @executable_path/Frameworks/libespanol.dylib app/espanol.m app/datos.m app/sacar.c -o /tmp/libespanol-$1.dylib
  python3 guiones/preparar.py $3 /tmp/libespanol-$1.dylib $1
done
codesign -f -s - /tmp/sim/CSMoE.app/Frameworks/libespanol.dylib; codesign -f -s - /tmp/sim/CSMoE.app
# «espanol» sale de los datos del juego: no se publica, se agrega al entregar
(cd /tmp/moe && rm -f /tmp/CSMoE.ipa && zip -qry -9 /tmp/CSMoE.ipa Payload -x '*/espanol/*'); mv /tmp/CSMoE.ipa sal/; ls -la sal
