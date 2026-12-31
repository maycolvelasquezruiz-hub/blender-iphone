# SPDX-License-Identifier: GPL-2.0-or-later
"""Crea personajes con las características que se pidan y los cambia después: cuerpo, cara, piel, pelo y ropa.

Todo sale de una «ficha» que se guarda en el propio personaje (rig["actor_ficha"]). Las piezas vienen de MakeHuman
(CC0) y las prepara actor/personajes/preparar_gente.py. Solo hace adultos: no trae formas de niños ni de adolescentes.
"""
import json
import math
import os

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree

from . import lib

CARPETA = os.path.join(lib.AQUI, "gente")
N = 19158                 # puntos de la malla base de MakeHuman (el cuerpo son los primeros 13380)
CUERPO = 13380
SUELO = slice(19150, 19158)
_d = {}


def hay():
    return os.path.exists(os.path.join(CARPETA, "gente.npz"))


def info():
    if "i" not in _d:
        with open(os.path.join(CARPETA, "gente.json"), encoding="utf-8") as f:
            _d["i"] = json.load(f)
    return _d["i"]


def datos():
    """Las piezas: cada arreglo se lee del archivo cuando se pide."""
    return np.load(os.path.join(CARPETA, "gente.npz"), allow_pickle=False)


# ------------------------------------------------------------------ el cuerpo
def _tres(v, a="min", b="average", c="max"):
    v = min(1.0, max(0.0, v))
    if v < .49998:
        t = (v + .01) / .50998
        return {a: 1 - t, b: t}
    t = (v - .49999) / .51001
    return {b: 1 - t, c: t}


def _pesos_formas(m):
    """Cuánto pesa cada forma de MakeHuman para este sexo, edad, músculo, peso, raza…"""
    t = (m["sexo"] + .01) / 1.02
    sexo = {"female": 1 - t, "male": t}
    t = (max(.5, min(1.0, m["edad"])) - .49999) / .51001
    edad = {"young": 1 - t, "old": t}
    mus = {k + "muscle": v for k, v in _tres(m["musculo"]).items()}
    pes = {k + "weight": v for k, v in _tres(m["peso"]).items()}
    copa, firme = _tres(m["busto"]), _tres(m["firmeza"])
    p = min(1.0, max(0.0, m["proporcion"]))
    ideal = {"uncommonproportions": 1 - (p + .01) / .5099} if p < .4999 else {"idealproportions": (p - .5) / .51}
    out = {"raza": {}, "talla": {}, "ideal": {}, "busto": {}, "bajo": {}, "alto": {}}
    tot = sum(m["raza"].values()) or 1
    for r, x in m["raza"].items():
        for s, ws in sexo.items():
            for e, we in edad.items():
                out["raza"][f"macrodetails/{r}-{s}-{e}"] = x / tot * ws * we
    for s, ws in sexo.items():
        for e, we in edad.items():
            for u, wu in mus.items():
                for q, wq in pes.items():
                    w = ws * we * wu * wq
                    out["talla"][f"macrodetails/universal-{s}-{e}-{u}-{q}"] = w
                    out["bajo"][f"macrodetails/height/{s}-{e}-{u}-{q}-minheight"] = w
                    out["alto"][f"macrodetails/height/{s}-{e}-{u}-{q}-maxheight"] = w
                    for i, wi in ideal.items():
                        out["ideal"][f"macrodetails/proportions/{s}-{e}-{u}-{q}-{i}"] = w * wi
                    if s == "female" and m["sexo"] < .5:
                        for c, wc in copa.items():
                            for f, wf in firme.items():
                                if (c, f) != ("average", "average"):
                                    out["busto"][f"breast/female-{e}-{u}-{q}-{c}cup-{f}firmness"] = we * wu * wq * wc * wf
    return out


def _suma(z, clave, pesos):
    nombres = info()["formas"][clave]
    c = np.array([pesos.get(n, 0.0) for n in nombres], np.float32) @ z[clave + "_c"]
    return (c @ z[clave + "_w"].astype(np.float32)).reshape(N, 3).astype(np.float64)


SUFIJOS = ("-decr-incr", "-down-up", "-in-out", "-backward-forward", "-concave-convex", "-compress-uncompress", "-square-round", "-pointed-triangle")


