# SPDX-License-Identifier: GPL-2.0-or-later
"""Muebles, objetos y cuartos hechos aquí mismo, con medidas reales. Todos miran hacia -Y y se apoyan en z = 0."""
import math

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector

COLORES = {
    "blanco": (.86, .85, .82), "negro": (.022, .022, .025), "gris": (.30, .30, .31), "gris_claro": (.58, .58, .58), "gris_oscuro": (.09, .09, .10),
    "rojo": (.52, .03, .03), "vino": (.20, .015, .03), "rosado": (.80, .36, .42), "naranja": (.78, .24, .04), "amarillo": (.80, .56, .07),
    "dorado": (.62, .42, .13), "beige": (.62, .52, .39), "crema": (.80, .73, .60), "marron": (.17, .085, .04), "madera": (.36, .19, .09),
    "madera_clara": (.58, .38, .21), "madera_oscura": (.10, .05, .027), "verde": (.07, .25, .09), "verde_oscuro": (.03, .09, .05), "oliva": (.20, .21, .08),
    "celeste": (.36, .60, .78), "azul": (.04, .12, .40), "azul_marino": (.015, .03, .10), "turquesa": (.05, .45, .44), "morado": (.20, .06, .33),
    "lila": (.52, .40, .68), "metal": (.55, .55, .56), "piel": (.55, .36, .26),
}


def color(c, si_no="gris"):
    """Un color por nombre («rojo», «madera clara») o «#rrggbb»."""
    if isinstance(c, (tuple, list)) and len(c) >= 3:
        return tuple(float(x) for x in c[:3])
    t = str(c or "").strip().lower()
    if t.startswith("#") and len(t) == 7:
        try:
            return tuple((int(t[i:i + 2], 16) / 255) ** 2.2 for i in (1, 3, 5))
        except ValueError:
            pass
    t = t.translate(str.maketrans("áéíóúñ", "aeioun")).replace(" ", "_").replace("-", "_")
    for k in (t, t.rstrip("s"), t[:-1] + "o" if t.endswith("a") else t, t.replace("cafe", "marron"), t.replace("rosa", "rosado"), t.replace("plomo", "gris")):
        if k in COLORES:
            return COLORES[k]
    for k in sorted(COLORES, key=len, reverse=True):
        if k in t:
            return COLORES[k]
    return COLORES.get(si_no, COLORES["gris"])


