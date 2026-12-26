"""Genera la carpeta «espanol»: los archivos del juego con los textos en español, la letra
completa y los ajustes de imagen al máximo.

uso: textos_juego.py <CSMoE-Full> <carpeta de salida>"""
import json, os, re, sys

AQUI = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DE, A = os.path.join(sys.argv[1], 'csmoe'), os.path.join(sys.argv[2], 'csmoe')
CHINO = re.compile('[\u3400-\u9fff]')


def tabla(f):
    r = {}
    for l in open(os.path.join(AQUI, 'textos', f), encoding='utf-8'):
        k, s, v = l.rstrip('\n').partition('\t')
        if s: r[k] = v
    return r


def buscar(ruta):
    """El archivo aunque cambien mayúsculas y minúsculas."""
    p = DE
    for x in ruta.split('/'):
        p = os.path.join(p, next((n for n in os.listdir(p) if n.lower() == x.lower()), x))
    return p


def guardar(ruta, datos):
    s = os.path.join(A, ruta); os.makedirs(os.path.dirname(s), exist_ok=True); open(s, 'wb').write(datos)


juego = {**tabla('juego-1.tsv'), **tabla('juego-2.tsv')}; armas = tabla('armas.tsv')
app = json.load(open(os.path.join(AQUI, 'textos', 'app.json'), encoding='utf-8'))['u8']
frases = tabla('frases.tsv'); frases = {k.replace('\\n', '\n'): v.replace('\\n', '\n') for k, v in {**app, **frases}.items()}
nombres = {}
for k, v in armas.items():
    b = re.sub(r'^(weapon_|knife_|z4b_|csgo_)', '', k).lower()
    for x in {k.lower(), b, 'knife_' + b if k.startswith('knife_') else b}: nombres.setdefault('cso_item_name_' + x, v)
quedan, puestos = 0, 0

# 1. Archivos de idioma. El juego solo abre los que terminan en «schinese».
for f in sorted(os.listdir(os.path.join(DE, 'resource'))):
    if not re.fullmatch(r'\w+_schinese\.txt', f): continue
    t = open(os.path.join(DE, 'resource', f), 'rb').read().decode('utf-16')

    def cambia(m):
        global quedan, puestos
        k, v = m[2].lower().split('[')[0].strip(), m[4]
        n = juego.get(k) or nombres.get(k)
        if not n and k.startswith('cso_') and k.endswith('_kr') or not n and k in juego: n = None
        if not n:                                    # mapas: dejar el nombre propio, que viene entre paréntesis
            p = re.fullmatch(r'\s*(?:[^()"]*[\u3400-\u9fff][^()"]*)\(([A-Za-z0-9][^()"]*)\)\s*', v)
            if p: n = p[1]
        if not n: quedan += bool(CHINO.search(v)); return m[0]
        puestos += 1; return m[1] + m[2] + m[3] + n + m[5]
    t = re.sub(r'(^[ \t]*")([^"\r\n]+)("[ \t]*")((?:[^"\\]|\\.)*)(")', cambia, t, flags=re.M)
    guardar('resource/' + f.lower(), b'\xff\xfe' + t.encode('utf-16-le'))

# 2. Nombres de las armas en el menú de compra
t = open(buscar('addons/luash/moe_buy.lua'), encoding='utf-8').read()
t = re.sub(r'(\{\s*\w+\s*,\s*"([^"]+)"\s*,\s*")([^"]*)(")', lambda m: m[1] + armas.get(m[2], m[3]) + m[4], t)
t = re.sub(r'("csgo_mag7"[^}]*BUY_SHOTGUN)\s*\}', r'\1 ,1}', t)      # a esta le faltaba el último dato
guardar('addons/luash/moe_buy.lua', t.encode())

# 3. Menús hechos en Lua, radio y gestos, y formularios
falta = []
for ruta in ('addons/luash/imgui/mainui_options.lua', 'addons/luash/imgui/clientui_jointeam.lua', 'addons/luash/imgui/mainui_newgame.lua',
             'titles.txt', 'resource/moelogin.res', 'resource/ui/cso_classmenu_ver2.res'):
    b = open(buscar(ruta), 'rb').read(); t = b.decode('utf-8-sig')

    def frase(m):
        s = m[0]
        if not CHINO.search(s): return s
        for k in sorted(frases, key=len, reverse=True):
            if k in s: s = s.replace(k, frases[k])
        if CHINO.search(s): falta.append((ruta, s))
        return s
    if ruta == 'titles.txt': t = '\n'.join(frase([l]) for l in t.split('\n'))
    else: t = '\n'.join(l if l.strip().startswith('--') else re.sub(r'"(?:[^"\\]|\\.)*"', frase, l) for l in t.split('\n'))
    guardar(ruta, (b'\xef\xbb\xbf' if b[:3] == b'\xef\xbb\xbf' else b'') + t.encode())
assert not falta, falta[:20]

# 4. Letra con ñ, tildes, ¿ y ¡
from letra import completar
completar(buscar('resource/font/font.ttf'), '/tmp/letra-es.ttf'); l = open('/tmp/letra-es.ttf', 'rb').read()
for f in ('font.ttf', 'df_gb_y9.ttf'): guardar('resource/font/' + f, l)

# 5. Ajustes de imagen (se siguen pudiendo cambiar en el menú). El suavizado de bordes se agrega con SUAVIZAR=4
AJUSTES = {'gl_anisotropy': '16', 'gl_texturemode': 'GL_LINEAR_MIPMAP_LINEAR', 'fastsprites': '0', 'r_texlru': '1024'}
for f in ('config.cfg', 'config.cfg.bak'):
    t = open(buscar(f), encoding='latin-1').read()
    for k, v in AJUSTES.items():
        t, n = re.subn(rf'^{k} "[^"]*"', f'{k} "{v}"', t, flags=re.M)
        if not n: t = t.replace('exec keyboard.cfg', f'{k} "{v}"\nexec keyboard.cfg', 1)
    guardar(f, t.encode('latin-1'))
if os.environ.get('SUAVIZAR'):
    t = open(buscar('opengl.cfg.bak'), encoding='latin-1').read(); t = re.sub(r'setgl gl_msaa "\d+"', 'setgl gl_msaa "%s"' % os.environ['SUAVIZAR'], t)
    guardar('opengl.cfg', t.encode('latin-1')); guardar('opengl.cfg.bak', t.encode('latin-1'))
print(f'textos del juego: {puestos} en español, {quedan} sin usar siguen como venían')
