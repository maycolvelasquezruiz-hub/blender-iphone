#!/usr/bin/env python3
"""Junta Python, yt-dlp, gallery-dl y el motor de Bajador en un solo archivo (python.zip).

Todo va ya compilado para que la app abra rápido. Tiene que correr con la misma versión de
Python que lleva la app. Uso: python_zip.py <Python.xcframework> <salida>
"""
import hashlib
import io
import os
import py_compile
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from pathlib import Path

AQUI = Path(__file__).resolve().parent
marco, salida = Path(sys.argv[1]).resolve(), Path(sys.argv[2]).resolve()
version = "python%d.%d" % sys.version_info[:2]
biblioteca = marco / "lib" / version
if not biblioteca.is_dir():
    sys.exit("La app lleva otra versión de Python: %s no está en %s" % (version, marco))
SOBRAN = {"test", "tests", "idlelib", "tkinter", "turtledemo", "ensurepip", "lib2to3", "pydoc_data", "site-packages",
          "__pycache__", "venv", "config-3.13", "unittest", "curses", "dbm", "sqlite3", "wsgiref", "_pyrepl", "__phello__"}
SUELTOS = {"turtle.py", "pydoc.py", "doctest.py", "pdb.py", "__hello__.py", "antigravity.py", "this.py", "cProfile.py",
           "profile.py", "pstats.py", "trace.py", "webbrowser.py.no"}

obra = Path(tempfile.mkdtemp())
juntos = obra / "todo"
juntos.mkdir()


def copiar(desde: Path, hacia: Path, arriba=True):
    for p in sorted(desde.iterdir()):
        if p.name in SOBRAN and (arriba or p.name in ("__pycache__", "test", "tests")):
            continue
        if arriba and p.name in SUELTOS:
            continue
        if p.is_dir():
            (hacia / p.name).mkdir(exist_ok=True)
            copiar(p, hacia / p.name, False)
        elif p.suffix in (".py", ".pem", ".js", ".json", ".typed") or "dist-info" in str(p.parent):
            shutil.copyfile(p, hacia / p.name)


copiar(biblioteca, juntos)
for s in marco.glob("ios-*/lib-*/%s/_sysconfigdata*.py" % version):
    shutil.copyfile(s, juntos / s.name)
for linea in (AQUI / "piezas.txt").read_text().splitlines():
    if not linea.strip() or linea.startswith("#"):
        continue
    nombre, v, url, huella = linea.split()
    assert url.startswith("https://files.pythonhosted.org/"), url
    b = urllib.request.urlopen(url, timeout=120).read()
    if hashlib.sha256(b).hexdigest() != huella:
        sys.exit("La huella de %s no coincide" % nombre)
    zipfile.ZipFile(io.BytesIO(b)).extractall(juntos)
    print("puesto", nombre, v)
copiar(AQUI.parent / "Motor", juntos, False)
if os.environ.get("CON_PRUEBAS"):
    for p in (AQUI.parent / "Pruebas" / "motor").iterdir():
        if p.is_file():
            shutil.copyfile(p, juntos / "bajador" / p.name)
shutil.copyfile(juntos / "certifi" / "cacert.pem", salida / "cacert.pem")

errores = 0
with zipfile.ZipFile(salida / "python.zip", "w", zipfile.ZIP_STORED) as z:
    for p in sorted(juntos.rglob("*")):
        rel = p.relative_to(juntos)
        if p.is_dir():
            continue
        if p.suffix == ".py":
            c = p.with_suffix(".pyc")
            try:
                py_compile.compile(str(p), cfile=str(c), dfile=str(rel), doraise=True, optimize=1,
                                   invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH)
            except py_compile.PyCompileError:
                errores += 1
                continue
            p, rel = c, rel.with_suffix(".pyc")
        elif p.suffix == ".pyc":
            continue
        i = zipfile.ZipInfo(str(rel), (2026, 1, 1, 0, 0, 0))
        i.external_attr = 0o644 << 16
        z.writestr(i, p.read_bytes())
shutil.rmtree(obra)
print("python.zip: %.1f MB, %d archivos, %d sin compilar" % (
    (salida / "python.zip").stat().st_size / 1e6, len(zipfile.ZipFile(salida / "python.zip").namelist()), errores))