def _detalles():
    """nombre corto -> (columna para valores negativos, columna para positivos)."""
    if "det" not in _d:
        d = {}
        for k, n in enumerate(info()["detalles"]):
            base, s = n[:-1], n[-1]
            for x in SUFIJOS:
                if base.endswith(x):
                    base = base[:-len(x)]
                    break
            d.setdefault(base, [None, None])[1 if s == "+" else 0] = k
        _d["det"] = d
    return _d["det"]


def forma(ficha, z=None):
    """La malla base (con sus ayudas para ropa y huesos) con la forma de esta persona, en metros y con el piso en z = 0."""
    z = z or datos()
    m = ficha["macro"]
    p = _pesos_formas(m)
    H = z["base"].astype(np.float64)
    for k in ("raza", "talla", "ideal", "busto"):
        if p[k]:
            H += _suma(z, k, p[k])
    ini, di, dv, de, tabla = z["det_ini"], z["det_i"], z["det_v"], z["det_e"], _detalles()
    for n, v in ficha.get("detalles", {}).items():
        k = tabla.get(n, (None, None))[1 if v > 0 else 0]
        if k is None or abs(v) < 1e-3:
            continue
        a, b = ini[k], ini[k + 1]
        H[di[a:b].astype(np.intp)] += dv[a:b] * (de[k] * min(abs(v), 1.6))
    # La estatura pedida: la mezcla es recta por tramos, así que se busca partiendo por la mitad.
    bajo, alto = _suma(z, "alto", p["bajo"]), _suma(z, "alto", p["alto"])
    z0, zb, za = H[:CUERPO, 2], bajo[:CUERPO, 2], alto[:CUERPO, 2]

    def pesos_alto(h):
        return (max(0.0, 1 - (h + .01) / .5) if h < .49 else 0.0), (max(0.0, (h - .51) / .5) if h > .51 else 0.0)

    def mide(h):
        wb, wa = pesos_alto(h)
        return np.ptp(z0 + zb * wb + za * wa)
    lo, hi, quiere = 0.0, 1.0, ficha["estatura"]
    for _ in range(18):
        h = (lo + hi) / 2
        lo, hi = (h, hi) if mide(h) < quiere else (lo, h)
    wb, wa = pesos_alto((lo + hi) / 2)
    H += bajo * wb + alto * wa
    H *= quiere / np.ptp(H[:CUERPO, 2]) if abs(quiere / np.ptp(H[:CUERPO, 2]) - 1) > .002 else 1  # más allá de lo que da la mezcla
    H[:, 2] -= H[SUELO, 2].mean()
    return H


# ------------------------------------------------------------------ las piezas que van encima
class Pieza:
    """Ropa, pelo, ojos… ya puestos sobre el cuerpo H."""

    def __init__(self, z, ide, H):
        t, e = f"p/{ide}/", info()["piezas"][ide]
        self.ide, self.info, self.clase = ide, e, e["clase"]
        self.i, self.w = z[t + "i"].astype(np.intp), z[t + "w"].astype(np.float64)
        s = [abs(H[x[0], c] - H[x[1], c]) / x[2] if x else .1 for x, c in zip(e["escala"], (0, 2, 1))]
        self.P = (H[self.i] * self.w[..., None]).sum(1) + z[t + "o"] * np.array([s[0], s[2], s[1]])
        self.n, self.f = z[t + "n"].astype(np.intp), z[t + "f"].astype(np.intp)
        self.u = (z[t + "u"].astype(np.float32) - 16384) / 16384
        self.z = z[t + "z"] if t + "z" in z.files else np.zeros(len(self.n), np.uint8)
        self.tapa = z[t + "q"].astype(np.intp) if t + "q" in z.files else np.zeros(0, np.intp)
        self.quitar = np.zeros(len(self.P), bool)
        self.relleno = z[t + "r"].astype(np.intp) if t + "r" in z.files else None
        self.donde = e.get("donde", 0)
        self._arbol = None

    def caras(self):
        return np.split(self.f, np.cumsum(self.n)[:-1])

    def grosor(self, cuanto):
        """La tela se separa un poco de la piel, hacia afuera."""
        self.P = self.P + _normales(self.P, self.n, self.f) * cuanto
        self._arbol = None

    def fuera(self, sin_zona=None):
        """Las caras que no van: las tapadas del todo por otra prenda y, si se pide, una zona entera (la corbata)."""
        q = np.logical_and.reduceat(self.quitar[self.f], np.concatenate([[0], np.cumsum(self.n)[:-1]]))
        return q | (self.z == sin_zona) if sin_zona is not None else q

    def arbol(self):
        """La superficie, para buscar qué queda debajo, y sus bordes abiertos."""
        if self._arbol is None:
            c = [x.tolist() for x in self.caras()]
            a = BVHTree.FromPolygons([tuple(p) for p in self.P], c)
            ar = {}
            for x in c:
                for k in range(len(x)):
                    e = (x[k], x[k - 1]) if x[k] < x[k - 1] else (x[k - 1], x[k])
                    ar[e] = ar.get(e, 0) + 1
            b = []
            for (i, j), n in ar.items():
                if n == 1:                               # una orilla abierta: cuello, puño, basta
                    v = self.P[j] - self.P[i]
                    k = max(1, int(np.linalg.norm(v) / .01))
                    b += [self.P[i] + v * q / k for q in range(k + 1)]
            kd = KDTree(max(1, len(b)))
            for i, p in enumerate(b):
                kd.insert(p, i)
            kd.balance()
            self._arbol = (a, kd if b else None)
        return self._arbol


