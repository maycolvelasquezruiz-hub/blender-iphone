"""Completa la letra del juego para el español.

La letra original no trae ñ, ¿, ¡ ni mayúsculas con tilde, y las vocales con tilde
ocupan el doble de ancho. Aquí se arman con las piezas de esa misma letra, así el
diseño no cambia."""
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.transformPen import TransformPen
from fontTools.ttLib import TTFont

ANCHO = 512


def completar(entra, sale):
    t = TTFont(entra); c = t.getBestCmap(); gs = t.getGlyphSet(); g = t['glyf']

    def partes(nombre):
        """Cada trazo de una letra por separado, con su caja."""
        p = DecomposingRecordingPen(gs); gs[nombre].draw(p); r, act = [], []
        for op, a in p.value:
            act.append((op, a))
            if op in ('closePath', 'endPath'):
                ps = [q for o, x in act for q in x if q]
                r.append((act, min(q[0] for q in ps), min(q[1] for q in ps), max(q[0] for q in ps), max(q[1] for q in ps))); act = []
        return r

    L = {ch: partes(c[ord(ch)]) for ch in 'aeiounAEIOUNcC?!~-,<>'}
    aguda = max(partes('aacute'), key=lambda q: q[2])          # el trazo más alto de la á
    puntos = [q for q in partes('dieresis')]
    sin_punto = [min(L['i'], key=lambda q: q[2])]

    def caja(ps): return min(q[1] for q in ps), min(q[2] for q in ps), max(q[3] for q in ps), max(q[4] for q in ps)

    def letra(cod, nombre, piezas):
        pen = TTGlyphPen(None)
        for ps, m in piezas:
            for act, *_ in ps:
                tp = TransformPen(pen, m)
                for op, a in act: getattr(tp, op)(*a)
        q = pen.glyph(); g[nombre] = q; q.recalcBounds(g)
        t['hmtx'][nombre] = (ANCHO, q.xMin); t['vmtx'][nombre] = (1024, 880 - q.yMax)
        for tabla in t['cmap'].tables:
            if tabla.isUnicode(): tabla.cmap[cod] = nombre

    def en(ps, x0, y0, x1, y1):
        a, b, c_, d = caja(ps); sx, sy = (x1 - x0) / (c_ - a), (y1 - y0) / (d - b)
        return ps, (sx, 0, 0, sy, x0 - a * sx, y0 - b * sy)
    igual = (1, 0, 0, 1, 0, 0)
    ALTA = .80                                                     # la mayúscula baja un poco para que quepa la tilde
    for ch, may in zip('aeiou', 'AEIOU'):
        base = sin_punto if ch == 'i' else L[ch]; x0, _, x1, _ = caja(base); m = (x0 + x1) / 2
        letra(ord('áéíóú'['aeiou'.index(ch)]), 'es' + ch + 'aguda', [(base, igual), en([aguda], m - 92, 560, m + 128, 752)])
        X0, _, X1, _ = caja(L[may]); M = (X0 + X1) / 2
        letra(ord('ÁÉÍÓÚ'['aeiou'.index(ch)]), 'es' + may + 'aguda', [(L[may], (1, 0, 0, ALTA, 0, 0)), en([aguda], M - 92, 672, M + 128, 850)])
    letra(ord('ü'), 'esudieresis', [(L['u'], igual), en(puntos, 101, 585, 411, 712)])
    letra(ord('Ü'), 'esUdieresis', [(L['U'], (1, 0, 0, ALTA, 0, 0)), en(puntos, 101, 690, 411, 815)])
    letra(ord('ñ'), 'esntilde', [(L['n'], igual), en(L['~'], 74, 575, 438, 722)])
    letra(ord('Ñ'), 'esNtilde', [(L['N'], (1, 0, 0, ALTA, 0, 0)), en(L['~'], 74, 680, 438, 826)])
    for ch, n, v in (('?', 'interrogacion', '¿'), ('!', 'exclamacion', '¡')):
        a, b, c_, d = caja(L[ch]); letra(ord(v), 'es' + n, [(L[ch], (-1, 0, 0, -1, ANCHO, d - 140))])
    for ch, v, n in (('a', 'ª', 'fem'), ('o', 'º', 'masc')):
        letra(ord(v), 'es' + n, [en(L[ch], 100, 430, 412, 755)])
    letra(ord('–'), 'esraya', [en(L['-'], 0, 303, 512, 437)])
    for ch, v, n in (('<', '«', 'abre'), ('>', '»', 'cierra')):
        letra(ord(v), 'es' + n, [en(L[ch], 20, 120, 250, 560), en(L[ch], 262, 120, 492, 560)])
    letra(ord('ç'), 'esccedilla', [(L['c'], igual), en(L[','], 170, -144, 330, 20)])
    letra(ord('Ç'), 'esCcedilla', [(L['C'], igual), en(L[','], 170, -144, 330, 20)])
    t.save(sale)


if __name__ == '__main__':
    import sys
    completar(sys.argv[1], sys.argv[2])
