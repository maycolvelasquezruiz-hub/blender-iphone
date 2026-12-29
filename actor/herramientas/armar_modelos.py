#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-2.0-or-later
"""Prepara los dos lectores de cuerpo a partir de los modelos públicos de MediaPipe (Google, Apache 2.0).

El lector «todo en uno» (cuerpo, manos y cara) trae el modelo de cuerpo más simple. Aquí se le pone el
completo (cuerpo.task, rápido) y el pesado (cuerpo_fino.task, más exacto).
Uso: armar_modelos.py <carpeta>"""
import hashlib
import io
import struct
import sys
import urllib.request
import zipfile

BASE = "https://storage.googleapis.com/mediapipe-models/"
MODELOS = {
    "holistic": ("holistic_landmarker/holistic_landmarker/float16/latest/holistic_landmarker.task", "e2dab61191e2dcd0a15f943d8e3ed1dce13c82dfa597b9dd39f562975a50c3f8"),
    "full": ("pose_landmarker/pose_landmarker_full/float16/latest/pose_landmarker_full.task", "4eaa5eb7a98365221087693fcc286334cf0858e2eb6e15b506aa4a7ecdcec4ad"),
    "heavy": ("pose_landmarker/pose_landmarker_heavy/float16/latest/pose_landmarker_heavy.task", "64437af838a65d18e5ba7a0d39b465540069bc8aae8308de3e318aad31fcbc7b"),
}


def bajar(clave):
    ruta, huella = MODELOS[clave]
    d = urllib.request.urlopen(BASE + ruta, timeout=300).read()
    h = hashlib.sha256(d).hexdigest()
    if h != huella:
        sys.exit(f"{ruta}: la huella no coincide ({h})")
    with zipfile.ZipFile(io.BytesIO(d)) as z:
        return {i.filename: z.read(i) for i in z.infolist()}


def guardar(partes, salida):
    """Un zip sin comprimir y con cada pieza alineada a 16 bytes: MediaPipe la lee directo del archivo."""
    with open(salida, "wb") as f:
        with zipfile.ZipFile(f, "w", zipfile.ZIP_STORED) as z:
            for n, d in partes.items():
                i = zipfile.ZipInfo(n, (2023, 1, 1, 0, 0, 0))
                falta = (-(f.tell() + 30 + len(n))) % 16
                if falta:
                    i.extra = struct.pack("<HH", 0xD935, falta + 12) + b"\0" * (falta + 12)
                z.writestr(i, d)


carpeta = sys.argv[1]
todo = bajar("holistic")
for clave, nombre in (("full", "cuerpo"), ("heavy", "cuerpo_fino")):
    p = dict(todo)
    p["pose_landmarks_detector.tflite"] = bajar(clave)["pose_landmarks_detector.tflite"]
    guardar(p, f"{carpeta}/{nombre}.task")
    print(nombre, sum(map(len, p.values())) // 1000, "KB")