def _normales(P, n, f):
    """Hacia dónde mira cada punto de una malla (n: cuántos lados tiene cada cara; f: sus puntos, uno tras otro)."""
    ini = np.cumsum(n) - n
    v = P[f] - np.repeat(P[f[ini]], n, 0)
    sig = np.arange(len(f)) + 1
    sig[ini + n - 1] = ini
    nc = np.add.reduceat(np.cross(v, v[sig]), ini)
    nv = np.zeros_like(P)
    np.add.at(nv, f, np.repeat(nc, n, 0))
    return nv / np.maximum(np.linalg.norm(nv, axis=1), 1e-12)[:, None]


def _bajo(P, mira, elegidos, fuera, holgura=.003, borde=None, hasta=.015):
    """Mete por debajo de la prenda «fuera» los puntos P que se le salen. Con «borde», marca además los que quedan
    tapados del todo (a más de esa distancia de sus orillas) para poder quitarlos."""
    a, kd = fuera.arbol()
    lo, hi = fuera.P.min(0) - .02, fuera.P.max(0) + .02
    tapados = np.zeros(len(P), bool)
    cerca = elegidos & (P > lo).all(1) & (P < hi).all(1)
    for i in np.where(cerca)[0]:
        p = Vector(P[i])
        lug, n, _, d = a.find_nearest(p, .05)
        if lug is None or n.x * mira[i, 0] + n.y * mira[i, 1] + n.z * mira[i, 2] < .1:   # el revés de la tela, como dentro de un cuello
            continue
        v = p - lug
        s = v.dot(n)
        if d > 1e-5 and abs(s) < .55 * d:   # está más allá de la orilla, no debajo: ahí la piel solo baja un poquito
            if borde is None and d < .014 and s < .008:
                P[i] = p - n * (max(0.0, s + holgura) * (1 - d / .014))
            continue
        if s > hasta:
            continue
        lejos = kd.find(lug)[2] if kd is not None else 1.0
        if borde is not None and lejos > borde:
            tapados[i] = True
        # Lejos de la orilla se mete más hondo: al doblar el cuerpo, la tela y la piel no se mueven exactamente igual.
        h = holgura + min(.0075, lejos * .4)
        if s > -h:
            P[i] = lug - n * h
    return tapados


CAPA = {"calzado": 1, "abajo": 2, "entero": 3, "arriba": 4}
ENCIMA = {"saco_h": 5, "saco_m": 5, "casaca": 5, "falda_vuelo": 4.5, "falda_larga": 4.5, "minifalda": 4.5}   # con falda de vuelo, el polo va por dentro
PEGADOS = ("jean_m", "leggings")          # con estos, la bota va por fuera


