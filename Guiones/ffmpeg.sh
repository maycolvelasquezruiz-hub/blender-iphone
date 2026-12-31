#!/bin/bash
# Arma FFmpeg (el convertidor de video y sonido, de código abierto) y LAME (el que hace MP3), con solo las piezas que usa la app.
# Uso: ffmpeg.sh <iphoneos|iphonesimulator|linux> <carpeta de salida>
set -euo pipefail
CUAL=$1; SALIDA=$2; AQUI=$(pwd); ARQ=${ARQ:-arm64}
VERSION=8.1.4
HUELLA=8155bdaf6640bfcec206d543a152832d1737a225eb64edf7d9e4f912f0f04bac
LAME=3.100
HUELLA_LAME=ddfe36cab873794038ae2c1210557ad34857a4b6bdc515785d1da9e175b1da1e
mkdir -p "$SALIDA"; SALIDA=$(cd "$SALIDA" && pwd)
OBRA=${OBRA:-$AQUI/build/ffmpeg-$CUAL}; rm -rf "$OBRA"; mkdir -p "$OBRA"; cd "$OBRA"
revisar() { if command -v sha256sum >/dev/null; then echo "$1  $2" | sha256sum -c -; else echo "$1  $2" | shasum -a 256 -c -; fi; }
if [ -n "${FUENTE:-}" ]; then cp "$FUENTE" f.tar.xz; else curl -sSfL --retry 3 -o f.tar.xz "https://ffmpeg.org/releases/ffmpeg-$VERSION.tar.xz"; fi
if [ -n "${FUENTE_LAME:-}" ]; then cp "$FUENTE_LAME" l.tgz; else curl -sSfL --retry 5 --retry-all-errors -o l.tgz "https://downloads.sourceforge.net/project/lame/lame/$LAME/lame-$LAME.tar.gz"; fi
revisar "$HUELLA" f.tar.xz; revisar "$HUELLA_LAME" l.tgz
tar xf f.tar.xz; tar xzf l.tgz
N=$(getconf _NPROCESSORS_ONLN)

BANDERAS=""; CRUZADO=(); LCRUZADO=()
if [ "$CUAL" != linux ]; then
  SDK=$(xcrun --sdk "$CUAL" --show-sdk-path)
  [ "$CUAL" = iphoneos ] && MIN=-miphoneos-version-min=26.0 || MIN=-mios-simulator-version-min=26.0
  BANDERAS="-arch $ARQ $MIN -isysroot $SDK"
  LCRUZADO=(--host="$([ "$ARQ" = arm64 ] && echo arm || echo x86_64)-apple-darwin" CC="xcrun --sdk $CUAL clang")
fi
( cd "lame-$LAME"
  # Dos nombres viejos que el armador de Apple ya no encuentra.
  grep -v lame_init_old include/libmp3lame.sym > s.sym && mv s.sym include/libmp3lame.sym
  ./configure --prefix="$SALIDA" --disable-shared --enable-static --with-pic --disable-frontend --disable-decoder --disable-gtktest \
    "${LCRUZADO[@]}" CFLAGS="$BANDERAS -O3 -fPIC -Wno-everything" LDFLAGS="$BANDERAS" > configurar.log 2>&1 || { tail -30 configurar.log; exit 1; }
  make -j"$N" > compilar.log 2>&1 || { grep -iE "error" compilar.log | head -20; exit 1; }
  make install > /dev/null 2>&1 )
cp "lame-$LAME/COPYING" "$SALIDA/LICENCIA-LAME.txt"

cd "ffmpeg-$VERSION"
PIEZAS=(
  --disable-everything --disable-programs --disable-doc --disable-debug --disable-autodetect --disable-network
  --disable-avdevice --disable-avfilter --enable-static --disable-shared --enable-pic
  --enable-protocol=file --enable-libmp3lame
  --enable-demuxer=mov,matroska,mpegts,mp3,aac,ogg,flac,wav,aiff,caf,flv,h264,hevc
  --enable-muxer=mp4,ipod,opus,mp3,flac,wav
  --enable-decoder=vp9,vp8,h264,hevc,mpeg4,aac,aac_latm,opus,vorbis,mp3,mp3float,mp2,flac,alac,ac3,eac3,pcm_s16le,pcm_s16be,pcm_s24le,pcm_s24be,pcm_s32le,pcm_f32le
  --enable-encoder=aac,alac,flac,libmp3lame,pcm_s16le
  --enable-parser=h264,hevc,vp9,vp8,aac,aac_latm,opus,mpegaudio,vorbis,flac,ac3,mpeg4video
  --enable-bsf=aac_adtstoasc,h264_mp4toannexb,hevc_mp4toannexb,extract_extradata,vp9_superframe,vp9_superframe_split
)
case $CUAL in
  linux) ./configure --prefix="$SALIDA" "${PIEZAS[@]}" --enable-encoder=mpeg4 --extra-cflags="-I$SALIDA/include" --extra-ldflags="-L$SALIDA/lib" --extra-libs=-lm ;;
  *)
    [ "$ARQ" = x86_64 ] && PIEZAS+=(--disable-x86asm)
    ./configure --prefix="$SALIDA" "${PIEZAS[@]}" \
      --enable-videotoolbox --enable-encoder=hevc_videotoolbox,h264_videotoolbox \
      --enable-cross-compile --target-os=darwin --arch=$ARQ \
      --cc="xcrun --sdk $CUAL clang" --cxx="xcrun --sdk $CUAL clang++" --ar="xcrun --sdk $CUAL ar" \
      --ranlib="xcrun --sdk $CUAL ranlib" --strip="xcrun --sdk $CUAL strip" --nm="xcrun --sdk $CUAL nm" \
      --sysroot="$SDK" --extra-cflags="-arch $ARQ $MIN -I$SALIDA/include" --extra-ldflags="-arch $ARQ $MIN -L$SALIDA/lib"
    ;;
esac > configurar.log 2>&1 || { tail -30 configurar.log ffbuild/config.log; exit 1; }
make -j"$N" > compilar.log 2>&1 || { grep -E "error|Error" compilar.log | head -40; exit 1; }
make install > /dev/null
cp COPYING.LGPLv2.1 "$SALIDA/LICENCIA-FFmpeg.txt"
ls -l "$SALIDA/lib"/*.a