def material(nombre, col, rugo=.6, metal=0.0, alfa=1.0, luz=0.0):
    """Un material sencillo; si ya existe uno igual, usa ese."""
    clave = "%s %s" % (nombre, "".join("%02x" % int(max(0, min(1, x)) ** (1 / 2.2) * 255) for x in col))
    m = bpy.data.materials.get(clave)
    if m is not None:
        return m
    m = bpy.data.materials.new(clave)
    if m.node_tree is None:
        m.use_nodes = True
    p = next((n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED"), None)
    if p is not None:
        p.inputs["Base Color"].default_value = (*col, 1)
        p.inputs["Roughness"].default_value = rugo
        p.inputs["Metallic"].default_value = metal
        p.inputs["Alpha"].default_value = alfa
        if luz:
            p.inputs["Emission Color"].default_value = (*col, 1)
            p.inputs["Emission Strength"].default_value = luz
    m.diffuse_color, m.roughness, m.metallic = (*col, alfa), rugo, metal
    if alfa < 1:
        m.surface_render_method = "BLENDED"
    return m


class Taller:
    """Junta piezas simples en una sola malla."""

    def __init__(self):
        self.bm, self.mats = bmesh.new(), []

    def _mat(self, m):
        if m not in self.mats:
            self.mats.append(m)
        return self.mats.index(m)

    def _cerrar(self, caras, m, liso=True):
        i = self._mat(m)
        for f in caras:
            f.material_index, f.smooth = i, liso

    def caja(self, centro, tam, m, bisel=.008, pasos=2, giro=None, blando=0.0):
        """Una caja con los bordes redondeados. blando: la hincha un poco, como un cojín."""
        v = self._cubo(6 if blando else 1)
        for a in v:
            n = a.co * 2
            a.co = Vector([n[i] * tam[i] / 2 for i in range(3)])
            for i in range(3):
                if blando and abs(n[i]) > .999:
                    a.co[i] += math.copysign(blando * (1 - n[(i + 1) % 3] ** 2) * (1 - n[(i + 2) % 3] ** 2), n[i])
        if bisel:
            for f in {f for a in v for f in a.link_faces}:
                f.normal_update()
            e = [x for x in {x for a in v for x in a.link_edges} if x.calc_face_angle(0) > .6]
            s = bmesh.ops.bevel(self.bm, geom=e, offset=min(bisel, min(tam) * .45), segments=pasos, profile=.5, affect="EDGES")
            v = self._isla(s["verts"][0])
        M = Matrix.Translation(centro) @ (giro.to_4x4() if giro is not None else Matrix())
        bmesh.ops.transform(self.bm, matrix=M, verts=v)
        self._cerrar({f for a in v for f in a.link_faces}, m)
        return v

    def _cubo(self, n):
        """Un cubo de lado 1 con cada cara partida en n × n."""
        puntos = {}

        def punto(*c):
            if c not in puntos:
                puntos[c] = self.bm.verts.new([x / n - .5 for x in c])
            return puntos[c]
        for eje in range(3):
            for tope in (0, n):
                for i in range(n):
                    for j in range(n):
                        q = []
                        for a, b in ((i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)):
                            c = [0, 0, 0]
                            c[eje], c[(eje + 1) % 3], c[(eje + 2) % 3] = tope, a, b
                            q.append(punto(*c))
                        self.bm.faces.new(q if tope else q[::-1])
        return list(puntos.values())

    def _isla(self, v0):
        out, pila = {v0}, [v0]
        while pila:
            for e in pila.pop().link_edges:
                for o in e.verts:
                    if o not in out:
                        out.add(o)
                        pila.append(o)
        return list(out)

    def torno(self, perfil, m, centro=(0, 0, 0), lados=32, giro=None):
        """Gira un perfil [(radio, altura)] alrededor de Z: vasos, platos, patas."""
        aros = []
        for r, z in perfil:
            if r < 1e-5:
                aros.append([self.bm.verts.new((0, 0, z))])
            else:
                aros.append([self.bm.verts.new((r * math.cos(2 * math.pi * i / lados), r * math.sin(2 * math.pi * i / lados), z)) for i in range(lados)])
        caras = []
        for a, b in zip(aros, aros[1:]):
            for i in range(lados):
                j = (i + 1) % lados
                q = [a[0]] if len(a) == 1 else [a[i], a[j]]
                q += [b[0]] if len(b) == 1 else [b[j], b[i]]
                if len(q) > 2:
                    caras.append(self.bm.faces.new(q))
        v = [x for a in aros for x in a]
        bmesh.ops.transform(self.bm, matrix=Matrix.Translation(centro) @ (giro.to_4x4() if giro is not None else Matrix()), verts=v)
        self._cerrar(caras, m)
        return v

    def cilindro(self, p, r, h, m, lados=24, giro=None, bisel=.004):
        b = min(bisel, r * .4, h * .4)
        return self.torno([(0, 0), (r - b, 0), (r, b), (r, h - b), (r - b, h), (0, h)], m, p, lados, giro)

    def tubo(self, puntos, r, m, lados=12, cerrar=True):
        """Un tubo que pasa por varios puntos: asas, patas curvas."""
        P = [Vector(p) for p in puntos]
        aros, ref = [], None
        for i, p in enumerate(P):
            t = (P[min(i + 1, len(P) - 1)] - P[max(i - 1, 0)]).normalized()
            n = t.orthogonal().normalized() if ref is None else (ref - t * ref.dot(t)).normalized()
            ref = n
            b = t.cross(n)
            rr = r[i] if isinstance(r, (list, tuple)) else r
            aros.append([self.bm.verts.new(p + (n * math.cos(2 * math.pi * k / lados) + b * math.sin(2 * math.pi * k / lados)) * rr) for k in range(lados)])
        caras = [self.bm.faces.new((a[k], a[(k + 1) % lados], b[(k + 1) % lados], b[k])) for a, b in zip(aros, aros[1:]) for k in range(lados)]
        if cerrar:
            caras += [self.bm.faces.new(aros[0][::-1]), self.bm.faces.new(aros[-1])]
        self._cerrar(caras, m)

    def plancha(self, esquinas, m):
        f = self.bm.faces.new([self.bm.verts.new(p) for p in esquinas])
        self._cerrar([f], m, False)
        return f

    def objeto(self, nombre):
        bmesh.ops.recalc_face_normals(self.bm, faces=self.bm.faces)
        me = bpy.data.meshes.new(nombre)
        self.bm.to_mesh(me)
        self.bm.free()
        for m in self.mats:
            me.materials.append(m)
        # Bordes marcados y superficies lisas, sin modificadores.
        ang = math.radians(38)
        bm = bmesh.new()
        bm.from_mesh(me)
        for e in bm.edges:
            e.smooth = not (len(e.link_faces) == 2 and e.calc_face_angle(0) > ang)
        bm.to_mesh(me)
        bm.free()
        return bpy.data.objects.new(nombre, me)


# ------------------------------------------------------------------ cada cosa: (función, medidas de fábrica, color)
def _mad(c):
    return material("Madera", c, .5)


def _tela(c):
    return material("Tela", c, .92)


def _metal(c=(.5, .5, .52)):
    return material("Metal", c, .28, 1.0)


def _patas(t, w, d, h, r, m, dentro=.05, abre=0.0):
    for x in (-1, 1):
        for y in (-1, 1):
            a = Vector((x * (w / 2 - dentro), y * (d / 2 - dentro), h))
            t.tubo([a, a + Vector((x * abre, y * abre, -h))], [r * 1.1, r * .8], m)


def mesa(t, c, w=1.2, d=.75, h=.75):
    m = _mad(c)
    t.caja((0, 0, h - .018), (w, d, .036), m, .006)
    t.caja((0, 0, h - .075), (w - .16, d - .16, .08), m, .003)
    for x in (-1, 1):
        for y in (-1, 1):
            t.caja((x * (w / 2 - .07), y * (d / 2 - .07), (h - .036) / 2), (.055, .055, h - .036), m, .005)


def mesa_redonda(t, c, w=.9, d=.9, h=.75):
    m = _mad(c)
    t.cilindro((0, 0, h - .034), w / 2, .034, m, 64, bisel=.008)
    t.torno([(0, .02), (.24, .02), (.25, .035), (.09, .07), (.045, .14), (.038, h * .55), (.06, h - .08), (.16, h - .034), (0, h - .034)], m, lados=40)
    t.cilindro((0, 0, 0), .25, .022, m, 40)


def mesa_centro(t, c, w=1.0, d=.55, h=.40):
    m = _mad(c)
    t.caja((0, 0, h - .02), (w, d, .04), m, .008)
    t.caja((0, 0, .13), (w - .12, d - .12, .022), m, .004)
    for x in (-1, 1):
        for y in (-1, 1):
            t.caja((x * (w / 2 - .05), y * (d / 2 - .05), (h - .04) / 2), (.045, .045, h - .04), m, .004)


def escritorio(t, c, w=1.3, d=.62, h=.75):
    m, k = _mad(c), _metal()
    t.caja((0, 0, h - .018), (w, d, .036), m, .005)
    t.caja((w / 2 - .22, 0, h - .036 - .26), (.40, d - .08, .52), m, .004)
    for i in range(3):
        z = h - .036 - .09 - i * .17
        t.caja((w / 2 - .22, -(d - .08) / 2 - .006, z), (.38, .016, .155), m, .003)
        t.caja((w / 2 - .22, -(d - .08) / 2 - .022, z), (.10, .012, .012), k, .003)
    for y in (-1, 1):
        t.caja((-w / 2 + .05, y * (d / 2 - .05), (h - .036) / 2), (.05, .05, h - .036), m, .004)


def silla(t, c, w=.44, d=.44, h=.45):
    m = _mad(c)
    t.caja((0, 0, h - .015), (w, d, .03), m, .01, blando=0)
    for x in (-1, 1):
        t.caja((x * (w / 2 - .035), -d / 2 + .035, (h - .03) / 2), (.034, .034, h - .03), m, .005)
        t.tubo([(x * (w / 2 - .035), d / 2 + .03, 0), (x * (w / 2 - .035), d / 2 - .025, h * .8), (x * (w / 2 - .035), d / 2 - .015, h + .02), (x * (w / 2 - .035), d / 2 + .055, h + .45)], .017, m)
        t.caja((x * (w / 2 - .035), 0, h * .45), (.018, d - .05, .026), m, .004)
    for z in (.20, .30, .41):
        y = d / 2 - .015 + .07 * z / .45
        t.caja((0, y, h + z), (w - .08, .016, .062), m, .006, giro=Matrix.Rotation(-.15, 3, "X"))
    t.caja((0, -d / 2 + .035, h - .06), (w - .08, .018, .045), m, .003)


def taburete(t, c, w=.34, d=.34, h=.46):
    m = _mad(c)
    t.cilindro((0, 0, h - .035), w / 2, .035, m, 40, bisel=.01)
    _patas(t, w, d, h - .03, .015, m, .07, .045)
    t.tubo([(.13 * math.cos(a), .13 * math.sin(a), .18) for a in [i * math.pi / 12 for i in range(25)]], .009, m)


def _acolchado(t, c, w, d, h, cojines, brazo, respaldo):
    m, m2, p = _tela(c), _tela(tuple(min(1, x * 1.10 + .004) for x in c)), _mad(COLORES["madera_oscura"])
    base = h - .15
    t.caja((0, 0, .09 + (base - .09) / 2), (w, d, base - .09), m, .025, 3)
    dentro = w - 2 * brazo
    fondo = d - .20
    for i in range(cojines):
        a = dentro / cojines
        x = -dentro / 2 + a * (i + .5)
        t.caja((x, -d / 2 + fondo / 2 + .012, base + .067), (a - .006, fondo, .134), m2, .035, 3, blando=.012)
        t.caja((x, d / 2 - .20, h + (respaldo - h) * .52 - .01), (a - .012, .15, respaldo - h - .02), m2, .045, 3, giro=Matrix.Rotation(-.16, 3, "X"), blando=.022)
    t.caja((0, d / 2 - .065, base + (respaldo - base) / 2 - .02), (w - .01, .13, respaldo - base), m, .035, 3)
    for x in (-1, 1):
        if brazo > .03:
            t.caja((x * (w / 2 - brazo / 2), -.01, .09 + (h + .20 - .09) / 2), (brazo, d - .02, h + .20 - .09), m, .04, 3, blando=.004)
        for y in (-1, 1):
            t.cilindro((x * (w / 2 - .07), y * (d / 2 - .07), 0), .02, .095, p)


def sofa(t, c, w=2.0, d=.88, h=.44):
    _acolchado(t, c, w, d, h, max(2, int(round((w - .3) / .75))), .16, .84)


def sillon(t, c, w=.86, d=.84, h=.44):
    _acolchado(t, c, w, d, h, 1, .15, .86)


def cama(t, c, w=1.4, d=2.0, h=.55):
    """La cabecera queda hacia +Y: quien se echa boca arriba tiene los pies hacia -Y."""
    m, s, b, f = _mad(COLORES["madera"]), _tela(c), _tela((.80, .79, .76)), _tela(tuple(x * .8 for x in c))
    t.caja((0, .02, h - .30), (w + .06, d + .06, .14), m, .012)
    for x in (-1, 1):
        for y in (-1, 1):
            t.caja((x * (w / 2 - .02), y * (d / 2 - .03), (h - .36) / 2), (.07, .07, h - .36), m, .008)
    t.caja((0, d / 2 + .055, .55), (w + .10, .05, 1.06 - .12), m, .02, 3)
    t.caja((0, 0, h - .125), (w, d, .23), b, .05, 4)
    t.caja((0, -.24, h - .105), (w + .035, d - .50, .225), s, .055, 4, blando=.008)
    t.caja((0, d / 2 - .62, h + .008), (w + .03, .26, .035), f, .015, 3)
    n = 2 if w > 1.15 else 1
    for i in range(n):
        x = (i - (n - 1) / 2) * w / n
        t.caja((x, d / 2 - .24, h + .055), (min(.64, w / n - .06), .40, .10), b, .045, 4, giro=Matrix.Rotation(.10, 3, "X"), blando=.035)


def velador(t, c, w=.45, d=.38, h=.52):
    m, k = _mad(c), _metal()
    t.caja((0, 0, h - .012), (w, d, .024), m, .005)
    t.caja((0, .005, h * .5 + .04), (w - .03, d - .03, h - .12), m, .004)
    for i in range(2):
        z = h - .13 - i * .185
        t.caja((0, -d / 2 + .006, z), (w - .06, .016, .165), m, .004)
        t.cilindro((0, -d / 2 - .002, z), .011, .02, k, 16, Matrix.Rotation(math.pi / 2, 3, "X"))
    _patas(t, w, d, .11, .016, m, .04)


def estante(t, c, w=.80, d=.28, h=1.80):
    m = _mad(c)
    for x in (-1, 1):
        t.caja((x * (w / 2 - .011), 0, h / 2), (.022, d, h), m, .002)
    t.caja((0, d / 2 - .004, h / 2), (w - .03, .008, h - .02), m, 0)
    rng, n = np.random.default_rng(4), 5
    for i in range(n + 1):
        t.caja((0, 0, .05 + i * (h - .07) / n), (w - .044, d - .01, .022), m, .002)
    lomos = [_tela(COLORES[k]) for k in ("vino", "azul_marino", "beige", "verde_oscuro", "negro", "crema", "marron", "naranja")]
    for i in range(n):
        x = -w / 2 + .04
        while x < w / 2 - (.09 if i % 2 else .28):
            a, al = float(rng.uniform(.018, .042)), float(rng.uniform(.19, .27))
            t.caja((x + a / 2, -.02, .061 + i * (h - .07) / n + al / 2), (a, float(rng.uniform(.14, .19)), al), lomos[int(rng.integers(len(lomos)))], .002, 1)
            x += a + .002


def ropero(t, c, w=1.2, d=.58, h=2.0):
    m, k = _mad(c), _metal()
    t.caja((0, .01, h / 2), (w, d - .02, h), m, .006)
    n = max(2, int(round(w / .55)))
    for i in range(n):
        x = -w / 2 + w / n * (i + .5)
        t.caja((x, -d / 2 + .004, h / 2 + .03), (w / n - .008, .022, h - .10), m, .004)
        t.caja((x + (.5 if i % 2 == 0 else -.5) * (w / n - .10), -d / 2 - .018, h * .5), (.012, .016, .20), k, .004)


def cocina(t, c, w=1.8, d=.60, h=.90):
    m, p, k = _mad(c), material("Piedra", (.62, .60, .57), .25), _metal()
    t.caja((0, .01, h / 2 + .03), (w, d - .02, h - .14), m, .003)
    t.caja((0, 0, h - .02), (w + .02, d + .03, .04), p, .006)
    n = max(2, int(round(w / .5)))
    for i in range(n):
        x = -w / 2 + w / n * (i + .5)
        t.caja((x, -d / 2 + .006, h / 2 + .03), (w / n - .01, .02, h - .17), m, .004)
        t.caja((x, -d / 2 - .014, h - .16), (.13, .014, .012), k, .004)


def refrigeradora(t, c, w=.68, d=.66, h=1.75):
    m, k = material("Esmalte", c, .22), _metal()
    t.caja((0, .02, h / 2), (w, d - .06, h - .02), m, .02, 3)
    for z, a in ((h * .36, h * .68), (h * .86, h * .26)):
        t.caja((0, -d / 2 + .03, z), (w, .055, a), m, .015, 3)
        t.caja((-w / 2 + .06, -d / 2 - .018, z), (.018, .03, a * .5), k, .007)


def lampara_pie(t, c, w=.40, d=.40, h=1.55):
    k, p = _metal(COLORES["dorado"]), material("Pantalla", (1, .84, .62), .8, luz=3.0)
    t.cilindro((0, 0, 0), .14, .025, k, 40, bisel=.008)
    t.cilindro((0, 0, .02), .011, h - .24, k, 16)
    t.torno([(.20, h - .27), (.14, h), (.137, h), (.197, h - .27)], p, lados=48)


def lampara_mesa(t, c, w=.28, d=.28, h=.45):
    k, p = material("Cerámica", c, .3), material("Pantalla", (1, .84, .62), .8, luz=3.0)
    t.torno([(0, 0), (.07, 0), (.075, .012), (.05, .04), (.065, .11), (.05, .18), (.015, .22), (.012, h - .15), (0, h - .15)], k, lados=40)
    t.torno([(.14, h - .20), (.09, h), (.087, h), (.137, h - .20)], p, lados=48)


def television(t, c, w=1.10, d=.22, h=.70):
    n, p = material("Plástico", COLORES["negro"], .35), material("Pantalla TV", (.10, .17, .28), .12, luz=.9)
    t.caja((0, 0, h - .31), (w, .045, .62), n, .006)
    t.plancha([(-w / 2 + .012, -.0236, h - .608), (w / 2 - .012, -.0236, h - .608), (w / 2 - .012, -.0236, h - .012), (-w / 2 + .012, -.0236, h - .012)], p)
    t.caja((0, 0, .055), (.10, .05, .11), n, .006)
    t.caja((0, 0, .007), (.46, d, .014), n, .005)


def alfombra(t, c, w=2.0, d=1.4, h=.012):
    t.caja((0, 0, h / 2), (w, d, h), _tela(c), .005)
    t.caja((0, 0, h + .0005), (w - .16, d - .16, .001), _tela(tuple(min(1, x * 1.35 + .02) for x in c)), 0)


def espejo(t, c, w=.60, d=.04, h=1.60):
    m, v = _mad(c), material("Espejo", (.85, .87, .88), .03, 1.0)
    t.plancha([(-w / 2 + .03, -d / 2 + .006, .03), (w / 2 - .03, -d / 2 + .006, .03), (w / 2 - .03, -d / 2 + .006, h - .03), (-w / 2 + .03, -d / 2 + .006, h - .03)], v)
    for x in (-1, 1):
        t.caja((x * (w / 2 - .02), 0, h / 2), (.04, d, h), m, .005)
    for z in (.02, h - .02):
        t.caja((0, 0, z), (w - .08, d, .04), m, .005)
    t.caja((0, d / 2 - .006, h / 2), (w - .05, .01, h - .05), m, 0)


def cuadro(t, c, w=.60, d=.03, h=.42):
    m, l = _mad(COLORES["madera_oscura"]), material("Lienzo", c, .8)
    t.caja((0, .004, h / 2), (w - .05, .012, h - .05), l, 0)
    for x in (-1, 1):
        t.caja((x * (w / 2 - .014), 0, h / 2), (.028, d, h), m, .004)
    for z in (.014, h - .014):
        t.caja((0, 0, z), (w - .056, d, .028), m, .004)


def planta(t, c, w=.5, d=.5, h=.95):
    b, tierra, v, v2 = material("Barro", (.36, .14, .07), .8), material("Tierra", (.03, .018, .01), 1), material("Hoja", (.05, .19, .05), .45), material("Hoja", (.09, .27, .07), .45)
    t.torno([(0, 0), (.10, 0), (.14, .22), (.155, .22), (.155, .26), (.135, .26), (.13, .22), (0, .22)], b, lados=36)
    t.cilindro((0, 0, .20), .128, .03, tierra)
    rng = np.random.default_rng(7)
    for i in range(22):
        a, alto, sale = i * 2.399, float(rng.uniform(.35, .70)) * (h - .22) / .73, float(rng.uniform(.10, .24)) * w / .5
        p0, p2 = Vector((.03 * math.cos(a), .03 * math.sin(a), .22)), Vector((sale * math.cos(a), sale * math.sin(a), .22 + alto))
        p1 = Vector((sale * .25 * math.cos(a), sale * .25 * math.sin(a), .22 + alto * .72))
        t.tubo([p0, p0.lerp(p1, .5), p1, p2], [.004, .0035, .003, .002], v, 6)
        u = (p2 - p1).normalized()
        lado, n = u.cross(Vector((0, 0, 1))).normalized(), None
        an, la = float(rng.uniform(.045, .07)), float(rng.uniform(.15, .24))
        filas = [(-.25, .0), (.0, .65), (.3, 1), (.62, .75), (1, .0)]
        cen = [p2 + u * la * q[0] + Vector((0, 0, -.05 * q[0] ** 2)) for q in filas]
        vs = [[t.bm.verts.new(p + lado * an * q[1] * s + Vector((0, 0, .012 * abs(s) * q[1]))) for s in (-1, 0, 1)] for p, q in zip(cen, filas)]
        caras = [t.bm.faces.new((x[j], x[j + 1], y[j + 1], y[j])) for x, y in zip(vs, vs[1:]) for j in (0, 1)]
        t._cerrar(caras, v if i % 3 else v2)


def puerta(t, c, w=.90, d=.10, h=2.05):
    m, k = _mad(c), _metal(COLORES["dorado"])
    for x in (-1, 1):
        t.caja((x * (w / 2 + .03), 0, h / 2 + .02), (.06, d + .03, h + .04), m, .004)
    t.caja((0, 0, h + .03), (w + .12, d + .03, .06), m, .004)
    t.caja((0, -d / 2 + .025, h / 2), (w - .006, .04, h - .01), m, .003)
    for z, a in ((h * .73, h * .42), (h * .25, h * .34)):
        t.caja((0, -d / 2 + .002, z), (w * .68, .014, a), m, .006)
    t.tubo([(w / 2 - .07, -d / 2, 1.0), (w / 2 - .07, -d / 2 - .045, 1.0), (w / 2 - .17, -d / 2 - .05, 1.0)], .009, k)


def ventana(t, c, w=1.2, d=.10, h=1.15):
    """Marco con vidrio que deja entrar luz; se pone a la altura que haga falta."""
    m, v = _mad(c), material("Vidrio", (.75, .86, .95), .05, alfa=.16)
    for x in (-1, 1):
        t.caja((x * (w / 2 - .025), 0, h / 2), (.05, d, h), m, .004)
    for z in (.025, h - .025):
        t.caja((0, 0, z), (w - .10, d, .05), m, .004)
    t.caja((0, 0, h / 2), (.035, d * .6, h - .10), m, .003)
    t.caja((0, 0, h * .5), (w - .10, d * .6, .035), m, .003)
    t.plancha([(-w / 2 + .05, 0, .05), (w / 2 - .05, 0, .05), (w / 2 - .05, 0, h - .05), (-w / 2 + .05, 0, h - .05)], v)
    t.caja((0, -d / 2 - .03, .0), (w + .08, .12, .03), m, .006)


def cortina(t, c, w=1.5, d=.10, h=2.1):
    m, k = _tela(c), _metal()
    t.tubo([(-w / 2 - .08, 0, h), (w / 2 + .08, 0, h)], .012, k)
    n = 90
    for lado in (-1, 1):
        a, b = lado * w / 2, lado * w * .20
        P = [Vector((a + (b - a) * i / n, .035 * math.sin(i * .9) + .008 * math.sin(i * 2.3), 0)) for i in range(n + 1)]
        ar, ab = [t.bm.verts.new(p + Vector((0, 0, h - .015))) for p in P], [t.bm.verts.new(p + Vector((0, 0, .02))) for p in P]
        t._cerrar([t.bm.faces.new((ab[i], ab[i + 1], ar[i + 1], ar[i])) for i in range(n)], m)


# .................................................. cosas de mano
def taza(t, c, w=.082, d=.082, h=.094):
    m, cafe, r = material("Loza", c, .18), material("Café", (.035, .014, .006), .12), w / 2
    t.torno([(0, 0), (r * .78, 0), (r * .86, .004), (r, .018), (r, h - .003), (r - .0015, h), (r - .0035, h - .002), (r - .0045, .016), (0, .009)], m, lados=48)
    t.torno([(0, h - .014), (r - .0048, h - .014)], cafe, lados=48)
    # El asa, hacia +X: caben tres dedos.
    P = [(r - .003, 0, h * .84), (r + .016, 0, h * .87), (r + .028, 0, h * .76), (r + .032, 0, h * .55), (r + .027, 0, h * .34), (r + .015, 0, h * .20), (r - .003, 0, h * .18)]
    t.tubo(_curva(P, 5), .0052, m, 12)


def _curva(P, n):
    """Pasa una curva suave por los puntos."""
    P = [Vector(p) for p in P]
    Q = [2 * P[0] - P[1]] + P + [2 * P[-1] - P[-2]]
    out = []
    for i in range(1, len(Q) - 2):
        a, b, c, d = Q[i - 1:i + 3]
        for k in range(n):
            u = k / n
            out.append(.5 * ((2 * b) + (c - a) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (3 * b - a - 3 * c + d) * u ** 3))
    return out + [P[-1]]


def vaso(t, c, w=.072, d=.072, h=.125):
    v, agua, r = material("Vidrio", (.80, .88, .92), .04, alfa=.26), material("Líquido", c, .08, alfa=.62), w / 2
    t.torno([(0, 0), (r * .80, 0), (r * .82, .004), (r, h), (r - .0018, h), (r * .82 - .003, .010), (0, .010)], v, lados=40)
    t.torno([(0, .011), (r * .82 - .0045, .011), (r - .0055, h * .74), (0, h * .74)], agua, lados=40)


def copa(t, c, w=.080, d=.080, h=.215):
    v, vino, r = material("Vidrio", (.80, .88, .92), .04, alfa=.26), material("Líquido", c, .08, alfa=.85), w / 2
    t.torno([(0, 0), (r * .86, 0), (r * .86, .002), (.005, .008), (.0038, h * .40), (.010, h * .44), (r * .92, h * .58), (r, h * .72), (r * .82, h), (r * .82 - .0015, h), (r - .0018, h * .72), (r * .9, h * .585), (0, h * .455)], v, lados=48)
    t.torno([(0, h * .458), (r * .86, h * .585), (r * .955, h * .68), (0, h * .68)], vino, lados=48)


def botella(t, c, w=.074, d=.074, h=.30):
    v, e, r = material("Botella", c, .08, alfa=.82), material("Etiqueta", (.80, .76, .66), .7), w / 2
    t.torno([(0, .006), (r * .7, 0), (r, .008), (r, h * .60), (r * .82, h * .70), (.015, h * .82), (.0135, h * .96), (.016, h * .965), (.016, h), (0, h)], v, lados=40)
    t.torno([(r + .0005, h * .18), (r + .0005, h * .50)], e, lados=40)


def plato(t, c, w=.24, d=.24, h=.022):
    r = w / 2
    t.torno([(0, 0), (r * .55, 0), (r * .60, .003), (r, h), (r - .002, h + .001), (r * .58, .007), (0, .006)], material("Loza", c, .2), lados=64)


def celular(t, c, w=.076, d=.160, h=.0085):
    """Echado sobre su espalda: la pantalla mira hacia arriba y su parte alta hacia +Y."""
    n, p = material("Plástico", c, .3), material("Pantalla celular", (.30, .48, .75), .1, luz=.7)
    t.caja((0, 0, h / 2), (w, d, h), n, .0035, 3)
    t.plancha([(-w / 2 + .004, -d / 2 + .004, h + .0002), (w / 2 - .004, -d / 2 + .004, h + .0002), (w / 2 - .004, d / 2 - .004, h + .0002), (-w / 2 + .004, d / 2 - .004, h + .0002)], p)


def laptop(t, c, w=.33, d=.23, h=.016):
    m, k, p = material("Aluminio", c, .35, .8), material("Plástico", COLORES["negro"], .5), material("Pantalla celular", (.30, .48, .75), .1, luz=.7)
    t.caja((0, 0, h / 2), (w, d, h), m, .004, 3)
    for f in range(5):
        for i in range(13):
            t.caja((-w / 2 + .034 + i * (w - .068) / 12, d / 2 - .045 - f * .019, h + .0008), (.0185, .0155, .002), k, 0)
    t.caja((0, -d / 2 + .048, h + .0002), (.105, .066, .0008), m, 0)
    g = Matrix.Rotation(math.radians(-18), 3, "X")
    cen = Vector((0, d / 2 - .004, h)) + g @ Vector((0, 0, .108))
    t.caja(cen, (w, .007, .216), m, .003, 2, giro=g)
    t.plancha([cen + g @ Vector((x * (w / 2 - .008), -.0038, z * .1)) for x, z in ((-1, -1), (1, -1), (1, 1), (-1, 1))], p)


def libro(t, c, w=.15, d=.21, h=.026):
    m, h2 = _tela(c), material("Papel", (.80, .76, .66), .9)
    t.caja((.002, 0, h / 2), (w - .008, d - .010, h - .006), h2, 0)
    for z in (.0015, h - .0015):
        t.caja((0, 0, z), (w, d, .003), m, .001, 1)
    t.caja((-w / 2 + .0015, 0, h / 2), (.004, d, h), m, .0015)


def control(t, c, w=.045, d=.165, h=.018):
    n, b = material("Plástico", c, .4), material("Goma", (.35, .35, .36), .6)
    t.caja((0, 0, h / 2), (w, d, h), n, .006, 3)
    for f in range(7):
        for i in range(3):
            t.cilindro(((i - 1) * .012, d / 2 - .03 - f * .017, h - .001), .0038, .0028, b, 12)


def maleta(t, c, w=.42, d=.25, h=.62):
    m, k, n = material("Lona", c, .75), _metal(), material("Goma", (.02, .02, .02), .7)
    t.caja((0, 0, .055 + (h - .055) / 2), (w, d, h - .055), m, .035, 4, blando=.006)
    t.caja((0, -d / 2 - .012, .055 + h * .36), (w * .76, .03, h * .50), m, .014, 3)
    for x in (-1, 1):
        for y in (-1, 1):
            t.cilindro((x * (w / 2 - .05) - .011, y * (d / 2 - .05), .028), .028, .022, n, 20, Matrix.Rotation(math.pi / 2, 3, "Y"))
        t.cilindro((x * .085, d / 2 - .03, h - .02), .0065, .40, k, 12)
    t.tubo([(-.095, d / 2 - .03, h + .385), (.095, d / 2 - .03, h + .385)], .013, n)


def mochila(t, c, w=.30, d=.17, h=.44):
    m, m2 = material("Lona", c, .85), material("Lona", tuple(x * .55 for x in c), .85)
    t.caja((0, 0, h / 2), (w, d, h), m, .06, 4, blando=.02)
    t.caja((0, -d / 2 - .018, h * .32), (w * .74, .055, h * .42), m, .024, 3, blando=.01)
    for x in (-1, 1):
        t.tubo(_curva([(x * .075, d / 2 - .01, h - .05), (x * .085, d / 2 + .05, h * .74), (x * .10, d / 2 + .045, h * .35), (x * .11, d / 2 - .01, .06)], 5), .012, m2, 8)
    t.tubo(_curva([(-.04, d / 2 - .03, h - .01), (-.03, d / 2 - .03, h + .035), (.03, d / 2 - .03, h + .035), (.04, d / 2 - .03, h - .01)], 4), .008, m2, 8)


def almohada(t, c, w=.62, d=.40, h=.12):
    t.caja((0, 0, h / 2), (w, d, h * .8), _tela(c), .045, 4, blando=.03)


def caja(t, c, w=.40, d=.30, h=.28):
    t.caja((0, 0, h / 2), (w, d, h), material("Cartón", c, .9), .004)


COSAS = {  # nombre: (función, color, tipo: «mueble», «mano» o «pared»)
    "mesa": (mesa, "madera", "mueble"), "mesa_redonda": (mesa_redonda, "madera", "mueble"), "mesa_de_centro": (mesa_centro, "madera_oscura", "mueble"),
    "escritorio": (escritorio, "madera_clara", "mueble"), "silla": (silla, "madera", "mueble"), "taburete": (taburete, "madera_clara", "mueble"),
    "sofa": (sofa, "gris", "mueble"), "sillon": (sillon, "verde_oscuro", "mueble"), "cama": (cama, "azul_marino", "mueble"),
    "velador": (velador, "madera", "mueble"), "estante": (estante, "madera_oscura", "mueble"), "ropero": (ropero, "madera", "mueble"),
    "cocina": (cocina, "blanco", "mueble"), "refrigeradora": (refrigeradora, "blanco", "mueble"), "lampara_de_pie": (lampara_pie, "dorado", "mueble"),
    "lampara_de_mesa": (lampara_mesa, "beige", "mueble"), "television": (television, "negro", "mueble"), "alfombra": (alfombra, "vino", "mueble"),
    "espejo": (espejo, "madera_oscura", "mueble"), "planta": (planta, "verde", "mueble"),
    "cuadro": (cuadro, "celeste", "pared"), "puerta": (puerta, "madera", "pared"), "ventana": (ventana, "blanco", "pared"), "cortina": (cortina, "crema", "pared"),
    "taza": (taza, "blanco", "mano"), "vaso": (vaso, "celeste", "mano"), "copa": (copa, "vino", "mano"), "botella": (botella, "verde_oscuro", "mano"),
    "plato": (plato, "blanco", "mano"), "celular": (celular, "negro", "mano"), "laptop": (laptop, "gris_claro", "mano"), "libro": (libro, "vino", "mano"),
    "control_remoto": (control, "negro", "mano"), "maleta": (maleta, "azul_marino", "mano"), "mochila": (mochila, "negro", "mano"),
    "almohada": (almohada, "blanco", "mano"), "caja": (caja, "madera_clara", "mano"),
}
BONITO = {"sofa": "Sofá", "sillon": "Sillón", "television": "Televisión", "lampara_de_pie": "Lámpara de pie", "lampara_de_mesa": "Lámpara de mesa"}


def titulo(que):
    return BONITO.get(que) or que.replace("_", " ").capitalize()


def hacer(que, nombre="", col="", medidas=None):
    """Un objeto nuevo, todavía sin poner en la escena. medidas: {ancho, fondo, alto} en metros."""
    if que not in COSAS:
        raise ValueError("No tengo «%s» hecho. Hay: %s. Lo demás se puede armar con «programar»." % (que, ", ".join(COSAS)))
    f, de_fabrica, tipo = COSAS[que]
    k = {}
    for a, b in (("ancho", "w"), ("fondo", "d"), ("alto", "h")):
        v = (medidas or {}).get(a)
        if v:
            k[b] = max(.004, min(12.0, float(v)))
    t = Taller()
    f(t, color(col or de_fabrica, de_fabrica), **k)
    o = t.objeto(nombre or titulo(que))
    o["actor_cosa"], o["actor_tipo"] = que, tipo
    return o


def cuarto(ancho=4.5, fondo=4.0, alto=2.5, pared="", piso="", abierto=True, centro=(0, 0)):
    """Piso y paredes. abierto: sin la pared de adelante (-Y), para que la cámara vea bien."""
    t = Taller()
    p, s, z = material("Pared", color(pared, "crema"), .9), material("Piso", color(piso, "madera_clara"), .45), material("Zócalo", (.75, .73, .70), .6)
    e = .10
    t.caja((0, 0, -.05), (ancho + 2 * e, fondo + 2 * e, .10), s, 0)
    lados = [((0, fondo / 2 + e / 2), (ancho + 2 * e, e)), ((-ancho / 2 - e / 2, 0), (e, fondo)), ((ancho / 2 + e / 2, 0), (e, fondo))]
    if not abierto:
        lados.append(((0, -fondo / 2 - e / 2), (ancho + 2 * e, e)))
    for (x, y), (w, d) in lados:
        t.caja((x, y, alto / 2), (w, d, alto), p, 0)
        q = Vector((x, y))
        q -= q.normalized() * (e / 2 + .006)
        t.caja((q.x, q.y, .045), (w if w > e else .012, d if d > e else .012, .09), z, 0)
    o = t.objeto("Cuarto")
    o["actor_cosa"], o["actor_tipo"] = "cuarto", "cuarto"
    o.location = (*centro, 0)
    return o