def vestir(H, piezas, caras, cuello):
    """Acomoda las prendas entre sí y con la piel. Devuelve qué puntos del cuerpo no se ven (una cara de la malla se quita
    solo si no se ve ninguno de sus puntos). El cuello y la cabeza nunca se quitan: por el escote se verían huecos."""
    def capa(p):
        if p.ide == "botas" and any(q.ide in PEGADOS for q in piezas):
            return 2.5
        return ENCIMA.get(p.ide, CAPA[p.clase])
    ropa = sorted((p for p in piezas if p.clase in CAPA), key=capa)
    for a, dentro in enumerate(ropa):
        for fuera in ropa[a + 1:]:
            dentro.quitar |= _bajo(dentro.P, _normales(dentro.P, dentro.n, dentro.f), ~dentro.quitar, fuera, .0035, .03, .03)
            dentro._arbol = None
    piel = np.zeros(CUERPO, bool)
    for p in ropa:
        piel[p.tapa] = True
    piel &= ~cuello
    se_ve = np.zeros(CUERPO, bool)
    se_ve[caras[~piel[caras].all(1)]] = True
    B = H[:CUERPO]
    mira = _normales(B, np.full(len(caras), 4), caras.ravel())
    for p in reversed(ropa):
        _bajo(B, mira, se_ve, p, .005)
    return piel


def aplastar(pelo, gorro, centro):
    """El pelo no atraviesa el gorro: lo que sobresale se queda por dentro."""
    a, _ = gorro.arbol()
    c = Vector(centro)
    for i in range(len(pelo.P)):
        v = Vector(pelo.P[i]) - c
        l = v.length
        lug, _, _, d = a.ray_cast(c, v / max(l, 1e-6), l + .01)
        if lug is not None and d < l + .004:
            pelo.P[i] = c + v * (max(d - .006, .02) / l)


# ------------------------------------------------------------------ armar las mallas de Blender
class Malla:
    """Junta varias piezas en una sola malla, con un material para cada una."""

    def __init__(self):
        self.V, self.C, self.F, self.U, self.M, self.W, self.G, self.mats, self.k = [], [], [], [], [], [], [], [], 0

    def suma(self, P, n, f, u, W, mat, gestos=None, quitar=None):
        """quitar: qué caras no van."""
        if quitar is not None and quitar.any():
            ok = np.repeat(~quitar, n)
            f, u, n = f[ok], u[ok], n[~quitar]
        if not len(n):
            return
        usa = np.zeros(len(P), bool)
        usa[f] = True
        nuevo = np.cumsum(usa) - 1
        self.V.append(P[usa]); self.C.append(n); self.F.append(nuevo[f] + self.k); self.U.append(u)
        self.M.append(np.full(len(n), len(self.mats))); self.W.append(W[usa])
        self.G.append(None if gestos is None else [g[usa] for g in gestos])
        self.mats.append(mat)
        self.k += int(usa.sum())

    def hacer(self, nombre, rig, col, huesos, gestos=()):
        V, C, F = np.concatenate(self.V).astype(np.float32), np.concatenate(self.C), np.concatenate(self.F).astype(np.int32)
        me = bpy.data.meshes.new(nombre)
        me.vertices.add(len(V))
        me.vertices.foreach_set("co", V.ravel())
        me.loops.add(len(F))
        me.loops.foreach_set("vertex_index", F)
        me.polygons.add(len(C))
        me.polygons.foreach_set("loop_start", np.concatenate([[0], np.cumsum(C)[:-1]]).astype(np.int32))
        me.polygons.foreach_set("material_index", np.concatenate(self.M).astype(np.int32))
        me.uv_layers.new(name="UVMap").data.foreach_set("uv", np.concatenate(self.U).astype(np.float32).ravel())
        me.polygons.foreach_set("use_smooth", np.ones(len(C), bool))
        for m in self.mats:
            me.materials.append(m)
        me.update(calc_edges=True)
        ob = bpy.data.objects.new(nombre, me)
        col.objects.link(ob)
        W = np.concatenate(self.W)
        W = np.round(np.clip(W, 0, None) / np.maximum(W.sum(1), 1e-6)[:, None] * 250) / 250
        for j, h in enumerate(huesos):
            quien = np.where(W[:, j] > 0)[0]
            if not len(quien):
                continue
            g = ob.vertex_groups.new(name=h)
            for x in np.unique(W[quien, j]):
                g.add(quien[W[quien, j] == x].tolist(), float(x), "REPLACE")
        if len(gestos):
            ob.shape_key_add(name="Basis", from_mix=False)
            for k, nom in enumerate(gestos):
                d = np.concatenate([np.zeros_like(v) if g is None else g[k] for v, g in zip(self.V, self.G)])
                kb = ob.shape_key_add(name=nom, from_mix=False)
                kb.points.foreach_set("co", (V + d).astype(np.float32).ravel())
                kb.value = 0.0
        ob.parent = rig
        ob.modifiers.new("Armature", "ARMATURE").object = rig
        return ob


