#!/usr/bin/env python3
"""Paso de Xcode: mete en la app el motor (python.zip) y las piezas en C de Python.

Cada pieza va como framework, que es como iOS las acepta (PEP 730). Solo van las que la app usa.
"""
import os
import plistlib
import shutil
import subprocess
import sys
from pathlib import Path

PIEZAS = """_asyncio _bisect _blake2 _bz2 _contextvars _csv _datetime _decimal _elementtree _hashlib _heapq _json _lzma _md5
_opcode _pickle _queue _random _sha1 _sha2 _sha3 _socket _ssl _statistics _struct _uuid _zoneinfo array binascii cmath fcntl
math mmap pyexpat resource select termios unicodedata zlib""".split()

app = Path(os.environ["CODESIGNING_FOLDER_PATH"]).resolve()
raiz = Path(os.environ["SRCROOT"]).resolve()
if app.suffix != ".app" or raiz / "build" not in app.parents and "Build" not in app.parts and "DerivedData" not in str(app):
    sys.exit("error: %s no parece la app que se está armando" % app)
simulado = os.environ["PLATFORM_NAME"] == "iphonesimulator"
sistema = "iphonesimulator" if simulado else "iphoneos"
parte = "ios-arm64_x86_64-simulator" if simulado else "ios-arm64"
arq = "x86_64" if simulado and "arm64" not in os.environ.get("ARCHS", "arm64").split() else "arm64"
modulos = raiz / "build/Python.xcframework" / parte / ("lib-" + arq) / "python3.13/lib-dynload"
firma = os.environ.get("EXPANDED_CODE_SIGN_IDENTITY") if os.environ.get("CODE_SIGNING_ALLOWED", "YES") == "YES" else None

cuerpo = app / "python"
marcos = app / "Frameworks"
(cuerpo / "piezas").mkdir(parents=True, exist_ok=True)
marcos.mkdir(exist_ok=True)
for n in ("python.zip", "cacert.pem"):
    shutil.copyfile(raiz / "build/python" / n, cuerpo / n)

for m in PIEZAS:
    so = modulos / ("%s.cpython-313-%s.so" % (m, sistema))
    if not so.exists():
        sys.exit("error: falta %s" % so)
    f = marcos / (m + ".framework")
    f.mkdir(exist_ok=True)
    shutil.copyfile(so, f / m)
    (f / m).chmod(0o755)
    with open(f / "Info.plist", "wb") as g:
        plistlib.dump({
            "CFBundleDevelopmentRegion": "en", "CFBundleExecutable": m, "CFBundleInfoDictionaryVersion": "6.0",
            "CFBundleIdentifier": "com.jairo.bajador.py." + m.strip("_").replace("_", "-") + ("" if m[0] != "_" else "-c"),
            "CFBundleName": m, "CFBundlePackageType": "FMWK", "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
            "CFBundleSupportedPlatforms": ["iPhoneSimulator" if simulado else "iPhoneOS"], "MinimumOSVersion": "13.0"}, g)
    nombre = "%s.cpython-313-%s" % (m, sistema)
    (cuerpo / "piezas" / (nombre + ".fwork")).write_text("Frameworks/%s.framework/%s" % (m, m))
    (f / (m + ".origin")).write_text("python/piezas/%s.fwork" % nombre)
    if firma:
        subprocess.run(["codesign", "--force", "--sign", firma, "--timestamp=none", str(f)], check=True, capture_output=True)
print("piezas de Python puestas:", len(PIEZAS))
