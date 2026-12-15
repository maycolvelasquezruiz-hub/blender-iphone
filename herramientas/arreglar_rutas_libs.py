#!/usr/bin/env python3
"""Arregla las rutas de la Mac del autor de -=S=- en las librerías de iOS.

Algunos archivos de configuración de `lib/ios_arm64` (los .cmake de OpenImageIO) traen rutas
de la Mac donde se armaron, como
`/Users/arshlevon/Developer/build_ios_5.3/deps_arm64/Release/png/include`. En otra Mac no
existen y CMake se detiene. Cada una se cambia por la misma carpeta dentro de las librerías
(`lib/ios_arm64/png/include`), y se revisa que exista.

Uso: arreglar_rutas_libs.py <carpeta lib/ios_arm64>
"""

import os
import re
import sys

# `<lo que sea>/deps_<arquitectura>/Release/` (la carpeta donde quedan las librerías armadas).
PREFIJO = re.compile(r"/Users/[^/\s\"';]+/[^\s\"';]*?/deps_[A-Za-z0-9_]+/Release/")
RUTA_AJENA = re.compile(r"/Users/[^\s\"';)]+")
EXTENSIONES = (".cmake", ".pc", ".la", ".prl")


def es_configuracion(nombre):
    return nombre.endswith(EXTENSIONES) or nombre.endswith("-config")


def main():
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    libdir = os.path.realpath(sys.argv[1])
    if not os.path.isdir(libdir):
        print(f"No existe la carpeta de librerías: {libdir}")
        return 1
    nuevo = libdir + "/"
    cambiados = 0
    faltan = set()
    ajenas = set()
    for raiz, _carpetas, archivos in os.walk(libdir):
        for nombre in archivos:
            if not es_configuracion(nombre):
                continue
            ruta = os.path.join(raiz, nombre)
            if os.path.islink(ruta) or os.path.getsize(ruta) > 8 * 1024 * 1024:
                continue
            with open(ruta, "rb") as f:
                datos = f.read()
            if b"\0" in datos or b"/Users/" not in datos:
                continue  # Un programa (no un archivo de texto) o nada que arreglar.
            texto = datos.decode("utf-8", errors="surrogateescape")
            arreglado, n = PREFIJO.subn(nuevo, texto)
            if n:
                with open(ruta, "w", encoding="utf-8", errors="surrogateescape") as f:
                    f.write(arreglado)
                cambiados += 1
                print(f"Arreglado ({n} rutas): {os.path.relpath(ruta, libdir)}")
                for m in re.finditer(re.escape(nuevo) + r"[^\s\"';)]+", arreglado):
                    destino = m.group(0)
                    if not os.path.exists(destino):
                        faltan.add(destino)
            for m in RUTA_AJENA.finditer(arreglado):
                ajenas.add(f"{os.path.relpath(ruta, libdir)}: {m.group(0)}")
    print(f"Archivos arreglados: {cambiados}")
    for f in sorted(faltan):
        print(f"::warning::Ruta arreglada que no existe: {f}")
    for a in sorted(ajenas):
        print(f"::warning::Queda una ruta de otra Mac: {a}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