def _en_edicion(rig, f):
    """Entra a editar los huesos de «rig», hace f() y deja todo como estaba."""
    from . import vivo
    w = vivo.ventana()
    capa = w.view_layer if w is not None else bpy.context.view_layer
    antes = capa.objects.active
    otro = {"window": w} if w is not None else {}
    c = vivo.contexto_3d() if w is not None else None
    if c:
        otro = {k: v for k, v in c.items() if k != "space_data"}
    with bpy.context.temp_override(**otro):
        modo = antes.mode if antes is not None else "OBJECT"
        if modo != "OBJECT":
            bpy.ops.object.mode_set(mode="OBJECT")
        elegidos = [o for o in capa.objects if o.select_get()]
        oculto = rig.hide_get()
        rig.hide_set(False)
        capa.objects.active = rig
        try:
            bpy.ops.object.mode_set(mode="EDIT")
            f()
        finally:
            if rig.mode != "OBJECT":
                bpy.ops.object.mode_set(mode="OBJECT")
            rig.hide_set(oculto)
            for o in elegidos:
                try:
                    o.select_set(True)
                except (RuntimeError, ReferenceError):
                    pass
            if antes is not None:
                capa.objects.active = antes
                if modo != "OBJECT" and antes != rig:
                    try:
                        bpy.ops.object.mode_set(mode=modo)
                    except (RuntimeError, TypeError):
                        pass


def poner_huesos(rig, H):
    """Los 53 huesos en su sitio dentro de este cuerpo."""
    H_ = info()["huesos"]

    def f():
        eb = rig.data.edit_bones
        for n, padre, cabeza, cola, giro in H_:
            b = eb.get(n) or eb.new(n)
            b.use_connect = False
            b.head, b.tail = Vector(H[cabeza].mean(0)), Vector(H[cola].mean(0))
            b.roll = giro
            b.use_deform = True
        for n, padre, *_ in H_:
            eb[n].parent = eb[padre] if padre else None
            eb[n].inherit_scale = "FULL"
    _en_edicion(rig, f)


def _pesos_base(z, H, hombro=.5):
    """Cuánto sigue cada punto a cada hueso. Al bajar los brazos desde la pose abierta de MakeHuman, el hombro se
    abombaba como hombrera: parte de lo que movía el brazo ahí se le pasa a la clavícula («hombro»: cuánta)."""
    W = np.zeros((N, len(info()["huesos"])), np.float32)
    h, v = z["peso_h"].astype(np.intp), z["peso_v"]
    np.add.at(W, (np.repeat(np.arange(N), h.shape[1]), h.ravel()), v.ravel())
    J = {x[0]: (i, H[x[2]].mean(0), H[x[3]].mean(0)) for i, x in enumerate(info()["huesos"])}
    for s in "lr":
        a, S, E = J["upperarm_" + s]
        t = np.clip(((H - S) @ (E - S)) / ((E - S) @ (E - S)) / .42 + .12, 0, 1)
        k = (hombro * (1 - t * t * (3 - 2 * t))).astype(np.float32) * W[:, a]
        W[:, a] -= k
        W[:, J["clavicle_" + s][0]] += k
    return W


def ficha_de(rig):
    """La ficha de un personaje, o None si no se hizo aquí. Damián y Sondra traen la suya."""
    from . import ficha
    t = rig.get("actor_ficha")
    if t:
        try:
            f = json.loads(t)
            f["nombre"] = rig.name
            return f
        except ValueError:
            pass
    f = ficha.INCLUIDOS.get(rig.get("modo_actor"))
    return dict(json.loads(json.dumps(f)), nombre=rig.name) if f else None


