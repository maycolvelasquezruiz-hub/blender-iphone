# SPDX-License-Identifier: GPL-2.0-or-later
"""Un personaje como lo piensa un director: los pies en el piso y las manos, la mirada y la boca donde se pida.

Todo se calcula en los ejes del esqueleto: X a la izquierda del personaje, -Y hacia su frente y Z arriba. Para
pasar del mundo a esos ejes están «aca» (puntos) y «giro_aca» (giros).
"""
import math

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree

from . import nucleo
from .nucleo import FRENTE, ID3, X, Z, giro_entre, limitar_giro, mezclar, nor, torsion

DEDOS = [d for d, _ in nucleo.DEDOS]                       # pulgar, índice, medio, anular, meñique
G = math.radians
rx = lambda a: Matrix.Rotation(a, 3, "X")                  # positivo: se inclina hacia adelante
ry = lambda a: Matrix.Rotation(a, 3, "Y")                  # positivo: se inclina hacia su izquierda
rz = lambda a: Matrix.Rotation(a, 3, "Z")                  # positivo: gira hacia su izquierda
SIG = {"l": 1, "r": -1}

# Cuánto se cierra cada dedo, en grados: tres huesos y cuánto se abre hacia los lados.
MANOS = {
    "relajada": [(8, 6, 10, 0), (16, 22, 14, 2), (20, 26, 16, 0), (24, 28, 18, -2), (28, 28, 18, -5)],
    "plana": [(0, 0, 0, 0), (2, 3, 2, 3), (2, 3, 2, 0), (2, 3, 2, -3), (3, 4, 2, -7)],
    "apoyada": [(4, 0, 4, -8), (6, 10, 6, 6), (6, 10, 6, 1), (8, 10, 6, -4), (10, 12, 8, -10)],
    "puno": [(34, 34, 44, 0), (72, 92, 56, 0), (74, 94, 58, 0), (76, 94, 58, 0), (78, 92, 58, 0)],
    "senalar": [(30, 34, 40, 0), (2, 4, 2, 0), (72, 92, 56, 0), (76, 94, 58, 0), (78, 92, 58, 0)],
    "pinza": [(26, 10, 22, 0), (42, 34, 14, 0), (40, 30, 18, 0), (34, 30, 18, -3), (30, 28, 18, -6)],
}


def dedos(nombre):
    return np.array(MANOS[nombre], float)


class Cuadro:
    """Los controles de un instante. «cad»: dónde está la cadera; pel, pec, cab: giros de cadera, pecho y cabeza;
    pies: {lado: (tobillo, giro, hacia dónde apunta la rodilla, giro de la punta)}; brazos: {lado: función}."""

    def __init__(self, cad, pel=ID3, pec=ID3, cab=ID3):
        self.cad, self.pel, self.pec, self.cab = cad, pel, pec, cab
        self.pies, self.brazos, self.dedos = {}, {}, {"l": dedos("relajada"), "r": dedos("relajada")}
        self.cara = np.zeros(len(nucleo.GESTOS), np.float32)
        self.orden = "lr"                                  # qué brazo se calcula primero
        self.t = 0.0


