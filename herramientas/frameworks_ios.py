#!/usr/bin/env python3
"""Ordena el Blender.app como lo esperan iOS y las apps que firman (siboot, SideStore, AltStore).

Es la parte de ordenar de -=S=- (release/ios/tools/package_testflight.py, GPL), sin lo que es solo
para TestFlight (iPad, App Store, firma y .xcarchive). Las IPAs de -=S=- que se instalan bien vienen
así. Sobre el .app (se cambia en su lugar; usar una copia):
  - cada librería enlazada (Assets/lib/*.dylib) pasa a Frameworks/<nombre>.framework y todas las
    referencias apuntan ahí;
  - cada módulo de Python (.so) pasa a Frameworks/<módulo>.framework y deja un .fwork en su lugar
    (el cargador de CPython 3.13 en iOS, PEP 730);
  - se quita lo que iOS nunca carga y molesta al firmar: la carpeta de compilar contra Python
    (config-*, con python.o y libpython.a), el programa python3.13 de Mac (queda un texto en su
    lugar: las rutas de los .fwork son relativas a su carpeta), el módulo oslquery (necesita
    libclang, que no viene) y las librerías que nadie enlaza.
El Info.plist no se toca. Necesita las herramientas de Xcode (otool, install_name_tool, codesign).

Uso: frameworks_ios.py <Blender.app> --bundle-id com.y5n465vuqg.blender
"""

import argparse
import os
import plistlib
import re
import shutil
import struct
import subprocess
import sys
from pathlib import Path

MIN_OS = "16.0"


def run(*args, check=True):
    return subprocess.run(args, check=check, capture_output=True, text=True)


def is_macho(p: Path) -> bool:
    if p.is_symlink() or not p.is_file():
        return False
    with open(p, "rb") as f:
        magic = f.read(4)
    return magic in (b"\xcf\xfa\xed\xfe", b"\xca\xfe\xba\xbe", b"\xce\xfa\xed\xfe")


def deps(p: Path):
    out = run("otool", "-L", str(p)).stdout.splitlines()[1:]
    return [l.split()[0] for l in out if l.strip()]


def bundle_to_dylib(path: Path, install_name: str):
    """MH_BUNDLE (así enlazan numpy y OpenTimelineIO sus módulos) -> MH_DYLIB con LC_ID_DYLIB, en
    su lugar: un framework lleva una dylib. El comando nuevo va en el espacio libre entre los
    comandos de carga y la primera sección."""
    data = bytearray(path.read_bytes())
    magic, cputype, cpusub, filetype, ncmds, sizeofcmds, flags, reserved = struct.unpack_from(
        "<8I", data, 0)
    assert magic == 0xFEEDFACF, path
    if filetype != 8:  # MH_BUNDLE
        return False
    off, first = 32, len(data)
    for _ in range(ncmds):
        cmd, size = struct.unpack_from("<2I", data, off)
        if cmd == 0x19:  # LC_SEGMENT_64
            nsects = struct.unpack_from("<I", data, off + 64)[0]
            for i in range(nsects):
                soff = struct.unpack_from("<I", data, off + 72 + i * 80 + 48)[0]
                if soff:
                    first = min(first, soff)
        off += size
    name = install_name.encode() + b"\0"
    cmdsize = (24 + len(name) + 7) & ~7
    end = 32 + sizeofcmds
    if end + cmdsize > first or any(data[end:end + cmdsize]):
        sys.exit(f"no hay lugar para LC_ID_DYLIB en {path}")
    cmd = struct.pack("<6I", 0xD, cmdsize, 24, 2, 0x10000, 0x10000) + name
    data[end:end + cmdsize] = cmd.ljust(cmdsize, b"\0")
    struct.pack_into("<8I", data, 0, magic, cputype, cpusub, 6, ncmds + 1, sizeofcmds + cmdsize,
                     flags, reserved)
    path.write_bytes(bytes(data))
    return True


def fw_info_plist(name, bundle_id):
    return {
        "CFBundleDevelopmentRegion": "en",
        "CFBundleExecutable": name,
        "CFBundleIdentifier": bundle_id,
        "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleName": name[:15],
        "CFBundlePackageType": "FMWK",
        "CFBundleShortVersionString": "1.0",
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "CFBundleVersion": "1",
        "MinimumOSVersion": MIN_OS,
    }


