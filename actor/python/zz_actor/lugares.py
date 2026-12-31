# SPDX-License-Identifier: GPL-2.0-or-later
"""Entiende los muebles de cualquier escena mirando su forma: dónde se sienta uno, dónde se apoya algo, dónde
está el piso y por dónde se puede pasar. Todo en coordenadas del mundo, en metros."""
import heapq
import math
import unicodedata

import bpy
import numpy as np
from mathutils import Vector

from . import vivo
from .cuerpo import arbol_de

ABAJO = Vector((0, 0, -1))


def llano(t):
    """Sin tildes ni mayúsculas, para comparar nombres."""
    t = unicodedata.normalize("NFD", str(t or "").lower())
    return "".join(c for c in t if unicodedata.category(c) != "Mn").replace("_", " ").strip()


def es_persona(o):
    while o is not None:
        if o.type == "ARMATURE" and o.name in vivo.personajes():
            return True
        o = o.parent
    return False


def cosas():
    """Los objetos sueltos de la escena que no son personas, luces ni cámaras."""
    s = vivo.escena()
    return [o for o in s.objects if o.type in {"MESH", "CURVE", "EMPTY", "FONT", "SURFACE", "META"} and (o.parent is None or o.parent.type in {"EMPTY"})
            and not es_persona(o) and not o.hide_get()]


def familia(o):
    return [x for x in [o] + list(o.children_recursive) if x.type in {"MESH", "CURVE", "SURFACE", "FONT", "META"} and not x.hide_get()]


def buscar(nombre, cerca=None):
    """Un objeto por su nombre, aunque esté escrito parecido. Si hay varios, el más cercano."""
    n = llano(nombre)
    if not n:
        raise ValueError("Falta decir qué objeto.")
    o = bpy.data.objects.get(str(nombre))
    if o is not None and not es_persona(o) and o.name in vivo.escena().objects:
        return o
    todos = [x for x in vivo.escena().objects if x.type in {"MESH", "CURVE", "EMPTY", "FONT", "SURFACE", "META"} and not es_persona(x) and not x.hide_get()]
    ns = [(x, llano(x.name)) for x in todos]
    pal = [p for p in n.replace("de ", " ").replace("la ", " ").replace("el ", " ").split() if len(p) > 2] or [n]
    for prueba in (lambda m: m == n, lambda m: m.startswith(n) or n.startswith(m), lambda m: n in m or m in n, lambda m: all(p.rstrip("s") in m for p in pal),
                   lambda m: any(p.rstrip("s") in m for p in pal)):
        s = [x for x, m in ns if m and prueba(m)]
        if s:
            return min(s, key=lambda x: (x.matrix_world.translation - Vector(cerca)).length) if cerca is not None else s[0]
    raise ValueError("No encontré «%s». Hay: %s" % (nombre, ", ".join(x.name for x in cosas()[:40]) or "nada"))


def limites(objs):
    lo, hi = Vector((1e9,) * 3), Vector((-1e9,) * 3)
    for o in objs:
        for c in o.bound_box:
            p = o.matrix_world @ Vector(c)
            for i in range(3):
                lo[i], hi[i] = min(lo[i], p[i]), max(hi[i], p[i])
    return lo, hi


def alturas(objs, paso=None):
    """Mapa de alturas visto desde arriba: (xs, ys, H, árbol, mínimo, máximo)."""
    A = arbol_de(objs)
    if A is None:
        raise ValueError("Ese objeto no tiene forma.")
    lo, hi = limites(objs)
    paso = paso or max(.02, min(.05, max(hi.x - lo.x, hi.y - lo.y) / 45))
    xs = np.arange(lo.x + paso / 2, hi.x, paso)
    ys = np.arange(lo.y + paso / 2, hi.y, paso)
    H = np.full((len(xs), len(ys)), np.nan)
    for i, x in enumerate(xs):
        for j, y in enumerate(ys):
            p = A.ray_cast(Vector((x, y, hi.z + .5)), ABAJO)[0]
            if p is not None:
                H[i, j] = p.z
    return xs, ys, H, A, lo, hi


def _nivel(H, a, b, grueso=.03):
    """La altura con más superficie entre a y b."""
    v = H[np.isfinite(H)]
    v = v[(v >= a) & (v <= b)]
    if not len(v):
        return None
    h, e = np.histogram(v, bins=max(1, int(math.ceil((b - a) / grueso))), range=(a, b))
    i = int((h + .5 * np.r_[h[1:], 0] + .5 * np.r_[0, h[:-1]]).argmax())
    c = (e[i] + e[i + 1]) / 2
    return float(np.median(v[np.abs(v - c) < grueso * 1.2]))


