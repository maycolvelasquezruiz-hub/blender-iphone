#!/usr/bin/env python3
"""Pone los cambios para iPhone sobre el código de -=S=-.

Uso: python3 herramientas/aplicar_cambios.py <carpeta del código de -=S=->

1. Copia encima todo lo que hay en `cambios/` (archivos nuevos o reemplazos enteros),
   con las mismas carpetas.
2. Aplica, en orden, los parches de `parches/*.patch` con `git apply`.
   Si un parche no entra, se detiene y dice cuál: es mejor fallar aquí que a mitad
   de la compilación.
"""
import pathlib
import shutil
import subprocess
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    src = pathlib.Path(sys.argv[1]).resolve()
    if not (src / "source" / "blender").is_dir():
        print(f"No parece el código de Blender: {src}")
        return 2

    copiados = 0
    raiz_cambios = REPO / "cambios"
    for f in sorted(raiz_cambios.rglob("*")):
        if not f.is_file():
            continue
        rel = f.relative_to(raiz_cambios)
        destino = src / rel
        destino.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(f, destino)
        copiados += 1
        print(f"  copiado  {rel}")
    print(f"Archivos copiados: {copiados}")

    parches = sorted((REPO / "parches").glob("*.patch"))
    for p in parches:
        # Primero se prueba (--check) y luego se aplica: así un parche roto no deja
        # el árbol a medias.
        prueba = subprocess.run(
            ["git", "apply", "--check", "--whitespace=nowarn", str(p)],
            cwd=src, capture_output=True, text=True)
        if prueba.returncode != 0:
            print(f"ERROR: el parche {p.name} no entra:\n{prueba.stderr}")
            return 1
        subprocess.run(["git", "apply", "--whitespace=nowarn", str(p)], cwd=src, check=True)
        print(f"  aplicado {p.name}")
    print(f"Parches aplicados: {len(parches)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
