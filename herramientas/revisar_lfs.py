#!/usr/bin/env python3
"""Revisa que los archivos grandes (Git LFS) del código estén bajados de verdad.

Uso: python3 herramientas/revisar_lfs.py <carpeta del código> [--avisar]

Un archivo LFS sin bajar es un texto corto que empieza con
"version https://git-lfs.github.com/spec/v1". Si queda alguno en las carpetas que
Blender usa al compilar o al abrirse (release, scripts, assets, source, intern),
termina con error (o solo avisa con --avisar).
"""
import pathlib
import sys

CARPETAS = ("release", "scripts", "assets", "source", "intern", "extern")
FIRMA = b"version https://git-lfs.github.com/spec/v1"


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    raiz = pathlib.Path(sys.argv[1])
    solo_avisar = "--avisar" in sys.argv[2:]
    sin_bajar = []
    for carpeta in CARPETAS:
        base = raiz / carpeta
        if not base.is_dir():
            continue
        for f in base.rglob("*"):
            try:
                if not f.is_file() or f.stat().st_size > 1024:
                    continue
                with f.open("rb") as h:
                    if h.read(len(FIRMA)) == FIRMA:
                        sin_bajar.append(f.relative_to(raiz))
            except OSError:
                continue
    if not sin_bajar:
        print("LFS: todo bajado.")
        return 0
    print(f"LFS: faltan {len(sin_bajar)} archivos, por ejemplo:")
    for f in sin_bajar[:40]:
        print("   ", f)
    return 0 if solo_avisar else 1


if __name__ == "__main__":
    sys.exit(main())