def _ejes(o):
    """Las cuatro direcciones de frente posibles de un mueble."""
    R = o.matrix_world.to_3x3().normalized()
    out = []
    for v in (Vector((0, -1, 0)), Vector((0, 1, 0)), Vector((1, 0, 0)), Vector((-1, 0, 0))):
        d = R @ v
        d.z = 0
        if d.length > .3:
            out.append(d.normalized())
    return out or [Vector((0, -1, 0))]


class Asiento:
    """Dónde sentarse: «punto(v)» da un lugar sobre la línea que va del fondo (menor) al borde (mayor)."""

    def __init__(self, o, nivel, frente, u, fondo, borde, respaldo, ancho, piso):
        self.o, self.nivel, self.frente, self.u, self.fondo, self.borde, self.respaldo, self.ancho, self.piso = o, nivel, frente, u, fondo, borde, respaldo, ancho, piso
        self.izq = Vector((-frente.y, frente.x, 0))          # la izquierda de quien se sienta

    def punto(self, v, z=None):
        p = self.izq * self.u + self.frente * v
        p.z = self.nivel if z is None else z
        return p


def asiento(o, desde=None, lado="", hacia=None, ocupados=()):
    """Mira la forma de un mueble y dice dónde se sienta uno. lado: izquierda, centro o derecha, visto de frente."""
    objs = familia(o)
    xs, ys, H, A, lo, hi = alturas(objs)
    niv = _nivel(H, lo.z + .22, lo.z + .85) or _nivel(H, lo.z, hi.z)
    if niv is None:
        raise ValueError("«%s» no tiene dónde sentarse." % o.name)
    X, Y = np.meshgrid(xs, ys, indexing="ij")
    S, alto = np.abs(H - niv) < .055, H > niv + .16
    cs = Vector((float(X[S].mean()), float(Y[S].mean()), 0))
    ejes = _ejes(o)
    if o.get("actor_cosa") in ("silla", "sofa", "sillon"):
        f = ejes[0]
    elif alto.sum() > .02 * S.sum() and o.get("actor_cosa") not in ("cama", "taburete"):
        b = Vector((float(X[alto].mean()), float(Y[alto].mean()), 0)) - cs   # el respaldo; los brazos se anulan entre sí
        f = max(ejes, key=lambda d: -b.dot(d))
    else:                                                    # sin respaldo: hacia donde se pida o hacia quien viene
        meta = Vector(hacia) if hacia is not None else Vector(desde) if desde is not None else None
        d = (meta - cs) if meta is not None else ejes[0]
        d.z = 0
        if o.get("actor_cosa") == "cama" or max(hi.x - lo.x, hi.y - lo.y) > 1.5:   # una cama: por el costado
            largos = sorted(ejes, key=lambda e: abs(e.x) * (hi.x - lo.x) + abs(e.y) * (hi.y - lo.y))[:2]
            f = max(largos, key=lambda e: e.dot(d))
        else:
            f = d.normalized() if d.length > .05 else ejes[0]
    izq = Vector((-f.y, f.x, 0))
    U, V = X * izq.x + Y * izq.y, X * f.x + Y * f.y
    u0, u1 = np.percentile(U[S], [2, 98])
    ancho = float(u1 - u0)
    if ancho < .8:
        u = float((u0 + u1) / 2)
    else:
        a, b, t = u0 + .29, u1 - .29, llano(lado)
        u = a if t.startswith("izq") else b if t.startswith("der") else (a + b) / 2 if t.startswith(("cen", "med")) else \
            max(a, min(b, Vector(desde).dot(izq))) if desde is not None else (a + b) / 2
        otros = [Vector(p).dot(izq) for p in ocupados if abs(Vector(p).dot(f) - float(V[S].mean())) < .6]
        if any(abs(u - q) < .5 for q in otros):              # ya hay alguien: al lado
            libres = [x for x in np.linspace(a, b, 40) if all(abs(x - q) >= .5 for q in otros)]
            if libres:
                u = float(min(libres, key=lambda x: abs(x - u)))
    tira = S & (np.abs(U - u) < .15)
    if tira.sum() < 4:
        tira = S
    paso = abs(xs[1] - xs[0]) if len(xs) > 1 else .03
    fondo, borde = float(V[tira].min() - paso / 2), float(V[tira].max() + paso / 2)
    p = izq * u + f * (borde + .02)
    q = A.ray_cast(Vector((p.x, p.y, niv + .32)), -f, borde - fondo + .45)[0]
    resp = float(q.dot(f)) if q is not None and q.dot(f) < borde - .15 else None
    pf = piso(izq * u + f * (borde + .16) + Vector((0, 0, niv + .05)), objs, lo.z)
    return Asiento(o, niv, f, u, fondo, borde, resp, ancho, pf)


