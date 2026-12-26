#!/usr/bin/env python3
"""Carpetas valve, cstrike y czero de mentira para probar la app sin archivos de Valve.

Todo lo que sale de aqui lo dibuja este programa: una sala vacia con puntos de
inicio de los dos equipos. No lleva nada de Half-Life ni de Counter-Strike.

uso: datos_prueba.py <carpeta de salida> <codigo de xash3d-fwgs> <codigo de cs16-client>
"""
import math
import re
import struct
import sys
from pathlib import Path


def paleta():
    datos = bytearray()
    for i in range(256):
        if i < 64:
            c = (i * 4,) * 3
        elif i < 128:
            n = i - 64
            c = (60 + n * 3, 50 + n * 2, 30 + n)
        elif i < 192:
            n = i - 128
            c = (30 + n, 60 + n * 2, 90 + n * 2)
        else:
            n = i - 192
            c = (n * 4, 40, 40)
        datos += bytes(min(255, x) for x in c)
    return bytes(datos)


def textura(nombre, base):
    """Un miptex de 64x64 (con sus tres reducciones) y su paleta."""
    lado = 64
    niveles = []
    for paso in range(4):
        n = lado >> paso
        px = bytearray()
        for y in range(n):
            for x in range(n):
                Y, X = y << paso, x << paso
                junta = X % 32 < 2 or (Y + (16 if (X // 32) % 2 else 0)) % 32 < 2
                px.append(base + (8 if junta else 30 + ((X * 7 + Y * 13) % 9)))
        niveles.append(bytes(px))
    cab = struct.calcsize('<16sII4I')
    des, pos = [], cab
    for n in niveles:
        des.append(pos)
        pos += len(n)
    return struct.pack('<16sII4I', nombre.encode(), lado, lado, *des) + b''.join(niveles) + struct.pack('<H', 256) + paleta() + b'\0\0'


def mapa(entidades):
    """BSP version 30: una sala de 1024x1024x256."""
    a, b, z0, z1 = -512, 512, 0, 256
    planos = []

    def plano(eje, d):
        n = [0.0, 0.0, 0.0]
        n[eje] = 1.0
        planos.append(struct.pack('<4fi', *n, float(d), eje))
        return len(planos) - 1

    lados = [(0, a, 0), (0, b, 1), (1, a, 0), (1, b, 1), (2, z0, 0), (2, z1, 1)]
    pl = [plano(e, d) for e, d, _ in lados]

    # nodos del casco 0: la sala es la hoja 1, lo de afuera la 0 (solida)
    nodos = b''
    for i, (eje, d, afuera_al_frente) in enumerate(lados):
        sigue = i + 1 if i < 5 else ~1
        hijos = (~0, sigue) if afuera_al_frente else (sigue, ~0)
        nodos += struct.pack('<i2h3h3hHH', pl[i], *hijos, a, a, z0, b, b, z1, i, 1)

    # cascos 1 a 3: los mismos planos corridos segun el tamano del jugador
    recortes, cabezas = b'', []
    for mx, mz0, mz1 in ((16, 36, 36), (32, 32, 32), (16, 18, 18)):
        ini = len(recortes) // 8
        cabezas.append(ini)
        corr = [(0, a + mx, 0), (0, b - mx, 1), (1, a + mx, 0), (1, b - mx, 1), (2, z0 + mz0, 0), (2, z1 - mz1, 1)]
        for i, (eje, d, afuera_al_frente) in enumerate(corr):
            sigue = ini + i + 1 if i < 5 else -1
            hijos = (-2, sigue) if afuera_al_frente else (sigue, -2)
            recortes += struct.pack('<i2h', plano(eje, d), *hijos)

    vert, aristas, sarist, caras, luz, texinf = [], [(0, 0)], [], b'', b'', b''
    for i, (eje, d, atras) in enumerate(lados):
        o = [k for k in range(3) if k != eje]
        lim = {0: (a, b), 1: (a, b), 2: (z0, z1)}
        esq = []
        for u, v in ((0, 0), (0, 1), (1, 1), (1, 0)):
            p = [0.0] * 3
            p[eje], p[o[0]], p[o[1]] = float(d), float(lim[o[0]][u]), float(lim[o[1]][v])
            esq.append(p)
        # la normal debe salir de (p0-p1)x(p2-p1) y mirar hacia adentro
        quiere = [0.0] * 3
        quiere[eje] = -1.0 if atras else 1.0
        t1 = [esq[0][k] - esq[1][k] for k in range(3)]
        t2 = [esq[2][k] - esq[1][k] for k in range(3)]
        cr = [t1[1] * t2[2] - t1[2] * t2[1], t1[2] * t2[0] - t1[0] * t2[2], t1[0] * t2[1] - t1[1] * t2[0]]
        if sum(x * y for x, y in zip(cr, quiere)) < 0:
            esq.reverse()
        base = len(vert)
        vert += esq
        prim = len(sarist)
        for k in range(4):
            aristas.append((base + k, base + (k + 1) % 4))
            sarist.append(len(aristas) - 1)
        s, t = [0.0] * 3, [0.0] * 3
        s[o[0]], t[o[1]] = 0.25, -0.25
        texinf += struct.pack('<4f4fii', *s, 0.0, *t, 0.0, 0 if eje == 2 else 1, 0)
        ext = [abs(lim[o[k]][1] - lim[o[k]][0]) * 0.25 for k in range(2)]
        nx, ny = (int(math.ceil(e / 16)) + 1 for e in ext)
        caras += struct.pack('<HhihH4Bi', pl[i], atras, prim, 4, i, 0, 255, 255, 255, len(luz))
        for y in range(ny):
            for x in range(nx):
                br = 90 + int(110 * (1 - math.hypot(x / nx - .5, y / ny - .5)))
                luz += bytes((min(255, br), min(255, br), min(255, br - 10)))
    hojas = struct.pack('<ii3h3hHH4B', -2, -1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
    hojas += struct.pack('<ii3h3hHH4B', -1, 0, a, a, z0, b, b, z1, 0, 6, 0, 0, 0, 0)
    tx = [textura('piso', 64), textura('pared', 128)]
    des, pos = [], 4 + 4 * len(tx)
    for m in tx:
        des.append(pos)
        pos += len(m)
    texturas = struct.pack('<i%di' % len(tx), len(tx), *des) + b''.join(tx)
    modelos = struct.pack('<3f3f3f4i3i', a - 1, a - 1, z0 - 1, b + 1, b + 1, z1 + 1, 0, 0, 0, 0, *cabezas, 1, 0, 6)
    trozos = [
        entidades.encode() + b'\0', b''.join(planos), texturas,
        b''.join(struct.pack('<3f', *v) for v in vert), b'\x01', nodos, texinf, caras, luz, recortes, hojas,
        struct.pack('<6H', *range(6)), b''.join(struct.pack('<2H', *e) for e in aristas),
        struct.pack('<%di' % len(sarist), *sarist), modelos]
    cab, cuerpo, pos = struct.pack('<i', 30), b'', 4 + 8 * 15
    for t in trozos:
        relleno = -len(t) % 4
        cab += struct.pack('<ii', pos, len(t))
        cuerpo += t + b'\0' * relleno
        pos += len(t) + relleno
    return cab + cuerpo


def ent(clase, **claves):
    return '{\n"classname" "%s"\n' % clase + ''.join('"%s" "%s"\n' % kv for kv in claves.items()) + '}\n'


def delta(motor):
    """delta.lst: que datos viajan entre servidor y cliente, sacado del codigo del motor."""
    red = (motor / 'engine/common/net_encode.c').read_text(errors='replace')
    tipos = {}
    for f in ('common/entity_state.h', 'common/weaponinfo.h', 'common/q_client.h', 'common/event_args.h'):
        limpio = re.sub(r'//[^\n]*|/\*.*?\*/', '', (motor / f).read_text(errors='replace'), flags=re.S)
        for m in re.finditer(r'struct\s+(\w+)\s*\{(.*?)\n\}', limpio, re.S):
            for linea in m[2].split(';'):
                q = re.match(r'\s*((?:unsigned\s+|const\s+)?\w+)\s+(.+)', linea.strip(), re.S)
                if q:
                    for n in q[2].split(','):
                        tipos[m[1], re.sub(r'\[.*', '', n.strip()).strip('* ')] = (q[1], '[' in n)
    clase = {'float': 'DT_SIGNED | DT_FLOAT, 24, 128.0', 'vec3_t': 'DT_SIGNED | DT_FLOAT, 24, 128.0',
             'int': 'DT_SIGNED | DT_INTEGER, 32, 1.0', 'byte': 'DT_BYTE, 8, 1.0', 'short': 'DT_SIGNED | DT_SHORT, 16, 1.0',
             'qboolean': 'DT_INTEGER, 1, 1.0', 'color24': 'DT_BYTE, 8, 1.0', 'char': 'DT_SIGNED | DT_BYTE, 8, 1.0',
             'unsigned short': 'DT_SHORT, 16, 1.0', 'word': 'DT_SHORT, 16, 1.0', 'string': 'DT_STRING, 1, 1.0'}
    sal = ''
    for tabla, est, nombres in (('cmd_fields', 'usercmd_s', ['usercmd_t']), ('ev_fields', 'event_args_s', ['event_t']),
                                ('wd_fields', 'weapon_data_s', ['weapon_data_t']), ('cd_fields', 'clientdata_s', ['clientdata_t']),
                                ('ent_fields', 'entity_state_s', ['entity_state_t', 'entity_state_player_t', 'custom_entity_state_t'])):
        cuerpo = re.search(tabla + r'\[\] =\s*\{(.*?)\n\};', red, re.S)[1]
        campos = []
        for m in re.finditer(r'_DEF_?\(\s*([^,)]+)', cuerpo):
            n = m[1].strip()
            t, arreglo = tipos.get((est, re.split(r'[\[.]', n)[0]), (None, False))
            if t == 'char' and arreglo:
                t = 'string'
            if t is None or t not in clase or n.startswith('impact_'):
                continue
            campos.append('\tDEFINE_DELTA( %s, %s )' % (n, clase[t]))
        for n in nombres:
            sal += '%s none\n{\n%s\n}\n\n' % (n, ',\n'.join(campos))
    return sal


def numeros():
    """Un dibujo con los numeros del 0 al 9 (como de reloj digital) para el marcador."""
    an, al = 20, 24
    px = bytearray([0] * (an * 10 * al))
    seg = {'a': (4, 2, 16, 5), 'g': (4, 11, 16, 14), 'd': (4, 20, 16, 23), 'f': (3, 3, 6, 13), 'b': (14, 3, 17, 13),
           'e': (3, 12, 6, 22), 'c': (14, 12, 17, 22)}
    for n, que in enumerate(('abcdef', 'bc', 'abged', 'abgcd', 'fgbc', 'afgcd', 'afgedc', 'abc', 'abcdefg', 'abcdfg')):
        for q in que:
            x0, y0, x1, y1 = seg[q]
            for y in range(y0, y1):
                for x in range(x0, x1):
                    px[y * an * 10 + n * an + x] = 255
    gris = b''.join(bytes((i,) * 3) for i in range(256))
    return (b'IDSP' + struct.pack('<iIIi2iiII', 2, 2, 1, 128, an * 10, al, 1, 0, 0) + struct.pack('<H', 256) + gris
            + struct.pack('<I2i2i', 0, 0, 0, an * 10, al) + bytes(px))


SECUENCIAS = [('dummy', 0), ('idle1', 1), ('crouch_idle', 1), ('walk', 3), ('run', 4), ('crouchrun', 11), ('jump', 6),
              ('longjump', 7), ('swim', 28), ('treadwater', 27), ('gut_flinch', 0), ('head_flinch', 0), ('death1', 40)]


def modelo(nombre, mins, maxs, base):
    """MDL version 10: una caja de un solo hueso con textura de ladrillos."""
    lado, cab = 64, 244
    x0, y0, z0 = mins
    x1, y1, z1 = maxs
    caras = [((1, 0, 0), [(x1, y0, z0), (x1, y1, z0), (x1, y0, z1), (x1, y1, z1)]),
             ((-1, 0, 0), [(x0, y1, z0), (x0, y0, z0), (x0, y1, z1), (x0, y0, z1)]),
             ((0, 1, 0), [(x1, y1, z0), (x0, y1, z0), (x1, y1, z1), (x0, y1, z1)]),
             ((0, -1, 0), [(x0, y0, z0), (x1, y0, z0), (x0, y0, z1), (x1, y0, z1)]),
             ((0, 0, 1), [(x0, y0, z1), (x1, y0, z1), (x0, y1, z1), (x1, y1, z1)]),
             ((0, 0, -1), [(x0, y1, z0), (x1, y1, z0), (x0, y0, z0), (x1, y0, z0)])]
    cuerpo = bytearray()

    def pon(datos):
        while len(cuerpo) % 4:
            cuerpo.append(0)
        donde = cab + len(cuerpo)
        cuerpo.extend(datos)
        return donde

    n = len(SECUENCIAS)
    hueso = pon(struct.pack('<32sii6i6f6f', b'Bip01', -1, 0, *([-1] * 6), *([0.0] * 6), *([1.0] * 6)))
    caja = pon(struct.pack('<ii6f', 0, 1, *mins, *maxs))
    agarres = pon(b''.join(struct.pack('<32sii3f9f', b'', 0, 0, x1, 0, (z0 + z1) / 2, *([0.0] * 9)) for _ in range(4)))
    anim = pon(struct.pack('<6H', *([0] * 6)))
    secs = pon(b''.join(struct.pack('<32sfiii2ii2iii3f2i6f2i2i2f2fi5i', nom.encode(), 30.0, 1, act, 1, 0, 0, 2, 0, 0, 0, 0,
                                    0, 0, 0, 0, 0, *mins, *maxs, 1, anim, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0)
                        for nom, act in SECUENCIAS))
    grupo = pon(struct.pack('<32s64sii', b'default', b'', 0, 0))
    vinfo = pon(bytes(24))
    ninfo = pon(bytes(6))
    verts = pon(b''.join(struct.pack('<3f', *v) for _, vs in caras for v in vs))
    norms = pon(b''.join(struct.pack('<3f', *nv) for nv, _ in caras))
    ordenes = b''
    for c in range(6):
        ordenes += struct.pack('<h', 4)
        for i, (u, v) in enumerate(((0, 63), (63, 63), (0, 0), (63, 0))):
            ordenes += struct.pack('<4h', c * 4 + i, c, u, v)
    tris = pon(ordenes + struct.pack('<h', 0))
    malla = pon(struct.pack('<5i', 12, tris, 0, 6, norms))
    radio = max(abs(x) for x in (*mins, *maxs)) * 1.8
    sub = pon(struct.pack('<64sif10i', b'caja', 0, radio, 1, malla, 24, vinfo, verts, 6, ninfo, norms, 0, 0))
    parte = pon(struct.pack('<64siii', b'cuerpo', 1, 1, sub))
    piel = pon(struct.pack('<h', 0))
    tex = pon(bytes(80))
    pixeles = textura('t', base)[40:40 + lado * lado]
    dibujo = pon(pixeles + paleta())
    cuerpo[tex - cab:tex - cab + 80] = struct.pack('<64s4i', b'caja.bmp', 0, lado, lado, dibujo)
    while len(cuerpo) % 4:
        cuerpo.append(0)
    cabeza = struct.pack('<4si64si15fi10i6i4i4i2i', b'IDST', 10, nombre.encode()[-63:], cab + len(cuerpo), 0, 0, z1 * 0.8,
                         *mins, *maxs, *mins, *maxs, 0, 1, hueso, 0, 0, 1, caja, n, secs, 1, grupo, 1, tex, dibujo,
                         1, 1, piel, 1, parte, 4, agarres, 0, 0, 0, 0, 0, 0)
    assert len(cabeza) == cab
    return cabeza + bytes(cuerpo)


def lista_de_archivos(codigo):
    """Que modelos y dibujos pide el juego, leidos de su propio codigo."""
    pide = set()
    for sub in ('cl_dll', '3rdparty/ReGameDLL_CS/regamedll', '3rdparty/mainui_cpp'):
        for f in (codigo / sub).rglob('*'):
            if f.suffix in ('.cpp', '.h', '.c'):
                pide |= set(re.findall(r'"((?:models|sprites)/[A-Za-z0-9_/.-]+\.(?:mdl|spr))"', f.read_text(errors='replace')))
    for quien in ('arctic', 'gign', 'gsg9', 'guerilla', 'leet', 'sas', 'terror', 'urban', 'vip', 'militia', 'spetsnaz'):
        pide.add('models/player/%s/%s.mdl' % (quien, quien))
    return sorted(pide)


LIBLIST = '''game "%s"
version "1.6"
secure "1"
type "%s"
cldll "1"
nomodels "1"
mpentity "info_player_start"
gamedll "%s"
edicts "1800"
'''


def main():
    sal = Path(sys.argv[1])
    ents = ent('worldspawn', mapversion='220', skyname='')
    for i in range(6):
        ents += ent('info_player_start', origin='%d %d 40' % (-380 + 150 * i, 420), angles='0 270 0')
        ents += ent('info_player_deathmatch', origin='%d %d 40' % (-380 + 150 * i, -420), angles='0 90 0')
    bsp = mapa(ents)
    # los tres casos raros que hay en internet: con Metamod, con mp.dll y sin fallback_dir
    juegos = {'valve': ('Half-Life', 'singleplayer_only', r'dlls\hl.dll'),
              'cstrike': ('Counter-Strike', 'multiplayer_only', r'addons\metamod\dlls\metamod.dll'),
              'czero': ('Condition Zero', 'multiplayer_only', r'dlls\mp.dll')}
    for nom, datos in juegos.items():
        d = sal / nom
        (d / 'maps').mkdir(parents=True, exist_ok=True)
        (d / 'liblist.gam').write_text(LIBLIST % datos)
        if nom != 'valve':
            (d / 'maps' / 'sala.bsp').write_bytes(bsp)
    (sal / 'valve' / 'gfx').mkdir(exist_ok=True)
    # lo unico que el motor exige para encender: el dibujo de las letras (aqui, en blanco)
    (sal / 'valve' / 'gfx' / 'conchars').write_bytes(bytes(128 * 128))
    (sal / 'valve' / 'sprites').mkdir(exist_ok=True)
    (sal / 'valve' / 'sprites' / 'prueba.spr').write_bytes(numeros())
    # la mira del francotirador: cuatro esquinas negras con un cuarto de circulo transparente
    for nom, cx, cy in (('scope_arc_nw', 63, 63), ('scope_arc_ne', 0, 63), ('scope_arc', 0, 0), ('scope_arc_sw', 63, 0)):
        px = b''.join(bytes((0, 0, 0, 0 if math.hypot(x - cx, y - cy) < 62 else 255)) for y in range(64) for x in range(64))
        (sal / 'valve' / 'sprites' / (nom + '.tga')).write_bytes(struct.pack('<3B2HB4H2B', 0, 0, 2, 0, 0, 0, 0, 0, 64, 64, 32, 0x28) + px)
    filas = [('number_%d' % n, n * 20, 20) for n in range(10)]
    filas += [(n, 160, 20) for n in ('bucket1', 'cross', 'd_headshot', 'd_skull', 'dmg_bio', 'selection', 'stopwatch',
                                     'title_half', 'title_life', 'dollar', 'suit_full', 'suit_empty', 'item_battery')]
    filas = ['%s %d prueba %d 0 %d 24' % (n, r, x, a) for r in (320, 640) for n, x, a in filas]
    (sal / 'valve' / 'sprites' / 'hud.txt').write_text('%d\n%s\n' % (len(filas), '\n'.join(filas)))
    (sal / 'valve' / 'delta.lst').write_text(delta(Path(sys.argv[2])))
    # como el de verdad: primero los ajustes y despues lo que se pidio al abrir (+map, +maxplayers...)
    (sal / 'valve' / 'valve.rc').write_text('exec config.cfg\nexec autoexec.cfg\nstuffcmds\n')
    for nom in lista_de_archivos(Path(sys.argv[3])):
        f = sal / 'cstrike' / nom
        f.parent.mkdir(parents=True, exist_ok=True)
        if nom.endswith('.spr'):
            f.write_bytes(numeros())
        elif '/player' in nom:
            f.write_bytes(modelo(nom, (-12, -12, -36), (12, 12, 36), 192))
        elif '/v_' in nom:
            f.write_bytes(modelo(nom, (10, -9, -12), (34, -4, -6), 64))
        else:
            f.write_bytes(modelo(nom, (-3, -1, -1), (3, 1, 1), 64))


main()
