#!/usr/bin/env python3
"""Solo para probar: cambia un .app de iPhone real (arm64) para que abra en el iPhone simulado de una
Mac con chip Apple. Cada pieza lleva escrito para qué aparato es; aquí se cambia «iOS» por
«simulador de iOS» y se vuelve a firmar con una firma de prueba. No se entrega: es para revisar.

Uso: a_simulador.py <Blender.app>"""
import os
import struct
import subprocess
import sys

IOS, SIMULADOR = 2, 7


def cambiar(ruta):
    with open(ruta, "r+b") as f:
        d = bytearray(f.read())
        if d[:4] != b"\xcf\xfa\xed\xfe":
            return False
        n = struct.unpack_from("<I", d, 16)[0]
        off, cambio = 32, False
        for _ in range(n):
            cmd, tam = struct.unpack_from("<2I", d, off)
            if cmd == 0x32 and struct.unpack_from("<I", d, off + 8)[0] == IOS:  # LC_BUILD_VERSION
                struct.pack_into("<I", d, off + 8, SIMULADOR)
                cambio = True
            elif cmd == 0x25:  # LC_VERSION_MIN_IPHONEOS: se vuelve LC_BUILD_VERSION no cabe; se avisa
                print("versión vieja en", ruta)
            off += tam
        if cambio:
            f.seek(0)
            f.write(d)
        return cambio


app = sys.argv[1]
n = 0
for base, _, archivos in os.walk(app):
    for a in archivos:
        p = os.path.join(base, a)
        if not os.path.islink(p) and os.path.getsize(p) > 4096 and cambiar(p):
            n += 1
print("piezas cambiadas:", n)
fw = os.path.join(app, "Frameworks")
for x in sorted(os.listdir(fw)) if os.path.isdir(fw) else []:
    subprocess.run(["codesign", "-f", "-s", "-", "--timestamp=none", os.path.join(fw, x)], check=True, capture_output=True)
subprocess.run(["codesign", "-f", "-s", "-", "--timestamp=none", app], check=True)