def rayo(origen, d, largo=100.0, ignorar=(), personas=False):
    """Lo primero que se encuentra en una dirección: (punto, normal, objeto) o None."""
    s = vivo.escena()
    dg = bpy.context.evaluated_depsgraph_get()
    ig = {x.name for x in ignorar}
    p, d, queda = Vector(origen), Vector(d).normalized(), largo
    for _ in range(24):
        bien, q, n, _, o, _ = s.ray_cast(dg, p, d, distance=queda)
        if not bien:
            return None
        if o.name not in ig and (personas or not es_persona(bpy.data.objects.get(o.name))) and not o.name.startswith("Ventana"):
            return q, n, bpy.data.objects.get(o.name)
        queda -= (q - p).length + 1e-3
        p = q + d * 1e-3
        if queda <= 0:
            return None
    return None


def piso(p, ignorar=(), si_no=0.0):
    r = rayo(p, ABAJO, 6.0, ignorar)
    return float(r[0].z) if r is not None else float(si_no)


# ------------------------------------------------------------------ mesas y repisas
class Tapa:
    def __init__(self, o, nivel, xs, ys, libre, borde):
        self.o, self.nivel, self.xs, self.ys, self.libre, self.borde = o, nivel, xs, ys, libre, borde


def tapa(o, techo=None, desde_arriba=True):
    """La superficie de arriba de un mueble, donde se apoyan cosas."""
    objs = familia(o)
    xs, ys, H, A, lo, hi = alturas(objs)
    niv = _nivel(H, max(lo.z, hi.z - .06), hi.z + .01) if o.get("actor_cosa") else None
    if niv is None or (np.abs(H - niv) < .02).sum() < .25 * np.isfinite(H).sum():
        niv = _nivel(H, lo.z, hi.z + .01)
    L = np.abs(H - niv) < .03
    # a qué distancia del borde está cada punto
    B = np.zeros(L.shape)
    paso = abs(xs[1] - xs[0]) if len(xs) > 1 else .03
    M, n = L.copy(), 0
    while M.any() and n < 40:
        B[M] += paso
        P = np.pad(M, 1)
        M = M & P[:-2, 1:-1] & P[2:, 1:-1] & P[1:-1, :-2] & P[1:-1, 2:]
        n += 1
    return Tapa(o, float(niv), xs, ys, L, B)


def sitio(t, cerca, radio=.05, evitar=()):
    """El lugar libre de una mesa más cercano a un punto."""
    X, Y = np.meshgrid(t.xs, t.ys, indexing="ij")
    ok = t.libre & (t.borde > min(radio + .015, float(t.borde.max()) * .85))
    ocup = []
    for o in cosas():
        if o == t.o or o in evitar or o.name in {x.name for x in evitar}:
            continue
        fam = familia(o)
        if not fam:
            continue
        lo, hi = limites(fam)
        if abs(lo.z - t.nivel) < .04 and hi.z > t.nivel + .01:
            ocup.append((lo, hi))
    for lo, hi in ocup:
        ok = ok & ~((X > lo.x - radio) & (X < hi.x + radio) & (Y > lo.y - radio) & (Y < hi.y + radio))
    if not ok.any():
        ok = t.libre
    d = (X - cerca[0]) ** 2 + (Y - cerca[1]) ** 2
    d = np.where(ok, d, 1e9)
    i, j = np.unravel_index(int(d.argmin()), d.shape)
    return Vector((float(t.xs[i]), float(t.ys[j]), t.nivel))


def apoyar(o, p):
    """Mueve un objeto para que su base quede en un punto (sin inclinarlo)."""
    fam = familia(o)
    lo, hi = limites(fam)
    M = o.matrix_world.copy()
    M.translation += Vector((p[0] - (lo.x + hi.x) / 2, p[1] - (lo.y + hi.y) / 2, p[2] - lo.z)) if o.get("actor_cosa") is None else \
        Vector((p[0], p[1], p[2])) - M.translation + Vector((0, 0, M.translation.z - lo.z if abs(M.translation.z - lo.z) < .03 else 0))
    o.matrix_world = M


