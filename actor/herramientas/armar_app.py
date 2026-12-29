#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Mete el Modo Actor en un Blender.app ya armado: el módulo de la cámara, los scripts y los permisos.

Uso: armar_app.py <Blender.app> <ModoActor.framework> [--prueba]"""
import pathlib
import plistlib
import shutil
import sys

app, marco = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
aqui = pathlib.Path(__file__).resolve().parent.parent
PERMISOS = {
    "NSCameraUsageDescription": "Para que tu personaje copie tus poses, tu cara y tus movimientos. Lo que ve la cámara no se guarda ni sale del iPhone.",
    "NSMicrophoneUsageDescription": "Para obedecer lo que dices desde lejos («pose», «graba», «corte») y para que le hables a la IA.",
    "NSSpeechRecognitionUsageDescription": "Para entender en español lo que le dices al Modo Actor.",
    "NSPhotoLibraryAddUsageDescription": "Para guardar en Fotos las imágenes y los videos que haces.",
    "NSMotionUsageDescription": "Para saber si el iPhone está inclinado y que tu personaje quede derecho.",
}
destino = app / "Frameworks" / "ModoActor.framework"
shutil.rmtree(destino, ignore_errors=True)
shutil.copytree(marco, destino)
for f in ("ModoActor", "Info.plist", "cuerpo.task", "cuerpo_fino.task"):
    if not (destino / f).is_file():
        sys.exit("Falta %s en el módulo" % f)
inicio = next(app.glob("Assets/*/scripts/startup"))
scripts = inicio / "zz_actor"
shutil.rmtree(scripts, ignore_errors=True)
shutil.copytree(aqui / "python" / "zz_actor", scripts, ignore=shutil.ignore_patterns("__pycache__", "*.pyc", "*.blend1"))
if not (scripts / "personajes.blend").is_file():
    sys.exit("Falta personajes.blend")
info = app / "Info.plist"
with open(info, "rb") as f:
    d = plistlib.load(f)
d.update(PERMISOS)
with open(info, "wb") as f:
    plistlib.dump(d, f, fmt=plistlib.FMT_BINARY)
if "--prueba" in sys.argv:
    shutil.copy(aqui / "pruebas" / "zz_prueba.py", inicio / "zz_prueba.py")
print("Modo Actor puesto en", app, "·", sum(x.stat().st_size for x in [*destino.rglob("*"), *scripts.rglob("*")] if x.is_file()) // 1_000_000, "MB más")
