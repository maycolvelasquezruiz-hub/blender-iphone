"""Pone en español los textos que CSMoE trae escritos en chino dentro del programa.

- Si el texto en español cabe en el sitio del chino, se escribe ahí mismo.
- Si es más largo, se guarda en el hueco libre del principio del archivo y se
  cambia la dirección en cada instrucción o puntero que lo usa.
- Los que el programa copia por partes no se pueden mover: van en su sitio y con
  el mismo tamaño.

Si algo no coincide con lo esperado, se detiene en vez de dañar la app."""
import array, re, struct

HUECO, FIN_HUECO = 0x2000, 0x69a0

# Textos de seis letras que el programa arma con números: (dónde, chino, español)
ARMADOS = [((0x23e5ec, 0x23e5f8), '助攻', 'Ayudas'), ((0x23e610, 0x23e604), '感染', 'Infec.'),
           ((0x23e620, 0x23e62c), '杀敌', 'Bajas'), ((0x271e1c, 0x271e10), '死亡', 'MUERTO'),
           ((0x271e4c, 0x271e40), '炸弹', 'BOMBA'), ((0x271e94, 0x271e88), '英雄', 'Héroe'),
           ((0x271ec0, 0x271eb4), '僵尸', 'Zombi'), ((0x271f84, 0x271f78), '杀敌', 'Bajas'),
           ((0x271fc0, 0x271fcc), '死亡', 'Muerte'), ((0x272000, 0x27200c), '延迟', 'Ping'),
           ((0x2aa844, 0x2aa838), '满级', 'Máx.'), ((0x2aa8b4, 0x2aa8a8), '满级', 'Máx.'),
           ((0x2aaa1c, 0x2aaa10), '满级', 'Máx.')]
# Final de los textos copiados por partes: (dónde, registro de 2 o 4 letras, antes, después)
FINALES = [(0x23e5d4, b'\xb0\0', b'\0\0'), (0x23e908, b'\xb0\0', b'\0\0'), (0xafb698, b'\x95\0', b' \0'),
           (0xaf9dc4, b'\x8e\xe6\x89\x8b', b'    '), (0xaf9f70, b'\x8e\xe6\x89\x8b', b'    '),
           (0xafa120, b'\x8e\xe6\x89\x8b', b'    '), (0xafa2cc, b'\x8e\xe6\x89\x8b', b'    '),
           (0x1043f14, b'\xef\xbc\x9a\n', b'   \n')]
# Copiados por partes: texto exacto, con espacios al final hasta llenar su tamaño
FIJOS = {'人类胜利': 'Gana: humano', '僵尸胜利': 'Gana: zombis', '终极猎手': 'Supremo', '时空猎手': 'Del tiempo',
         '圣拳猎手': 'Sagrado', '救赎猎手': 'Redentor', '，更新内容：\n': '. Novedades:      \n'}
CON_CEROS = {'杀敌数', 'T阵营 胜利', 'CT阵营 胜利', '人类胜利', '击毙僵尸', '僵尸选择', '开始进化',
             '病毒散布中，僵尸被致命击杀后依旧能够复活', '病毒已驱散，僵尸被致命击败后无法再次复活',
             '您已被感染，可在[变异阶段]使用[E]键变成僵尸', '感知到周围存在生化病毒感染体！'}


def secciones(d):
    n, o, r = struct.unpack_from('<I', d, 16)[0], 32, {}
    for _ in range(n):
        c, s = struct.unpack_from('<II', d, o)
        if c == 0x19:
            for k in range(struct.unpack_from('<I', d, o + 64)[0]):
                q = o + 72 + 80 * k
                sec = bytes(d[q:q + 16]).rstrip(b'\0').decode(); seg = bytes(d[q + 16:q + 32]).rstrip(b'\0').decode()
                r[seg, sec] = struct.unpack_from('<QQI', d, q + 32)
        o += s
    return r, o