# ------------------------------------------------------------------ camas y otros lugares para echarse
def lecho(o, desde=None):
    """Un lugar largo para echarse: (centro, nivel, hacia dónde queda la cabeza, largo, ancho)."""
    objs = familia(o)
    xs, ys, H, A, lo, hi = alturas(objs)
    niv = _nivel(H, lo.z + .15, lo.z + .85) or _nivel(H, lo.z, hi.z)
    X, Y = np.meshgrid(xs, ys, indexing="ij")
    S, alto = np.abs(H - niv) < .07, H > niv + .16
    ejes = _ejes(o)
    ext = lambda d: float(np.ptp(X[S] * d.x + Y[S] * d.y))
    largo = max(ejes, key=ext)
    lados = [d for d in ejes if abs(d.dot(largo)) > .9]
    if o.get("actor_cosa") == "cama":
        cab = ejes[1]
    else:                                                    # la cabeza va donde el mueble es más alto (cabecera, brazo)
        cs = Vector((float(X[S].mean()), float(Y[S].mean()), 0))
        cab = max(lados, key=lambda d: float((alto * ((X - cs.x) * d.x + (Y - cs.y) * d.y > 0)).sum()))
        if desde is not None and len(lados) > 1:
            a, b = (float((alto * ((X - cs.x) * d.x + (Y - cs.y) * d.y > 0)).sum()) for d in lados[:2])
            if abs(a - b) < .1 * max(a, b, 1):
                cab = lados[0]
    t = X * cab.x + Y * cab.y
    lat = Vector((-cab.y, cab.x, 0))
    w = X * lat.x + Y * lat.y
    S = (H > niv - .07) & (H < niv + .24)                    # las almohadas también son cama
    a, b = np.percentile(t[S], [1, 99])
    c, d = np.percentile(w[S], [1, 99])
    cen = cab * float((a + b) / 2) + lat * float((c + d) / 2)
    cen.z = niv
    return cen, niv, cab, float(b - a), float(d - c)


# ------------------------------------------------------------------ caminos
def camino(a, b, ignorar=(), radio=.22, paso=.10):
    """Por dónde ir de un punto a otro sin atravesar los muebles: lista de puntos."""
    a, b = Vector((a[0], a[1], 0)), Vector((b[0], b[1], 0))
    ig = {x.name for x in ignorar}
    cajas = []
    for o in cosas():
        if o.name in ig or o.get("actor_cosa") in ("alfombra", "cuarto"):
            continue
        for x in familia(o):
            lo, hi = limites([x])
            if hi.z > .12 and lo.z < 1.6 and max(hi.x - lo.x, hi.y - lo.y) < 7:
                cajas.append((lo.x - radio, lo.y - radio, hi.x + radio, hi.y + radio))
    dentro = lambda x, y: any(c[0] < x < c[2] and c[1] < y < c[3] for c in cajas)
    cajas = [c for c in cajas if not (c[0] < a.x < c[2] and c[1] < a.y < c[3]) and not (c[0] < b.x < c[2] and c[1] < b.y < c[3])]

    def libre(p, q):
        n = max(2, int((q - p).length / .05))
        return not any(dentro(*(p.lerp(q, i / n))[:2]) for i in range(n + 1))
    if not cajas or libre(a, b):
        return [a, b]
    x0, y0 = min(a.x, b.x) - 2.5, min(a.y, b.y) - 2.5
    N, M = int((abs(a.x - b.x) + 5) / paso) + 1, int((abs(a.y - b.y) + 5) / paso) + 1
    T = np.zeros((N, M), bool)
    gx, gy = x0 + np.arange(N) * paso, y0 + np.arange(M) * paso
    for c in cajas:
        T |= ((gx > c[0]) & (gx < c[2]))[:, None] & ((gy > c[1]) & (gy < c[3]))[None, :]
    ini, fin = ((int(round((p.x - x0) / paso)), int(round((p.y - y0) / paso))) for p in (a, b))
    T[ini] = T[fin] = False
    abiertos, costo, de = [(0, ini)], {ini: 0.0}, {}
    while abiertos:
        _, n = heapq.heappop(abiertos)
        if n == fin:
            break
        for dx in (-1, 0, 1):
            for dy in (-1, 0, 1):
                m = (n[0] + dx, n[1] + dy)
                if (dx or dy) and 0 <= m[0] < N and 0 <= m[1] < M and not T[m]:
                    c = costo[n] + math.hypot(dx, dy)
                    if c < costo.get(m, 1e9):
                        costo[m], de[m] = c, n
                        heapq.heappush(abiertos, (c + math.hypot(m[0] - fin[0], m[1] - fin[1]), m))
    if fin not in de:
        return [a, b]
    P, n = [b], fin
    while n in de:
        n = de[n]
        P.append(Vector((x0 + n[0] * paso, y0 + n[1] * paso, 0)))
    P[-1] = a
    P.reverse()
    out, i = [P[0]], 0
    while i < len(P) - 1:                                    # endereza las esquinas que sobran
        j = len(P) - 1
        while j > i + 1 and not libre(P[i], P[j]):
            j -= 1
        out.append(P[j])
        i = j
    return out