def construir(ficha, rig=None):
    g = hacer(ficha, rig)
    while True:
        try:
            next(g)
        except StopIteration as fin:
            return fin.value


def hacer(ficha, rig=None):
    """Generador: hace al personaje de la ficha, soltando el control entre paso y paso para no trabar la pantalla. Con
    «rig», rehace a uno que ya existe sin tocar su pose, su sitio ni su animación."""
    from . import tintes
    z, I = datos(), info()
    H = forma(ficha, z)
    nombre = ficha["nombre"]
    ropa = [Pieza(z, r["pieza"], H) for r in ficha["ropa"] + ficha.get("accesorios", [])]
    for p in ropa:
        if p.clase in ("arriba", "abajo", "entero"):
            p.grosor(.0035)
    caras = z["caras"].astype(np.intp)
    huesos = [h[0] for h in I["huesos"]]
    Wb = _pesos_base(z, H)
    H0 = H[:CUERPO].copy()
    mira0 = _normales(H0, np.full(len(caras), 4), caras.ravel())
    piel = vestir(H, ropa, caras, Wb[:CUERPO, [huesos.index("neck_01"), huesos.index("head")]].sum(1) > .3)
    calzado = [p for p in ropa if p.clase == "calzado"]
    suela = min([p.P[:, 2].min() for p in calzado] or [H[:CUERPO][~piel][:, 2].min()])
    if abs(suela) > .0005:   # la suela pisa el piso
        H[:, 2] -= suela
        H0[:, 2] -= suela
        for p in ropa:
            p.P[:, 2] -= suela
            p._arbol = None
    yield
    cara = [Pieza(z, k, H) for k in ("ojos", "dientes", "lengua", "cejas%02d" % ficha["cejas"], "pestanas%d" % ficha.get("pestanas", 1))]
    barba = [Pieza(z, k, H) for k in ficha.get("barba", {}).get("piezas", [])]
    pelo = [Pieza(z, "pelo_" + ficha["pelo"]["estilo"], H)] if ficha["pelo"]["estilo"] not in ("calvo", "rapado") else []
    for g in [p for p in ropa if p.clase == "gorro"]:
        for p in pelo:
            aplastar(p, g, (H[14598:14742].mean(0) + np.array([0, .07, .0])))

    cab = np.zeros(len(huesos), np.float32)
    cab[huesos.index("head")] = 1

    def pesos(p):
        if p.clase in ("lentes", "gorro"):
            return np.repeat(cab[None], len(p.P), 0)
        W = np.clip((Wb[p.i] * p.w[..., None].astype(np.float32)).sum(1), 0, None)
        if p.clase in CAPA:  # puntos vecinos de la tela pueden seguir a huesos distintos: se emparejan para que no salgan picos
            sig = np.arange(len(p.f)) + 1
            fin = np.cumsum(p.n)
            sig[fin - 1] = fin - p.n
            a, b = p.f, p.f[sig]
            grado = np.bincount(np.concatenate([a, b]), minlength=len(W)).astype(np.float32)[:, None]
            paso = float(np.linalg.norm(p.P[a] - p.P[b], axis=1).mean())
            for _ in range(int(np.clip(round((.025 / max(paso, 1e-4)) ** 2), 1, 6))):
                S = np.zeros_like(W)
                np.add.at(S, a, W[b])
                np.add.at(S, b, W[a])
                W = .5 * W + .5 * S / np.maximum(grado, 1)
        return W

    # Los 52 gestos, para la piel y para lo que se mueve con ella.
    ini, gi, gv, ge = z["ges_ini"], z["ges_i"].astype(np.intp), z["ges_v"], z["ges_e"]
    G = []
    for k in range(len(I["gestos"])):
        d = np.zeros((N, 3), np.float32)
        d[gi[ini[k]:ini[k + 1]]] = gv[ini[k]:ini[k + 1]] * ge[k]
        G.append(d)

    def gestos(p):
        w = p.w[..., None].astype(np.float32)
        return [(d[p.i] * w).sum(1) for d in G]

    yield
    nuevo = rig is None
    if nuevo:
        arm = bpy.data.armatures.new(nombre)
        rig = bpy.data.objects.new(nombre, arm)
        col = bpy.data.collections.new(nombre)
        col.objects.link(rig)
        from . import vivo
        (vivo.escena() or bpy.context.scene).collection.children.link(col)
    else:
        col = rig.users_collection[0]
    poner_huesos(rig, H)

    yield
    m = tintes.Tintes(ficha, z, I)
    cu = Malla()
    cu.suma(H, np.full(len(caras), 4), caras.ravel(), z["uv"][z["caras_uv"].astype(np.intp).ravel()], Wb, m.piel(), G, piel[caras].all(1))
    for p in cara + barba:
        cu.suma(p.P, p.n, p.f, p.u, pesos(p), m.cara(p), gestos(p))
    yield
    viejos = [o for o in rig.children if o.type == "MESH"] if not nuevo else []
    antes = _gestos_de(viejos)
    hechos = [cu.hacer(nombre + "_cuerpo", rig, col, huesos, I["gestos"])]
    te = Malla()
    for p, r in zip(ropa, ficha["ropa"] + ficha.get("accesorios", [])):
        mat = m.tela(p, r)
        te.suma(p.P, p.n, p.f, p.u, pesos(p), mat, None, p.fuera(2 if r.get("corbata") is False else None))
        if p.relleno is not None and not r.get("abierto"):          # las aberturas del vestido se cierran con la misma tela
            q = caras[p.relleno]
            te.suma(H0 + mira0 * .0045, np.full(len(q), 4), q.ravel(), np.repeat(p.u[p.donde][None], q.size, 0), Wb[:CUERPO], mat)
        yield
    if te.mats:
        hechos.append(te.hacer(nombre + "_ropa", rig, col, huesos))
    if pelo:
        pe = Malla()
        pe.suma(pelo[0].P, pelo[0].n, pelo[0].f, pelo[0].u, pesos(pelo[0]), m.pelo(pelo[0]))
        hechos.append(pe.hacer(nombre + "_pelo", rig, col, huesos))
    _borrar(viejos)
    for o, s in zip(hechos, ("_cuerpo", "_ropa", "_pelo") if te.mats else ("_cuerpo", "_pelo")):
        o.name = o.data.name = nombre + s
    _devolver_gestos(hechos[0], antes)
    rig["modo_actor"] = rig.get("modo_actor") or nombre
    rig["alto"] = float(ficha["estatura"])
    rig["actor_ficha"] = json.dumps(ficha, ensure_ascii=False)
    if nuevo:
        rig.show_in_front = False
        rig.data.display_type = "STICK"
        for pb in rig.pose.bones:
            pb.rotation_mode = "QUATERNION"
    z.close()
    return rig


