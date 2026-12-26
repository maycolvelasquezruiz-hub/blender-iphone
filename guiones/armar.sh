#!/bin/bash
# Arma la app con lo que dejó traer.sh.
# uso: guiones/armar.sh iphoneos | iphonesimulator   (deja la app en sal/)
set -euo pipefail
S=$1; R=$(cd "$(dirname "$0")/.." && pwd); O="$R/obra"; H="$O/hecho/$S"; mkdir -p "$R/sal" "$H"
case $S in
  iphoneos) PARTE=ios-arm64; DEST='generic/platform=iOS' ;;
  iphonesimulator) PARTE=ios-arm64_x86_64-simulator; DEST='generic/platform=iOS Simulator' ;;
  *) echo "uso: armar.sh iphoneos | iphonesimulator"; exit 1 ;;
esac
callado() { # nombre, orden…: la corre y solo muestra lo importante si falla
  local log="$R/sal/$1-$S.log" t=$SECONDS; shift
  "$@" > "$log" 2>&1 || { echo "FALLÓ, ver $log"; grep -nE "error:|Error [0-9]|FAILED|Undefined|fatal" "$log" | cut -c1-300 | head -60; tail -25 "$log" | cut -c1-300; exit 1; }
  echo "listo: $(basename "$log" .log) en $((SECONDS - t)) s"
}
IOS=(-DCMAKE_SYSTEM_NAME=iOS -DCMAKE_SYSTEM_PROCESSOR=arm64 -DCMAKE_OSX_SYSROOT="$S" -DCMAKE_OSX_ARCHITECTURES=arm64
     -DCMAKE_OSX_DEPLOYMENT_TARGET=12.0 -DCMAKE_BUILD_TYPE=Release -G Ninja)

# SDL: la pantalla, los toques y el sonido
if [ ! -d "$H/SDL3.framework" ]; then
  callado sdl xcodebuild -project "$O/sdl/Xcode/SDL/SDL.xcodeproj" -scheme SDL3 -configuration Release -destination "$DEST" \
    -derivedDataPath "$O/dd-sdl" ARCHS=arm64 ONLY_ACTIVE_ARCH=NO CODE_SIGNING_ALLOWED=NO build
  cp -R "$O/dd-sdl/Build/Products/Release-$S/SDL3.framework" "$H/"
fi
mkdir -p "$O/motor/SDL3.xcframework/$PARTE"
rm -rf "$O/motor/SDL3.xcframework/$PARTE/SDL3.framework"; cp -R "$H/SDL3.framework" "$O/motor/SDL3.xcframework/$PARTE/"

# las piezas de cada juego: Half-Life (como en la app oficial) y Counter-Strike (CS16Client)
L="$O/motor/build/ios/libs"; rm -rf "$O/motor/build/ios"; mkdir -p "$L"
callado hlsdk-pre cmake -S "$O/hlsdk" -B "$O/hlsdk-$S" "${IOS[@]}" -DCMAKE_INSTALL_PREFIX="$L"
callado hlsdk cmake --build "$O/hlsdk-$S" --target install
callado cs16-pre cmake -S "$O/cs16" -B "$O/cs16-$S" "${IOS[@]}" -DCMAKE_CXX_FLAGS=-DCS16_IPHONE -DMAINUI_USE_STB=ON -DMAINUI_FONT_SCALE=ON
callado cs16 cmake --build "$O/cs16-$S" --target client menu regamedll yapb
for j in cstrike czero; do
  mkdir -p "$L/$j/cl_dlls" "$L/$j/dlls"
  for p in cl_dll/client:cl_dlls 3rdparty/mainui_cpp/menu:cl_dlls 3rdparty/ReGameDLL_CS/regamedll/cs:dlls 3rdparty/yapb/yapb:dlls; do
    n=$(basename "${p%:*}"); f="$L/$j/${p#*:}/${n}_ios_arm64.dylib"
    cp "$O/cs16-$S/${p%:*}_arm64.dylib" "$f"; install_name_tool -id "@rpath/${n}_ios_arm64.dylib" "$f" 2>/dev/null; codesign --force --sign - "$f" 2>/dev/null
  done
done
cp "$O/cs16-$S/extras.pk3" "$L/cstrike/extras.pk3"

# el motor y la app
P="$O/dd-app/Build/Products/Release-$S"; mkdir -p "$P"
[ -d "$H/openssl" ] && cp -R "$H/openssl/" "$P/"
callado app xcodebuild -project "$O/motor/ios/Launcher.xcodeproj" -scheme Launcher -configuration Release -destination "$DEST" \
  -derivedDataPath "$O/dd-app" ARCHS=arm64 ONLY_ACTIVE_ARCH=NO \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= CODE_SIGN_ENTITLEMENTS= build
if [ ! -d "$H/openssl" ]; then mkdir -p "$H/openssl"; cp -R "$P/Makefile" "$P/libcrypto.a" "$P/libssl.a" "$P/include" "$H/openssl/"; fi
rm -rf "$R/sal/Launcher.app"
if [ "$S" = iphoneos ]; then mv "$O/motor/build/xash3d.ipa" "$R/sal/Xash3D-CS16Client.ipa"; else cp -R "$P/Launcher.app" "$R/sal/"; fi