class Cuerpo:
    MUNECA_MAX = 78

    def __init__(self, rig):
        self.rig, self.nombre = rig, rig.name
        self.esq = e = nucleo.Esqueleto(rig)
        self.colocar()
        self.k = e.alto / 1.70                             # tamaño respecto a una persona de 1.70
        self.i = {p: e.indice[n] for p, n in e.m.items() if isinstance(n, str)}
        r = e.r
        self.largo = {}
        for s in "lr":
            self.largo[s] = ((e.cab("ante_" + s) - e.cab("brazo_" + s)).length, (e.cab("mano_" + s) - e.cab("ante_" + s)).length,
                             r["largo_muslo_" + s], r["largo_pierna_" + s])
        self._anchos = None
        medio = "medio1_l" if "medio1_l" in e.m else None
        self.palma = (e.cab(medio) - e.cab("mano_l")).length if medio else .105 * self.k
        self.grueso = self._grueso_mano()
        self._cara()

    def colocar(self):
        """Se llama cada vez que el objeto del personaje cambia de sitio."""
        M = self.M = self.rig.matrix_world.copy()
        self.esc = abs(M.to_scale().z) or 1.0
        self.R, self.Mi = M.to_3x3().normalized(), M.inverted()
        self.Rt = self.R.transposed()

    def _grueso_mano(self):
        """Cuánto hay del hueso a la piel de la palma."""
        e = self.esq
        _, n, _ = self.ejes_mano("l", ID3)
        a, b = e.cab("mano_l"), e.r["mano_l"]
        for o in self.rig.children_recursive:
            if o.type == "MESH" and e.m["mano_l"] in o.vertex_groups:
                g = o.vertex_groups[e.m["mano_l"]].index
                v = [(p.co - a) for p in o.data.vertices if any(x.group == g and x.weight > .6 for x in p.groups)]
                d = [q.dot(n) for q in v if .35 * self.palma < q.dot(b) < .95 * self.palma]
                if len(d) > 10:
                    return max(.008, min(.035, float(np.percentile(d, 90)) / (o.matrix_world.to_scale().z or 1)))
        return .017 * self.k

    # .................................................. del mundo al personaje y al revés
    def aca(self, p):
        return self.Mi @ Vector(p)

    def alla(self, p):
        return self.M @ p

    def dir_aca(self, v):
        return self.Rt @ Vector(v)

    def dir_alla(self, v):
        return self.R @ v

    def giro_aca(self, m):
        return self.Rt @ m

    def giro_alla(self, m):
        return self.R @ m

    # .................................................. la cara: boca y ojos
    def _cara(self):
        """Dónde quedan la boca y los ojos respecto a la cabeza, mirando qué puntos mueven los gestos."""
        e, k = self.esq, self.k
        c = e.cab("cabeza")
        self.boca0 = Vector((0, -.108, -.028)) * k + c
        self.ojos0 = Vector((0, -.095, .037)) * k + c
        for o in e.mallas:
            kb = o.data.shape_keys.key_blocks
            n = len(o.data.vertices)
            base = np.empty(n * 3, np.float32)
            kb[0].data.foreach_get("co", base)
            base = base.reshape(-1, 3)

            def mueve(nombre, tope=.5):
                b = kb.get(nombre)
                if b is None:
                    return None
                a = np.empty(n * 3, np.float32)
                b.data.foreach_get("co", a)
                d = np.linalg.norm(a.reshape(-1, 3) - base, axis=1)
                return base[d > d.max() * tope] if d.max() > 1e-5 else None
            Mo = (self.rig.matrix_world.inverted() @ o.matrix_world) if o.parent is None else o.matrix_local
            b = mueve("mouthFunnel")
            if b is not None:
                self.boca0 = Mo @ Vector((0, float(b[:, 1].min()) + .003, float(b[:, 2].mean())))
            ojos = [mueve("eyeLookOut" + s) for s in ("Left", "Right")]
            if all(x is not None for x in ojos):
                self.ojos0 = Mo @ Vector(np.mean([x.mean(0) for x in ojos], 0))
            if b is not None:
                break

    def en_cabeza(self, punto0, g, p):
        """Un punto de la cabeza en reposo, llevado a donde está la cabeza ahora."""
        i = self.i["cabeza"]
        return p[i] + (g[i] @ self.esq.reposo[i].transposed()) @ (punto0 - self.esq.cabeza_h[i])

    # .................................................. leer cómo está ahora
    def leer(self):
        """Los controles con que se reproduce la pose que tiene puesta."""
        pb, e = self.rig.pose.bones, self.esq
        D = lambda parte: pb[e.m[parte]].matrix.to_3x3().normalized() @ e.reposo[self.i[parte]].transposed()
        col = e.m.get("columna")
        pec = pb[col[-1]].matrix.to_3x3().normalized() @ e.reposo[e.indice[col[-1]]].transposed() if col else D("pelvis")
        c = Cuadro(pb[e.m["pelvis"]].head.copy(), D("pelvis"), pec, D("cabeza"))
        for s in "lr":
            clav = D("clav_" + s) if "clav_" + s in e.m else pec
            U, F, H = D("brazo_" + s), D("ante_" + s), D("mano_" + s)
            pt = pec.transposed()
            c.brazos[s] = self.fijo(s, pt @ U, pt @ F, pt @ H, pt @ clav)
            c.dedos[s] = self._leer_dedos(s, H)
            pie = D("pie_" + s)
            rod, cad, tob = (pb[e.m[p + s]].head for p in ("pierna_", "muslo_", "pie_"))
            u = nor(tob - cad, -Z)
            h = rod - (cad + u * (rod - cad).dot(u))
            hacia = nor(h) if h.length > .012 * self.k else nor(D("muslo_" + s) @ FRENTE)
            c.pies[s] = (tob.copy(), pie, hacia, D("punta_" + s) if "punta_" + s in e.m else pie)
        for sk, idx in e.claves[:1]:
            for j, g in enumerate(idx):
                if g >= 0:
                    c.cara[g] = sk.key_blocks[j].value
        return c

    def _leer_dedos(self, s, H):
        """Los giros de los dedos respecto a la mano (se guardan tal cual, no en grados)."""
        pb, e = self.rig.pose.bones, self.esq
        out = {}
        for d in DEDOS:
            for k in (1, 2, 3):
                p = "%s%d_%s" % (d, k, s)
                if p in e.m:
                    out[p] = H.transposed() @ (pb[e.m[p]].matrix.to_3x3().normalized() @ e.reposo[self.i[p]].transposed())
        return out

    # .................................................. brazos
    def giro_mano(self, s, hacia, palma):
        """El giro de una mano que apunta «hacia» y cuya palma mira a «palma»."""
        r = self.esq.r
        hacia = nor(Vector(hacia))
        n = Vector(palma) - hacia * hacia.dot(Vector(palma))
        n = nor(n, hacia.orthogonal())
        lado = n.cross(hacia) if s == "l" else hacia.cross(n)      # del meñique al índice
        return giro_entre(r["mano_" + s], r["palma_" + s], hacia, lado)

    def ejes_mano(self, s, H):
        """(hacia dónde apunta, hacia dónde mira la palma, del meñique al índice) de una mano girada H."""
        r = self.esq.r
        h, l = nor(H @ r["mano_" + s]), nor(H @ r["palma_" + s])
        n = nor(h.cross(l) if s == "l" else l.cross(h))
        return h, n, nor(n.cross(h) if s == "l" else h.cross(n))

    def fijo(self, s, U, F, H, clav=None):
        """Un brazo tal como está respecto al pecho."""
        return lambda c: (c.pec @ U, c.pec @ F, c.pec @ H, c.pec @ clav if clav is not None else None)

    def colgado(self, s, abre=9.0, dobla=20.0, atras=3.0, gira=0.0, columpio=0.0):
        """El brazo suelto al costado. columpio: grados hacia adelante, para caminar."""
        r, sg = self.esq.r, SIG[s]

        def brazo(v, ab):
            ut = v @ (rx(-G(columpio - atras)) @ (ry(-sg * G(ab)) @ Vector((0, 0, -1))))
            ej = nor(v @ Vector((-1, sg * .12, 0)))          # el codo dobla hacia adelante
            ej = nor(ej - ut * ej.dot(ut))
            ft = Quaternion(ej, G(dobla + max(0.0, columpio) * .55)).to_matrix() @ ut
            return ut, ej, nor(ft + v @ Vector((-sg * .10, 0, 0)))

        def f(c):
            g = c.pec.to_euler("ZYX").z                      # cuelga derecho aunque el pecho se incline un poco
            v = mezclar(rz(g), c.pec, .35)
            ab = abre
            ut, ej, ft = brazo(v, ab)
            for _ in range(3):                               # la mano cae por fuera de la falda o de la cadera
                falta = self._dentro_de_la_ropa(c, s, ut, ft)
                if falta <= 0:
                    break
                ab = min(42.0, ab + math.degrees(falta))
                ut, ej, ft = brazo(v, ab)
            ej2 = nor(ut.cross(ft), ej)
            U, F = giro_entre(r["brazo_" + s], r["codo_" + s], ut, ej2), giro_entre(r["ante_" + s], r["codo_" + s], ft, ej2)
            H = self.giro_mano(s, nor(ft + Vector((0, 0, -.25))), v @ (rz(sg * G(-14 + gira)) @ Vector((-sg, 0, 0))))
            F2, H2 = self._repartir(s, F, H)
            return U, F2, H2, self._sube_hombro(s, c.pec, ut)
        return f

    def _ancho(self):
        """Hasta dónde llegan de costado la cadera y la ropa a cada altura (desde la cadera, de abajo hacia arriba)."""
        if self._anchos is None:
            e, k = self.esq, self.k
            c, z = e.cab("pelvis"), np.arange(-.46, .10, .02) * k
            w = np.zeros(len(z))
            brazos = []
            for s in "lr":                                   # los brazos no cuentan
                m = e.cab("mano_" + s)
                brazos += [(e.cab("ante_" + s) - c, m - c), (m - c, m + e.r["mano_" + s] * self.palma * 2 - c)]
            for o in self.rig.children_recursive:
                if o.type != "MESH" or o.hide_get() or not o.vertex_groups:
                    continue
                p = np.empty(len(o.data.vertices) * 3, np.float32)
                o.data.vertices.foreach_get("co", p)
                T = np.array(self.Mi @ o.matrix_world)
                p = p.reshape(-1, 3) @ T[:3, :3].T + T[:3, 3] - np.array(c)
                p = p[(p[:, 2] > z[0] - .01 * k) & (p[:, 2] < z[-1] + .01 * k)]
                for a, b in brazos:
                    a, u = np.array(a), np.array(b) - np.array(a)
                    q = p - a
                    q -= np.clip(q @ u / max(1e-9, u @ u), 0, 1)[:, None] * u
                    p = p[(q * q).sum(1) > (.10 * k) ** 2]
                np.maximum.at(w, np.clip(np.rint((p[:, 2] - z[0]) / (.02 * k)).astype(int), 0, len(z) - 1), np.abs(p[:, 0]))
            self._anchos = z, w
        return self._anchos

    def _dentro_de_la_ropa(self, c, s, ut, ft):
        """Cuánto (en radianes de brazo) le falta a una mano colgada para quedar por fuera de la ropa."""
        z, w = self._ancho()
        S, a, b = c.P[self.i["brazo_" + s]], *self.largo[s][:2]
        W, h, R = S + ut * a + ft * b, nor(ft + Vector((0, 0, -.25))), c.pel.transposed()
        falta = -1.0
        for d in (0, 1.0, 1.9):
            p = W + h * self.palma * d
            q = R @ (p - c.P[self.i["pelvis"]])
            falta = max(falta, (float(np.interp(q.z, z, w)) + .034 * self.k - SIG[s] * q.x) / max(.1, (S - p).length))
        return falta

    def _repartir(self, s, base, H):
        """La muñeca casi no gira sola: giran los huesos del antebrazo. Devuelve antebrazo y mano posibles."""
        fr = self.esq.r["ante_" + s]
        rel = limitar_giro(base.transposed() @ H, 160)
        tw = max(-1.95, min(1.95, torsion(rel, fr)))
        doblez = limitar_giro(Quaternion(fr, -tw).to_matrix() @ rel, self.MUNECA_MAX)
        return base @ Quaternion(fr, tw * .6).to_matrix(), base @ Quaternion(fr, tw).to_matrix() @ doblez

    def hombro(self, c, s, clav):
        """Dónde queda la articulación del hombro si la clavícula gira «clav»."""
        e = self.esq
        if "clav_" + s not in e.m:
            return c.P[self.i["brazo_" + s]]
        j = self.i["clav_" + s]
        return c.P[j] + clav @ (e.cab("brazo_" + s) - e.cabeza_h[j])

    def _sube_hombro(self, s, pec, ut, sobra=0.0):
        """Al levantar el brazo sube el hombro; si falta un poco para llegar, se adelanta."""
        sube = math.asin(max(-1, min(1, (pec.transposed() @ ut).z)))
        k = max(0.0, min(1.0, (sube + G(5)) / G(85))) - max(0.0, min(1.0, (-sube - G(20)) / G(65))) * .27
        R = ry(-SIG[s] * G(24) * k)
        if sobra > 0:
            R = rz(-SIG[s] * G(min(18, sobra * 220))) @ R
        return pec @ R

    def alcanzar(self, s, muneca, H, codo=None, clav_quieta=False):
        """Un brazo que lleva la muñeca a un punto (función del cuadro, para que lo siga aunque el cuerpo se mueva).
        muneca y H: valores o funciones del cuadro. codo: hacia dónde apunta el codo; vacío: el más cómodo."""
        memoria = {}

        def f(c):
            W = muneca(c) if callable(muneca) else muneca
            Hw = H(c) if callable(H) else H
            h = codo(c) if callable(codo) else codo
            if h is None:
                if "h" not in memoria:                       # se busca una vez; después lo sigue, sin saltos
                    memoria["h"] = c.pec.transposed() @ self._codo_comodo(c, s, W, Hw)
                h = c.pec @ memoria["h"]
            return self._ik(c, s, W, Hw, h, clav_quieta)[:4]
        f.falta = lambda c: self._ik(c, s, muneca(c) if callable(muneca) else muneca, H(c) if callable(H) else H, Vector((0, .3, -1)), clav_quieta)[4]
        return f

    def _ik(self, c, s, W, H, codo, clav_quieta=False):
        r, (a, b, _, _) = self.esq.r, self.largo[s]
        clav, falta = c.pec, 0.0
        for _ in range(3):
            S = self.hombro(c, s, clav)
            v = W - S
            d = v.length
            falta = max(0.0, d - (a + b) * .998)
            d = max(math.sqrt(a * a + b * b - 2 * a * b * math.cos(G(32))), min((a + b) * .998, d))
            u = nor(v, -Z)
            h = codo - u * codo.dot(u)
            h = nor(h, u.orthogonal())
            x = (a * a - b * b + d * d) / (2 * d)
            E = S + u * x + h * math.sqrt(max(0.0, a * a - x * x))
            ut = nor(E - S)
            if clav_quieta:
                break
            clav = self._sube_hombro(s, c.pec, ut, max(0.0, v.length - (a + b) * .93))
        ft = nor(S + u * d - E)
        ej = nor(ut.cross(ft), nor(u.cross(h)))
        U, base = giro_entre(r["brazo_" + s], r["codo_" + s], ut, ej), giro_entre(r["ante_" + s], r["codo_" + s], ft, ej)
        F, H2 = self._repartir(s, base, H)
        return U, F, H2, clav, falta, E, base

    def _codo_comodo(self, c, s, W, H):
        """Prueba varias posturas del codo y se queda con la que menos fuerza la muñeca y no atraviesa el cuerpo."""
        sg, k, fr = SIG[s], self.k, self.esq.r["ante_" + s]
        pref = nor(c.pec @ Vector((sg * .42, .28, -1)))
        S = self.hombro(c, s, c.pec)
        u = nor(W - S, -Z)
        p0 = nor(pref - u * pref.dot(u), u.orthogonal())
        mejor, costo = p0, 1e9
        A, B = c.P[self.i["pelvis"]], c.P[self.i["cuello"]] if "cuello" in self.i else c.P[self.i["cabeza"]]
        for g in range(-110, 111, 10):
            h = Quaternion(u, G(g)).to_matrix() @ p0
            U, F, H2, clav, falta, E, base = self._ik(c, s, W, H, h)
            rel = base.transposed() @ H
            tw = torsion(rel, fr)
            dobla = limitar_giro(Quaternion(fr, -tw).to_matrix() @ rel, 179).to_quaternion()
            dobla = 2 * math.acos(min(1, abs(dobla.w)))
            x = (dobla / G(55)) ** 2 + (abs(tw) / G(80)) ** 2 * .8 + (g / 75) ** 2 * .9
            for q, radio in ((E, .195), (E.lerp(W, .4), .165)):          # lejos del tronco
                t = max(0.0, min(1.0, (q - A).dot(B - A) / max(1e-6, (B - A).length_squared)))
                dist = (q - A.lerp(B, t)).length
                x += max(0.0, radio * k - dist) / (.05 * k) * 1.5
            x += max(0.0, ((E - S).z / k + .15) / .15) ** 2 * .9            # el codo queda más abajo que el hombro
            if x < costo:
                costo, mejor = x, h
        return mejor

    # .................................................. dedos
    def _poner_dedos(self, D, s, H, v):
        e = self.esq
        r = e.r
        if isinstance(v, dict):                                # tal como se leyeron
            for p, m in v.items():
                D[p] = H @ m
            return
        _, n, lat = self.ejes_mano(s, H)
        sg = SIG[s]
        for d, g in zip(DEDOS, v):
            pa = H
            if d == "pulgar":
                if "pulgar1_" + s not in r:
                    continue
                eje = nor((H @ r["pulgar1_" + s]).cross(n), lat)     # se cierra hacia la palma
                pa = Quaternion(n, G(g[3]) * sg).to_matrix() @ pa
                for k in (1, 2, 3):
                    p = "pulgar%d_%s" % (k, s)
                    if p in r:
                        pa = Quaternion(eje, G(g[k - 1])).to_matrix() @ pa
                        D[p] = pa
                continue
            pa = Quaternion(n, G(g[3]) * sg).to_matrix() @ pa
            for k in (1, 2, 3):
                p = "%s%d_%s" % (d, k, s)
                if p not in r:
                    break
                pa = Quaternion(lat, G(g[k - 1]) * -sg).to_matrix() @ pa
                D[p] = pa

    def cerrar_en(self, s, W, H, arbol, radio=.0078, minimo=None):
        """Cierra los dedos hasta tocar un objeto. arbol: BVH en los ejes del personaje. Devuelve los grados."""
        e, sg, radio = self.esq, SIG[s], radio * self.k
        r = e.r
        _, n, lat = self.ejes_mano(s, H)
        rel, out = dedos("relajada"), dedos("relajada")
        im = self.i["mano_" + s]

        def dista(p):
            q, nn, _, d = arbol.find_nearest(p)
            if q is None:
                return 1.0
            return -d if (p - q).dot(nn) < 0 and d < .03 else d
        for fila, d in enumerate(DEDOS):
            p1 = "%s1_%s" % (d, s)
            if p1 not in self.i:
                continue
            base = W + H @ (e.cabeza_h[self.i[p1]] - e.cabeza_h[im])
            pa = H
            pulgar = d == "pulgar"
            eje = nor((H @ r[p1]).cross(n), lat) if pulgar else lat * -sg
            topes = (42, 40, 60) if pulgar else (82, 100, 66)
            toco = False
            for k in (1, 2, 3):
                p = "%s%d_%s" % (d, k, s)
                if p not in self.i:
                    break
                i = self.i[p]
                sig = "%s%d_%s" % (d, k + 1, s)
                hueso = (e.cabeza_h[self.i[sig]] if sig in self.i else e.cola[i]) - e.cabeza_h[i]
                g, ult = (-6 if k == 1 else 0), None
                while g <= topes[k - 1]:
                    m = Quaternion(eje, G(g)).to_matrix() @ pa
                    v = m @ hueso
                    if min(dista(base + v * t) for t in (.45, .8, 1.0)) < radio:
                        toco = True
                        break
                    ult = g
                    g += 4
                g = ult if ult is not None else (-6 if k == 1 else 0)
                if not toco and g >= topes[k - 1] - 4:       # no encontró nada que tocar: queda natural
                    g = rel[fila][k - 1] * 1.6
                out[fila][k - 1] = g
                pa = Quaternion(eje, G(g)).to_matrix() @ pa
                base = base + pa @ hueso
            out[fila][3] = 0
        return out

    # .................................................. la mirada
    def mirar(self, c, punto, mitad=.72, tope=(68, 38)):
        """Cabeza y ojos hacia un punto. Devuelve (giro de la cabeza, (ojos a su izquierda, ojos arriba) en grados)."""
        P, Gi = self._tronco(c, c.pec)
        o = self.en_cabeza(self.ojos0, Gi, P)
        v = c.pec.transposed() @ nor(punto - o, FRENTE)
        izq, arr = math.degrees(math.atan2(v.x, -v.y)), math.degrees(math.asin(max(-1, min(1, v.z))))
        # Con los ojos hace lo chico; la cabeza, lo grande.
        a = lambda x, lim: max(-lim, min(lim, x * mitad if abs(x) > 12 else x * .45))
        ci, ca = a(izq, tope[0]), a(arr, tope[1])
        oi, oa = max(-30, min(30, izq - ci)), max(-24, min(20, arr - ca))
        return c.pec @ rz(G(ci)) @ rx(-G(ca)) @ ry(-G(ci) * .06), (oi, oa)

    @staticmethod
    def ojos_a_gestos(cara, oi, oa):
        """Suma a la cara hacia dónde miran los ojos (grados a su izquierda y hacia arriba)."""
        N = nucleo.N_GESTOS
        c = cara.copy()
        for n in ("In", "Out", "Up", "Down"):
            for l in ("Left", "Right"):
                c[N["eyeLook%s%s" % (n, l)]] *= .25
        x, y = min(1, abs(oi) / 27), min(1, abs(oa) / 22)
        c[N["eyeLookOutLeft" if oi > 0 else "eyeLookInLeft"]] = x
        c[N["eyeLookInRight" if oi > 0 else "eyeLookOutRight"]] = x
        for l in ("Left", "Right"):
            c[N[("eyeLookUp" if oa > 0 else "eyeLookDown") + l]] = y
            if oa < 0:                                        # al mirar abajo el párpado acompaña
                c[N["eyeBlink" + l]] = max(c[N["eyeBlink" + l]], y * .28)
        return c

    # .................................................. armar el cuerpo
    def _tronco(self, c, cab):
        e = self.esq
        D = {"pelvis": c.pel, "cabeza": cab, "cuello": mezclar(c.pec, cab, .45), "clav_l": c.pec, "clav_r": c.pec}
        g, p = self._armar(D, c)
        return p, g

    def _armar(self, D, c):
        e = self.esq
        col = e.m.get("columna", [])
        m0 = e.m
        e.m = dict(m0)
        D = dict(D)
        for j, n in enumerate(col):
            e.m["_" + n], D["_" + n] = n, mezclar(c.pel, c.pec, (j + 1) / len(col))
        try:
            return e.armar({k: v for k, v in D.items() if k in e.m}, c.cad)
        finally:
            e.m = m0

    def _pierna(self, D, P, s, tob, pie, hacia, punta):
        r, (_, _, a, b) = self.esq.r, self.largo[s]
        H = P[self.i["muslo_" + s]]
        v = tob - H
        d = max(math.sqrt(a * a + b * b - 2 * a * b * math.cos(G(28))), min((a + b) * .9995, v.length))
        u = nor(v, -Z)
        h = nor(hacia - u * hacia.dot(u), nor(FRENTE - u * u.dot(FRENTE), X))
        x = (a * a - b * b + d * d) / (2 * d)
        K = H + u * x + h * math.sqrt(max(0.0, a * a - x * x))
        um, up = nor(K - H), nor(H + u * d - K)
        ej = nor(h.cross(u), X)
        D["muslo_" + s], D["pierna_" + s] = giro_entre(r["muslo_" + s], X, um, ej), giro_entre(r["pierna_" + s], X, up, ej)
        D["pie_" + s] = pie
        if "punta_" + s in self.esq.m:
            D["punta_" + s] = punta if punta is not None else pie
        return max(0.0, v.length - (a + b))

    def resolver(self, c):
        """De los controles a lo que guarda Blender: (giros, lugares). Deja en c.P y c.g dónde quedó cada hueso."""
        c.P, c.g = self._tronco(c, c.cab)
        D = {"pelvis": c.pel, "cabeza": c.cab, "cuello": mezclar(c.pec, c.cab, .45), "clav_l": c.pec, "clav_r": c.pec}
        c.D, c.manos = D, {}
        for s in "lr":
            self._pierna(D, c.P, s, *c.pies[s])
        c.g, c.P = self._armar(D, c)
        for s in c.orden:
            U, F, H, clav = c.brazos[s](c)
            clav = clav if clav is not None else c.pec
            D["clav_" + s], D["brazo_" + s], D["ante_" + s], D["mano_" + s] = clav, U, F, H
            self._poner_dedos(D, s, H, c.dedos[s])
            e, S = self.esq, self.hombro(c, s, clav)
            c.manos[s] = (S + U @ (e.cab("ante_" + s) - e.cab("brazo_" + s)) + F @ (e.cab("mano_" + s) - e.cab("ante_" + s)), H)
        c.g, c.P = self._armar(D, c)
        return self.esq.locales(c.g, c.P)

    def escribir(self, c):
        q, loc = self.resolver(c)
        self.esq.escribir(q, loc)
        self.esq.poner_gestos(np.clip(c.cara, 0, 1))
        return q, loc

    def muneca(self, c, s):
        return c.P[self.i["mano_" + s]]

    # .................................................. medir la piel y la ropa de verdad
    def puntos_piel(self, partes):
        """Dónde quedaron, en los ejes del personaje, los puntos de piel y ropa que mueven ciertos huesos."""
        dg = bpy.context.evaluated_depsgraph_get()
        quiero = set()
        for p in partes:
            n = self.esq.m.get(p)
            quiero.update(n if isinstance(n, list) else [n] if n else [])
        out = []
        for o in self.rig.children_recursive:
            if o.type != "MESH" or not o.vertex_groups or o.hide_get():
                continue
            cuales = self._de_quien(o)
            nombres = [g.name for g in o.vertex_groups]
            si = np.array([n in quiero for n in nombres] + [False])[cuales]
            if not si.any():
                continue
            oe = o.evaluated_get(dg)
            me = oe.to_mesh()
            if len(me.vertices) == len(si):
                co = np.empty(len(si) * 3, np.float32)
                me.vertices.foreach_get("co", co)
                T = np.array(self.Mi @ o.matrix_world)
                out.append((co.reshape(-1, 3)[si]) @ T[:3, :3].T + T[:3, 3])
            oe.to_mesh_clear()
        return np.concatenate(out) if out else np.zeros((0, 3))

    def arbol_piel(self, sin=(), pelo=False):
        """La forma de la piel y la ropa como están ahora, en los ejes del personaje. sin: partes que no cuentan."""
        dg = bpy.context.evaluated_depsgraph_get()
        fuera = {n for p, n in self.esq.m.items() if isinstance(n, str) and p in sin}
        V, F = [], []
        for o in self.rig.children_recursive:
            if o.type != "MESH" or o.hide_get() or not pelo and any(x in o.name.lower() for x in ("pelo", "hair", "cabello")):
                continue
            nombres = [g.name for g in o.vertex_groups]
            no = np.array([n in fuera for n in nombres] + [False])[self._de_quien(o)]
            oe = o.evaluated_get(dg)
            me = oe.to_mesh()
            T, n = self.Mi @ o.matrix_world, len(V)
            V += [T @ v.co for v in me.vertices]
            F += [[n + i for i in p.vertices] for p in me.polygons if len(me.vertices) != len(no) or not any(no[i] for i in p.vertices)]
            oe.to_mesh_clear()
        return BVHTree.FromPolygons(V, F) if F else None

    _dueno = {}

    def _de_quien(self, o):
        """Qué hueso mueve más cada punto de una malla (se calcula una vez)."""
        clave = (o.data.name, len(o.data.vertices), len(o.vertex_groups))
        if clave not in Cuerpo._dueno:
            v = np.full(len(o.data.vertices), -1)
            for p in o.data.vertices:
                if p.groups:
                    v[p.index] = max(p.groups, key=lambda g: g.weight).group
            Cuerpo._dueno[clave] = v
        return Cuerpo._dueno[clave]


def arbol_de(objetos, matriz=None):
    """Un BVH con la forma de uno o varios objetos (con sus modificadores), en el mundo o en otros ejes."""
    dg = bpy.context.evaluated_depsgraph_get()
    V, F = [], []
    for o in objetos:
        if o.type not in {"MESH", "CURVE", "SURFACE", "FONT", "META"}:
            continue
        oe = o.evaluated_get(dg)
        me = oe.to_mesh()
        if me is None or not len(me.polygons):
            oe.to_mesh_clear()
            continue
        T = (matriz @ oe.matrix_world) if matriz is not None else oe.matrix_world
        n = len(V)
        V += [T @ v.co for v in me.vertices]
        F += [[n + i for i in p.vertices] for p in me.polygons]
        oe.to_mesh_clear()
    return BVHTree.FromPolygons(V, F) if F else None
