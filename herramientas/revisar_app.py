#!/usr/bin/env python3
"""Revisa la app armada antes de empaquetarla.

Uso: python3 herramientas/revisar_app.py <ruta/Blender.app>

Comprueba que tenga lo que hace falta para el iPhone de Jairo (nombre, iPhone,
ícono, pantalla completa, scripts propios) y termina con error si falta algo.
"""
import pathlib
import plistlib
import subprocess
import sys


def main() -> int:
    app = pathlib.Path(sys.argv[1])
    info = plistlib.load(open(app / "Info.plist", "rb"))
    errores = []

    def pedir(condicion, texto):
        print(("  bien   " if condicion else "  FALTA  ") + texto)
        if not condicion:
            errores.append(texto)

    print(f"App: {app}")
    pedir(info.get("CFBundleDisplayName") == "Blender", "nombre «Blender»")
    pedir(info.get("CFBundleIdentifier") == "com.y5n465vuqg.blender",
          "mismo identificador que la app instalada (los archivos se quedan)")
    pedir(1 in info.get("UIDeviceFamily", []), "hecha para iPhone (UIDeviceFamily 1)")
    pedir("UILaunchScreen" in info, "pantalla completa en iPhone (UILaunchScreen)")
    pedir("UISupportedInterfaceOrientations~iphone" in info, "acostado en iPhone")
    iconos = info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
    pedir(bool(iconos), "ícono declarado (CFBundleIcons)")
    pedir((app / "Assets.car").is_file(), "ícono compilado (Assets.car)")

    ejecutable = app / info.get("CFBundleExecutable", "Blender")
    pedir(ejecutable.is_file(), f"programa principal ({ejecutable.name})")
    if ejecutable.is_file():
        salida = subprocess.run(["file", str(ejecutable)], capture_output=True, text=True).stdout
        print("   ", salida.strip())
        pedir("arm64" in salida, "programa para arm64")
        print(f"    tamaño: {ejecutable.stat().st_size / 1e6:.1f} MB")

    scripts = list(app.glob("Assets/*/scripts/startup/zz_iphone_jairo.py"))
    pedir(bool(scripts), "script de inicio para iPhone")
    pedir("audio" in info.get("UIBackgroundModes", []), "ventanita flotante (UIBackgroundModes audio)")
    pedir(info.get("CADisableMinimumFrameDurationOnPhone") is True, "pantalla de 120 Hz (40 FPS parejos)")
    esquemas = [e for t in info.get("CFBundleURLTypes", []) for e in t.get("CFBundleURLSchemes", [])]
    pedir("blenderjairo" in esquemas, "enlace del puente (blenderjairo://)")
    paquete = list(app.glob("Assets/*/scripts/startup/zz_jairo/puente.py"))
    pedir(bool(paquete), "puente con Claude, copias y ajustes (zz_jairo)")
    total = sum(f.stat().st_size for f in app.rglob("*") if f.is_file())
    print(f"  tamaño total de la app: {total / 1e6:.0f} MB")

    if errores:
        print("\nFaltan cosas:", "; ".join(errores))
        return 1
    print("\nTodo bien.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
