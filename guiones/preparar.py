"""Prepara la app oficial de CSMoE: la deja sin los datos, le agrega la pieza en español y le cambia los textos.

uso: preparar.py <CSMoE.app> <libespanol.dylib> [iphonesimulator]
"""
import json, os, plistlib, shutil, struct, subprocess, sys

AQUI = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
app, pieza, simulado = sys.argv[1], sys.argv[2], 'iphonesimulator' in sys.argv
exe = os.path.join(app, 'CSMoE')
if simulado:
    subprocess.check_call(['xcrun', 'vtool', '-arch', 'arm64', '-set-build-version', 'iossim', '14.0', '16.2', '-replace', '-output', exe + '.n', exe])
    os.replace(exe + '.n', exe)
b = bytearray(open(exe, 'rb').read())
assert b[:4] == b'\xcf\xfa\xed\xfe'


def agregar_biblioteca(ruta):
    n, t = struct.unpack_from('<II', b, 16)
    fin, libre = 32 + t, len(b)
    p = 32
    for _ in range(n):
        c, s = struct.unpack_from('<II', b, p)
        if c == 0x19:
            for i in range(struct.unpack_from('<I', b, p + 64)[0]):
                o, = struct.unpack_from('<I', b, p + 72 + 80 * i + 48)
                if o:
                    libre = min(libre, o)
        p += s
    nombre = ruta.encode() + b'\0'
    tam = (24 + len(nombre) + 7) & ~7
    assert fin + tam <= libre and not any(b[fin:fin + tam]), 'no hay sitio'
    b[fin:fin + tam] = (struct.pack('<IIIIII', 0xC, tam, 24, 2, 0x10000, 0x10000) + nombre).ljust(tam, b'\0')
    struct.pack_into('<II', b, 16, n + 1, t + tam)


agregar_biblioteca('@executable_path/Frameworks/libespanol.dylib')
textos = os.path.join(AQUI, 'textos', 'app.json')
if os.path.exists(textos):
    import textos_app
    textos_app.poner(b, json.load(open(textos, encoding='utf-8')))
import parches
parches.poner(b)
open(exe, 'wb').write(b)
os.chmod(exe, 0o755)
os.makedirs(os.path.join(app, 'Frameworks'), exist_ok=True)
shutil.copy(pieza, os.path.join(app, 'Frameworks', 'libespanol.dylib'))
i = os.path.join(app, 'Info.plist')
d = plistlib.load(open(i, 'rb'))
d['CFBundleDisplayName'] = 'CSMoE'
d['LSSupportsOpeningDocumentsInPlace'] = True
d['CFBundleDevelopmentRegion'] = 'es'
d.pop('NSBluetoothAlwaysUsageDescription', None)
if simulado:
    d['CFBundleSupportedPlatforms'] = ['iPhoneSimulator']
plistlib.dump(d, open(i, 'wb'))
for x in ('_CodeSignature', 'embedded.mobileprovision', 'CSMoE-Full'):
    x = os.path.join(app, x)
    shutil.rmtree(x) if os.path.isdir(x) else os.path.exists(x) and os.remove(x)
print('lista:', app)