def _gestos_de(obs):
    """La expresión y la animación de la cara, para no perderlas al rehacer las mallas."""
    for o in obs:
        sk = o.data.shape_keys
        if sk is None:
            continue
        ad = sk.animation_data
        a = (ad.action, ad.action_slot.identifier if ad.action_slot else "") if ad is not None and ad.action is not None else None
        return {k.name: k.value for k in sk.key_blocks}, a
    return {}, None


def _devolver_gestos(ob, antes):
    vals, a = antes
    sk = ob.data.shape_keys
    for k in sk.key_blocks:
        if k.name in vals:
            k.value = vals[k.name]
    if a is not None:
        ad = sk.animation_data_create()
        ad.action = a[0]
        for s in a[0].slots:
            if s.identifier == a[1]:
                ad.action_slot = s
                break


def _borrar(obs):
    """Quita mallas viejas con sus telas e imágenes, para que el archivo no engorde."""
    for o in obs:
        me = o.data
        mats = list({m.name: m for m in me.materials if m is not None}.values())
        bpy.data.objects.remove(o, do_unlink=True)
        if me.users == 0:
            bpy.data.meshes.remove(me)
        for m in mats:
            if m.users:
                continue
            ims = [n.image for n in m.node_tree.nodes if n.type == "TEX_IMAGE" and n.image] if m.node_tree else []
            bpy.data.materials.remove(m)
            for i in ims:
                if i.users == 0 or (i.users == 1 and i.use_fake_user):
                    bpy.data.images.remove(i)
