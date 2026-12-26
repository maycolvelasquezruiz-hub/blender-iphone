#!/bin/bash
# Trae el código de cada proyecto, siempre en la misma versión, y le aplica los cambios para iPhone.
# uso: guiones/traer.sh   (deja todo en obra/)
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd); O="$R/obra"; mkdir -p "$O"
traer() { # carpeta, dirección, versión
  [ -d "$O/$1/.git" ] && return
  git init -q "$O/$1"; git -C "$O/$1" remote add origin "$2"
  git -C "$O/$1" fetch -q --depth 1 origin "$3"; git -C "$O/$1" checkout -q FETCH_HEAD
}
cambiar() { # carpeta, archivo con los cambios
  git -C "$O/$1" apply --whitespace=nowarn "$R/cambios/$2"; echo "cambios puestos en $1"
}
traer motor https://github.com/FWGS/xash3d-fwgs 2ff75a9b7d9e5afc5c7f9593fc3ca6f89c6d4df4
git -C "$O/motor" submodule update -q --init --recursive --depth 1
git -C "$O/motor" submodule update -q --init --checkout --depth 1 3rdparty/zsign 3rdparty/openssl 3rdparty/nanogl
traer cs16 https://github.com/Velaron/cs16-client 95d69f01dfb117605fe0d5e002f592247bf0875f
git -C "$O/cs16" submodule update -q --init --recursive --depth 1
traer hlsdk https://github.com/FWGS/hlsdk-portable 7ec223cfd29e0c20d8e52927dcc3d0c27d9ca7ac
git -C "$O/hlsdk" submodule update -q --init --recursive --depth 1
traer sdl https://github.com/libsdl-org/SDL 829a65d769d935c4852f8159e964312c0957260a   # 3.4.18

cambiar motor xash3d-fwgs.patch
cambiar cs16 cs16-client.patch
cambiar cs16/3rdparty/ReGameDLL_CS regamedll.patch
cambiar cs16/3rdparty/yapb yapb.patch
cambiar cs16/3rdparty/yapb/ext/ystl ystl.patch

# el ícono de la app de Android
I="$O/motor/ios/Launcher/Assets.xcassets/AppIcon.appiconset"
cp "$R/app/icono.png" "$I/icono.png"
cat > "$I/Contents.json" <<'FIN'
{ "images" : [ { "filename" : "icono.png", "idiom" : "universal", "platform" : "ios", "size" : "1024x1024" } ],
  "info" : { "author" : "xcode", "version" : 1 } }
FIN