def bundle_id_part(name):
    # Los identificadores aceptan letras, números, '-' y '.'.
    return re.sub(r"[^A-Za-z0-9.-]", "-", name).strip(".-") or "x"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("app")
    ap.add_argument("--bundle-id", required=True)
    a = ap.parse_args()

    app = Path(a.app).resolve()
    if (app / "Frameworks").exists():
        sys.exit(f"{app} ya tiene Frameworks: usar una copia recién armada")
    fw_dir = app / "Frameworks"
    fw_dir.mkdir()
    assets = app / "Assets"
    libdir = assets / "lib"
    pyroot = next(assets.glob("*/python"))
    pybin = pyroot / "bin"

    (app / "embedded.mobileprovision").unlink(missing_ok=True)
    for d in list(app.rglob("_CodeSignature")):
        shutil.rmtree(d)

    # Lo que iOS nunca carga.
    for p in pyroot.glob("lib/python*/site-packages/oslquery"):
        shutil.rmtree(p)
    # La carpeta para compilar contra Python (python.o, libpython.a).
    for p in pyroot.glob("lib/python*/config-*"):
        shutil.rmtree(p)
    pybin.mkdir(exist_ok=True)
    for p in pybin.iterdir():
        p.unlink()
    exe_name = "python%d.%d" % tuple(int(x) for x in re.search(
        r"python(\d+)\.(\d+)", str(next(pyroot.glob("lib/python*")))).groups())
    # Blender pone sys.executable en esta ruta si existe; los .fwork son relativos a su carpeta.
    (pybin / exe_name).write_text("-=S=-: placeholder; iOS cannot run a separate Python.\n")

    # Módulos de Python.
    so_files = sorted(p for p in assets.rglob("*.so") if is_macho(p))
    # Librerías enlazadas: todo lo que la app y los módulos cargan por @rpath.
    lib_by_name = {p.name: p for p in libdir.glob("*.dylib")}
    needed, stack = set(), [app / "Blender"] + so_files
    # Las que Python carga por nombre (ctypes): los puentes Draco y meshopt del complemento glTF
    # (io_scene_gltf2/io/com/library.py los busca en Frameworks en iOS).
    for n in ("libbf_intern_draco_bridge.dylib", "libbf_intern_meshopt_bridge.dylib"):
        if n in lib_by_name:
            needed.add(n)
            stack.append(lib_by_name[n])
    while stack:
        for d in deps(stack.pop()):
            if d.startswith("@rpath/") and d.endswith(".dylib"):
                n = d[len("@rpath/"):]
                if n not in lib_by_name:
                    sys.exit(f"falta la librería {n}")
                if n not in needed:
                    needed.add(n)
                    stack.append(lib_by_name[n])

    rename = {}  # nombre @rpath viejo -> ruta @rpath nueva
    made = []    # binarios de los frameworks

    for n in sorted(needed):
        real = lib_by_name[n].resolve()
        # Conserva el «lib» del nombre: no choca con el framework de un módulo (OpenEXR).
        fw = re.sub(r"(\.\d+)*\.dylib$", "", n)
        fdir = fw_dir / f"{fw}.framework"
        fdir.mkdir()
        dst = fdir / fw
        shutil.copy2(real, dst)
        with open(fdir / "Info.plist", "wb") as f:
            plistlib.dump(fw_info_plist(fw, f"{a.bundle_id}.lib.{bundle_id_part(fw)}"), f)
        rename[n] = f"@rpath/{fw}.framework/{fw}"
        made.append(dst)

    bundle_path = pybin  # dirname(sys.executable)
    suffix_re = re.compile(r"(\.cpython-[^.]+|\.abi\d+)?\.so$")
    for so in so_files:
        rel = so.relative_to(pyroot / "lib")
        parts = list(rel.parts)[1:]
        # lib/python3.13/(site-packages/|lib-dynload/)?a/b/mod.SUFIJO.so -> a.b.mod
        if parts and parts[0] in ("site-packages", "lib-dynload"):
            parts = parts[1:]
        mod = ".".join(parts[:-1] + [suffix_re.sub("", parts[-1])])
        fdir = fw_dir / f"{mod}.framework"
        fdir.mkdir()
        dst = fdir / mod
        shutil.copy2(so, dst)
        subprocess.run(["codesign", "--remove-signature", str(dst)], capture_output=True)
        bundle_to_dylib(dst, f"@rpath/{mod}.framework/{mod}")
        with open(fdir / "Info.plist", "wb") as f:
            plistlib.dump(fw_info_plist(mod, f"{a.bundle_id}.py.{bundle_id_part(mod)}"), f)
        fwork = so.with_name(so.name[:-3] + ".fwork")
        fwork.write_text(os.path.relpath(dst, bundle_path) + "\n")
        (fdir / f"{mod}.origin").write_text(os.path.relpath(fwork, bundle_path) + "\n")
        so.unlink()
        rename[so.name] = f"@rpath/{mod}.framework/{mod}"
        made.append(dst)

    # Lo demás de Assets/lib que es librería se va (nadie lo enlaza).
    dropped = []
    for p in sorted(libdir.glob("*.dylib")):
        if p.name not in needed and not p.is_symlink():
            dropped.append(p.name)
        p.unlink()

    # Todas las referencias apuntan a los frameworks.
    for b in made + [app / "Blender"]:
        cmd = ["install_name_tool"]
        if b != app / "Blender":
            cmd += ["-id", f"@rpath/{b.parent.name}/{b.name}"]
        for d in deps(b):
            if d.startswith("@rpath/"):
                n = d[len("@rpath/"):]
                if n in rename and rename[n] != d:
                    cmd += ["-change", d, rename[n]]
        rp = run("otool", "-l", str(b)).stdout
        if "@executable_path/Frameworks" not in rp:
            cmd += ["-add_rpath", "@executable_path/Frameworks"]
        cmd.append(str(b))
        if len(cmd) > 2:
            subprocess.run(cmd, check=True, capture_output=True)

    # Ningún binario suelto fuera de un framework, salvo el ejecutable de la app.
    stray = [p for p in app.rglob("*") if is_macho(p)
             and p != app / "Blender" and p.parent.suffix != ".framework"]
    if stray:
        sys.exit("quedan binarios sueltos:\n  " + "\n  ".join(
            str(p.relative_to(app)) for p in stray))

    print(f"frameworks: {len(needed)} librerías, {len(so_files)} módulos de Python")
    print(f"quitadas (nadie las enlaza): {', '.join(dropped) or 'ninguna'}")


if __name__ == "__main__":
    main()