def inmediato(d, o, antes, despues):
    """Cambia el valor de un mov (2 letras) o mov+movk (4 letras) comprobando el anterior."""
    x = struct.unpack_from('<I', d, o)[0]; reg = x & 31
    assert x & 0xFFE00000 == 0x52800000 and x >> 5 & 0xFFFF == int.from_bytes(antes[:2], 'little'), hex(o)
    struct.pack_into('<I', d, o, x & ~(0xFFFF << 5) | int.from_bytes(despues[:2], 'little') << 5)
    if len(antes) == 4:
        for p in range(o + 4, o + 24, 4):
            x = struct.unpack_from('<I', d, p)[0]
            if x & 0xFFE0001F == 0x72A00000 | reg:
                assert x >> 5 & 0xFFFF == int.from_bytes(antes[2:], 'little'), hex(p)
                struct.pack_into('<I', d, p, x & ~(0xFFFF << 5) | int.from_bytes(despues[2:], 'little') << 5); return
        raise AssertionError(hex(o))


def poner(d, textos):
    sec, fin = secciones(d); BASE = 0x100000000
    assert fin < HUECO and not any(d[HUECO:FIN_HUECO]), 'el hueco no está libre'
    ta, tt, to = sec['__TEXT', '__text']
    # 1. Dónde está cada texto
    sitio = {}
    ca, ct, co = sec['__TEXT', '__cstring']; ka, kt, ko = sec['__TEXT', '__const']
    for zh, es in textos['u8'].items():
        b = zh.encode() + b'\0'; hay = 0
        for a0, a1 in ((co, co + ct), (ko, ko + kt)):
            p = d.find(b'\0' + b, a0 - 1, a1)
            while p >= 0:
                sitio[p + 1] = (zh, es, 'u8'); hay += 1; p = d.find(b'\0' + b, p + 1, a1)
        assert hay, 'no está: ' + zh
    for zh, es in textos['w'].items():
        b = zh.encode('utf-32-le') + b'\0' * 4; p = d.find(b, ko, ko + kt); hay = 0
        otros = [k[:-len(zh)].encode('utf-32-le') for k in textos['w'] if k != zh and k.endswith(zh)]
        while p >= 0:
            if p % 4 == 0 and not any(d[p - len(x):p] == x for x in otros): sitio[p] = (zh, es, 'w'); hay += 1
            p = d.find(b, p + 4, ko + kt)
        assert hay, 'no está: ' + zh
    # 2. Quién usa cada texto
    pags = {o & ~0xFFF for o in sitio}; w = array.array('I'); w.frombytes(bytes(d[to:to + tt]))
    usos, parte = {}, set()
    for i, x in enumerate(w):
        if x & 0x9F000000 != 0x90000000: continue
        im = (x >> 5 & 0x7FFFF) << 2 | x >> 29 & 3
        if im & 1 << 20: im -= 1 << 21
        pg = ((to + 4 * i) & ~0xFFF) + (im << 12)
        if pg not in pags: continue
        r = x & 31
        for j in range(i + 1, min(i + 60, len(w))):
            y = w[j]
            if y & 0xFFC00000 == 0x91000000 and y >> 5 & 31 == r:
                t = pg + (y >> 10 & 0xFFF)
                if t in sitio:
                    usos.setdefault(t, []).append((i, j))
                    s = y & 31
                    for z in w[j + 1:j + 14]:          # ¿lo copia por partes?
                        if z >> 5 & 31 == s and (z & 0x3B000000 in (0x39000000, 0x38000000) and z >> 22 & 3 or z & 0x3A000000 == 0x28000000 and z >> 22 & 1):
                            parte.add(t); break
                        if z & 0xFC000000 in (0x94000000, 0x14000000) or z & 31 == s and z & 0x3B000000 != 0x39000000: break
                break
            if y & 0x3B000000 == 0x39000000 and y >> 5 & 31 == r:
                e = y >> 30 & 3
                t = pg + ((y >> 10 & 0xFFF) << e)
                if t in sitio: usos.setdefault(t, []); parte.add(t)
                break
            if y & 31 == r and y & 0x9F000000 == 0x90000000: break
    da = sec['__DATA', '__got'][2]; z = sec['__DATA', '__data']; q = array.array('Q'); q.frombytes(bytes(d[da:z[2] + z[1]]))
    punt = {}
    for k, v in enumerate(q):
        if BASE <= v < BASE + 0x2000000 and v - BASE in sitio: punt.setdefault(v - BASE, []).append(da + 8 * k)
    # 3. Escribir
    libre = HUECO; cuenta = [0, 0, 0]
    for o, (zh, es, tipo) in sorted(sitio.items()):
        cod, nul = (('utf-8', 1), ('utf-32-le', 4))[tipo == 'w']; viejo = zh.encode(cod); L = len(viejo)
        if o in parte:
            es = FIJOS.get(zh, es); n = es.encode(); assert len(n) <= L, (zh, es, len(n), L)
            d[o:o + L] = n.ljust(L, b'\0' if zh in CON_CEROS else b' '); cuenta[2] += 1; continue
        n = es.encode(cod)
        if len(n) <= L:
            relleno = b'\0'
            for i, j in usos.get(o, []):               # el largo va escrito aparte: se completa con espacios
                if any(y & 0xFFE0001F == 0x52800002 and y >> 5 & 0xFFFF == L for y in w[j + 1:j + 4]): relleno = b' '
            d[o:o + L] = n.ljust(L, relleno); cuenta[0] += 1; continue
        if not usos.get(o) and not punt.get(o):        # casilla de tamaño fijo: caben ceros detrás
            assert not any(d[o + L:o + len(n) + nul]), 'sin dueño: ' + zh
            d[o:o + len(n)] = n; cuenta[0] += 1; continue
        libre = libre + nul - 1 & ~(nul - 1); assert libre + len(n) + nul <= FIN_HUECO, 'no hay sitio'
        d[libre:libre + len(n)] = n
        for i, j in usos.get(o, []):
            pc = to + 4 * i; im = (libre >> 12) - (pc >> 12) & 0x1FFFFF
            struct.pack_into('<I', d, pc, w[i] & 0x9F00001F | (im & 3) << 29 | im >> 2 << 5)
            struct.pack_into('<I', d, to + 4 * j, w[j] & 0xFFC003FF | (libre & 0xFFF) << 10)
        for p in punt.get(o, []): struct.pack_into('<Q', d, p, BASE + libre)
        libre += len(n) + nul; cuenta[1] += 1
    for (a, b), zh, es in ARMADOS:
        v = zh.encode() + b'\0'; n = es.encode(); assert len(n) <= 6; n = n.ljust(7, b'\0')
        inmediato(d, a if a else b, v[:4], n[:4]) if struct.unpack_from('<I', d, a)[0] >> 5 & 0xFFFF == int.from_bytes(v[:2], 'little') else inmediato(d, b, v[:4], n[:4])
        for s in (a, b):
            if struct.unpack_from('<I', d, s)[0] >> 5 & 0xFFFF == int.from_bytes(v[3:5], 'little') and (s, 1): inmediato(d, s, v[3:7], n[3:7]); break
    for o, antes, despues in FINALES: inmediato(d, o, antes, despues)
    print(f'textos de la app: {cuenta[0]} en su sitio, {cuenta[1]} movidos, {cuenta[2]} por partes; hueco usado {libre - HUECO} de {FIN_HUECO - HUECO}')


if __name__ == '__main__':
    import json, sys
    d = bytearray(open(sys.argv[1], 'rb').read()); poner(d, json.load(open(sys.argv[2], encoding='utf-8'))); open(sys.argv[3], 'wb').write(d)
