#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
# Arma ModoActor.framework. Uso: compilar.sh <iphoneos|iphonesimulator> <carpeta donde dejarlo>
set -euo pipefail
SDK=$1; SAL=$2; AQUI=$(cd "$(dirname "$0")/.." && pwd); LIB=${LIB:-/tmp/mediapipe}
# 1. MediaPipe (Google, Apache 2.0), la misma versión siempre: se comprueba su huella.
mkdir -p "$LIB"
bajar() { [ -d "$LIB/$1" ] && return; curl -fsSL --retry 3 -o "$LIB/$1.tgz" "https://dl.google.com/cpdc/$2"; echo "$3  $LIB/$1.tgz" | shasum -a 256 -c -; mkdir "$LIB/$1"; tar xf "$LIB/$1.tgz" -C "$LIB/$1"; }
bajar MediaPipeTasksVision 20260727-225049/MediaPipeTasksVision-1.0.0.tar.gz bd386a43caa40ae957e5f42907076c885992383e642188d64ed96dad5bbdcb76
bajar MediaPipeTasksCommon 20260727-225047/MediaPipeTasksCommon-1.0.0.tar.gz 952403622f5f331ccdc65a1931f5fc6a4c798bd129579fb8accc94c16aed8369
if [ "$SDK" = iphoneos ]; then T=arm64-apple-ios16.0; C=ios-arm64; G=device; P=iPhoneOS; else T=arm64-apple-ios16.0-simulator; C=ios-arm64_x86_64-simulator; G=simulator; P=iPhoneSimulator; fi
V="$LIB/MediaPipeTasksVision/frameworks/MediaPipeTasksVision.xcframework/$C"; K="$LIB/MediaPipeTasksCommon/frameworks/MediaPipeTasksCommon.xcframework/$C"
F="$SAL/ModoActor.framework"; rm -rf "$F"; mkdir -p "$F" "$SAL/obj"
# 2. El código.
BASE=(-target "$T" -isysroot "$(xcrun --sdk "$SDK" --show-sdk-path)" -std=c++20 -fobjc-arc -O2 -g -fvisibility=hidden -fvisibility-inlines-hidden -F "$V" -F "$K" -Wall -Wno-unused-variable -Wno-deprecated-declarations -Wno-nullability-completeness -Wno-unguarded-availability-new)
pids=(); for f in "$AQUI"/nativo/*.mm; do xcrun --sdk "$SDK" clang++ "${BASE[@]}" -c "$f" -o "$SAL/obj/$(basename "$f" .mm).o" & pids+=($!); done
mal=0; for p in "${pids[@]}"; do wait "$p" || mal=1; done; [ $mal = 0 ]
# 3. Solo se ven las funciones de actor.h: nada se mezcla con lo de Blender.
sed -n 's/^ACTOR_API.*[ *]\(actor_[a-z_]*\)(.*/_\1/p' "$AQUI/nativo/actor.h" > "$SAL/obj/visibles.txt"; cat "$SAL/obj/visibles.txt"
xcrun --sdk "$SDK" clang++ -target "$T" -isysroot "$(xcrun --sdk "$SDK" --show-sdk-path)" -dynamiclib -install_name @rpath/ModoActor.framework/ModoActor -o "$F/ModoActor" "$SAL"/obj/*.o \
  -F "$V" -F "$K" -framework MediaPipeTasksVision -framework MediaPipeTasksCommon -force_load "$LIB/MediaPipeTasksCommon/frameworks/graph_libraries/libMediaPipeTasksCommon_${G}_graph.a" -ObjC \
  -Wl,-exported_symbols_list,"$SAL/obj/visibles.txt" -Wl,-dead_strip -Wl,-no_warn_duplicate_libraries -lc++ -weak_framework OpenGLES \
  $(for x in UIKit Foundation ARKit AVFoundation AVKit AudioToolbox Accelerate CoreMedia CoreFoundation CoreGraphics CoreImage CoreMotion CoreVideo ImageIO Metal Photos PhotosUI QuartzCore Security Speech; do echo -framework $x; done)
xcrun strip -x "$F/ModoActor"
# 4. MediaPipe le manda a Google estadísticas de uso (no imágenes). Aquí no sale nada: esa dirección pasa a ser el propio teléfono.
python3 - "$F/ModoActor" <<'FIN'
import sys
p, antes, ahora = sys.argv[1], b"https://play.googleapis.com/log", b"https://localhost/nada-se-envia"
d = open(p, "rb").read()
assert len(antes) == len(ahora) and d.count(antes) == 1, d.count(antes)
open(p, "wb").write(d.replace(antes, ahora))
FIN
codesign -f -s - "$F/ModoActor"; ! grep -q "play.googleapis.com" "$F/ModoActor"
cat > "$F/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>es</string>
<key>CFBundleExecutable</key><string>ModoActor</string>
<key>CFBundleIdentifier</key><string>org.modoactor.nativo</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>ModoActor</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>$P</string></array>
<key>MinimumOSVersion</key><string>16.0</string>
</dict></plist>
PLIST
plutil -convert binary1 "$F/Info.plist"
ls -la "$F"; xcrun dyld_info -exports "$F/ModoActor" | head -40; xcrun otool -L "$F/ModoActor"
