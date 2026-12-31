# SPDX-License-Identifier: GPL-2.0-or-later
"""Convierte pasos sencillos («siéntate en la silla», «toma café», «mira a Sondra») en una pose o una animación.

Cada parte del cuerpo tiene su pista en el tiempo (cadera, pecho, cabeza, manos, pies, cara). Un paso pone en las
pistas a dónde hay que llegar; entre paso y paso se mezcla suave y las manos y los pies llegan exactos. Para una foto
se usa solo el final; para un video, todos los cuadros quedan guardados como una toma, igual que las que se actúan.
"""
import inspect
import json
import math
import re

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

from . import escena, lugares, nucleo, objetos, vivo
from .cuerpo import DEDOS, G, MANOS, SIG, Cuadro, Cuerpo, arbol_de, dedos, rx, ry, rz
from .lugares import llano
from .nucleo import FRENTE, ID3, N_GESTOS, X, Z, mezclar, nor

suave = lambda u: u * u * (3 - 2 * u)
arranca = lambda u: u * u * (2 - u)                         # lento al empezar
frena = lambda u: 1 - (1 - u) ** 2 * (1 + u)               # lento al llegar
fijo = lambda v: (lambda c: v)
NADA = np.zeros(len(nucleo.GESTOS), np.float32)
T3 = lambda p, R: Matrix.Translation(p) @ R.to_4x4()


def cara_de(**g):
    v = NADA.copy()
    for k, x in g.items():
        for n in ([k] if k in N_GESTOS else [k + "Left", k + "Right"]):
            v[N_GESTOS[n]] = x
    return v


# ------------------------------------------------------------------ mezclas
def m_brazo(a, b, k):
    return tuple(mezclar(x, y, k) for x, y in zip(a, b))


def m_dir(a, b, k):
    """De una dirección a otra girando parejo."""
    g = a.angle(b, 0.0)
    if g < 1e-4:
        return b.copy()
    eje = a.cross(b) if g < 3.0 else (Z if abs(a.z) < .9 else X)
    return Quaternion(nor(eje), g * k) @ a


def m_pie(a, b, k, alza=0.0):
    p = a[0].lerp(b[0], k)
    p.z += alza * math.sin(math.pi * k)
    return p, mezclar(a[1], b[1], k), m_dir(a[2], b[2], k), mezclar(a[3] or a[1], b[3] or b[1], k)


def m_cab(a, b, k):
    return mezclar(a[0], b[0], k), tuple(x + (y - x) * k for x, y in zip(a[1], b[1]))


class Pista:
    """Un control a lo largo del tiempo. Cada valor es una función del cuadro: así una mano sigue a lo que toca."""

    def __init__(self, inicial, mezcla):
        self.inicial, self.mezcla, self.tramos = inicial, mezcla, []

    def poner(self, t0, t1, valor, curva=suave, mezcla=None):
        self.tramos = [x for x in self.tramos if x[0] < t0 or x[1] <= t0 + 1e-6]
        self.tramos.append((t0, max(t1, t0 + 1e-4), valor, curva, mezcla or self.mezcla))

    def en(self, t, c):
        base, i0 = self.inicial, 0
        for i, x in enumerate(self.tramos):
            if t >= x[1]:
                base, i0 = x[2], i + 1
        v = base(c)
        for t0, t1, val, curva, mz in self.tramos[i0:]:
            if t > t0:
                v = mz(v, val(c), curva(min(1.0, (t - t0) / (t1 - t0))))
        return v

    def valor(self, t):
        """La función vigente en un instante (para volver después a ella)."""
        v = self.inicial
        for x in self.tramos:
            if t >= x[0]:
                v = x[2]
        return v


class Cosa:
    """Un objeto que se toma, se lleva y se deja."""

    def __init__(self, o):
        self.o, self.tramos = o, [(-1.0, None, o.matrix_world.copy())]

    def quieta(self, t, M):
        self.tramos.append((t, None, M))

    def en_mano(self, t, s, G_):
        self.tramos.append((t, s, G_))

    def tramo(self, t):
        return [x for x in self.tramos if x[0] <= t + 1e-6][-1]


SINONIMOS = {
    "sentarse": "sentate siente sentarse sienta sentar sit siéntate", "pararse": "levantarse levantate parate ponerse_de_pie de_pie estar_de_pie parar pararse",
    "acostarse": "echarse acostarse acuestate echate recostarse tumbarse dormir", "caminar": "camina caminar ir ir_a acercarse andar correr",
    "girar": "gira girar voltear voltearse", "agarrar": "agarra agarrar coger tomar_objeto sostener recoger levantar_objeto",
    "sujetar": "sujetar tocar_objeto mano_en_objeto", "beber": "beber bebe tomar toma sorber tomar_cafe dar_un_sorbo",
    "dejar": "dejar deja poner_en colocar", "soltar": "soltar suelta bajar_mano relajar_brazo bajar_brazos relajar", "pon_mano": "pon_mano tocar toca apoyar_mano mano_en poner_mano acariciar",
    "brazos": "brazos cruzar_brazos pose_de_brazos", "mirar": "mirar mira ver", "cara": "cara expresion gesto emocion", "inclinar": "inclinar inclinarse agacharse",
    "hablar": "hablar habla decir di", "asentir": "asentir si", "negar": "negar no", "saludar": "saludar saluda", "esperar": "esperar espera quieto pausa",
    "senalar": "senalar señalar apuntar", "telefono": "telefono hablar_por_telefono llamar", "pierna": "pierna piernas", "abrazar": "abrazar abraza",
}


class Obra:
    """Lo que hace un personaje en un pedido."""

    def __init__(self, rig, animar):
        self.rig, self.animar = rig, animar
        self.C = C = Cuerpo(rig)
        self.t, self.t_foto, self.notas, self.cosas = 0.0, None, [], {}
        self.orden, self.creados = "rl", []
        c = C.leer()
        C.resolver(c)
        rel = c.pec.transposed() @ c.cab
        self.p = {"cad": Pista(fijo(c.cad), lambda a, b, k: a.lerp(b, k)), "pel": Pista(fijo(c.pel), mezclar), "pec": Pista(fijo(c.pec), mezclar),
                  "extra": Pista(fijo(ID3), mezclar), "cab": Pista(self._cabeza_rel(rel), m_cab), "cara": Pista(fijo(c.cara), lambda a, b, k: a + (b - a) * k),
                  "boca": Pista(fijo(NADA), lambda a, b, k: a + (b - a) * k)}
        for s in "lr":
            self.p["brazo_" + s] = Pista(c.brazos[s], m_brazo)
            self.p["dedos_" + s] = Pista(fijo(c.dedos[s]), lambda a, b, k, s=s: self._m_dedos(s, a, b, k))
            self.p["pie_" + s] = Pista(fijo(c.pies[s]), m_pie)
        self._estado(c)
        q = np.empty(len(rig.pose.bones) * 4, np.float32)
        rig.pose.bones.foreach_get("rotation_quaternion", q)
        if np.abs(np.abs(q.reshape(-1, 4)[:, 0]) - 1).max() < 1e-4:     # recién traído, con los brazos abiertos: se para natural
            cad, pel, pec, pies = self._parado(self.lugar, self.rumbo)
            for n, v in (("cad", cad), ("pel", pel), ("pec", pec)):
                self.p[n].inicial = fijo(v)
            for s in "lr":
                self.p["pie_" + s].inicial, self.p["brazo_" + s].inicial = fijo(pies[s]), C.colgado(s)
                self.p["dedos_" + s].inicial = fijo(dedos("relajada"))

    # .................................................. cómo está al empezar
    def _estado(self, c):
        C = self.C
        a, b = C.largo["l"][2:]
        f, arriba = c.pel @ FRENTE, c.pel @ Z
        bajo = min(c.pies[s][0].z for s in "lr")
        self.piso = bajo - C.esq.alto_tobillo
        alto = (c.P[C.i["muslo_l"]].z + c.P[C.i["muslo_r"]].z) / 2 - bajo
        self.postura = "acostado" if arriba.z < .5 else "sentado" if alto < .80 * (a + b) else "de_pie"
        if self.postura == "acostado":
            f = -(arriba if f.z > 0 else -arriba)
        self.rumbo = math.atan2(f.x, -f.y)
        self.lugar = Vector((c.cad.x, c.cad.y, 0)) if self.postura != "sentado" else (c.pies["l"][0] + c.pies["r"][0]) / 2
        self.tiene, self.mueble = {"l": None, "r": None}, ""
        g = estado(self.rig)
        self.mueble = g.get("mueble", "") if g.get("postura") == self.postura else ""
        if g.get("postura") == self.postura and len(g.get("pecho", ())) == 4:   # se había inclinado para alcanzar algo: ya puede volver
            base = c.pel @ Quaternion(g["pecho"]).to_matrix()
            E = c.pec @ base.transposed()
            if E.to_quaternion().angle < G(75):
                self.p["pec"].inicial, self.p["extra"].inicial = fijo(base), fijo(E)
        for s in "lr":
            o = bpy.data.objects.get(g.get("tiene", {}).get(s) or "")
            if o is not None and (any(x.name.startswith(AGARRE) and x.target == self.rig and x.subtarget == "hand_" + s for x in o.constraints)
                                  or (self.C.aca(o.matrix_world.translation) - c.manos[s][0]).length < .55):
                self.tiene[s] = q = self.cosa(o)
                q.en_mano(0, s, self._mano_mundo(c, s).inverted() @ o.matrix_world)
        # Una mano que estaba en la cara, en la boca (bebiendo) o en la pierna sigue pegada ahí aunque eso se mueva.
        self.pegado = {"l": "", "r": ""}
        for s, parte in (g.get("pegado") or {}).items():
            if s in "lr" and parte in C.i and g.get("postura") == self.postura:
                W, H = c.manos[s]
                S, E = c.P[C.i["brazo_" + s]], c.P[C.i["ante_" + s]]
                u = nor(W - S)
                codo = c.pec.transposed() @ nor((E - S) - u * (E - S).dot(u), Vector((0, .2, -1)))
                w, h = self._pegado(parte, W, H, c)
                self.p["brazo_" + s].inicial = C.alcanzar(s, w, h, lambda x, v=codo: x.pec @ v)
                self.pegado[s] = parte

    def _m_dedos(self, s, a, b, k):
        a, b = (x if isinstance(x, dict) else self._giros_dedos(s, x) for x in (a, b))
        return {p: mezclar(a.get(p, b[p]), b[p], k) for p in b}

    def _giros_dedos(self, s, v):
        D = {}
        self.C._poner_dedos(D, s, ID3, v)
        return D

    def _cabeza_rel(self, R):
        return lambda c: (c.pec @ R, (0.0, 0.0, 0.0))

    def cosa(self, o):
        if o.name not in self.cosas:
            self.cosas[o.name] = Cosa(o)
        return self.cosas[o.name]

    def d(self, segundos):
        """En una foto nada demora."""
        return segundos if self.animar else .01

    # .................................................. un instante
    def en(self, t):
        C, p = self.C, self.p
        c = Cuadro(None)
        c.t, c.orden = t, self.orden
        c.cad, c.pel = p["cad"].en(t, c).copy(), p["pel"].en(t, c)
        E = p["extra"].en(t, c)
        c.pec = E @ p["pec"].en(t, c)
        if self.animar:                                      # respira y nunca está del todo quieto
            r = math.sin(t * 2 * math.pi / 3.7)
            c.pec = c.pec @ rx(-.0075 * r) @ rz(.006 * math.sin(t * .9 + 1)) @ ry(.005 * math.sin(t * .67))
        c.P, c.g = C._tronco(c, c.pec)
        c.cab, (oi, oa, w) = p["cab"].en(t, c)
        for s in "lr":
            c.brazos[s] = (lambda q: lambda x: q.en(t, x))(p["brazo_" + s])
            c.dedos[s] = p["dedos_" + s].en(t, c)
            c.pies[s] = p["pie_" + s].en(t, c)
        cara = np.clip(p["cara"].en(t, c) + p["boca"].en(t, c), 0, 1)
        if w > 0:
            cara = cara + (C.ojos_a_gestos(cara, oi, oa) - cara) * w
        if self.animar:
            j = t / 3.4 + .55 * math.sin(math.floor(t / 3.4) * 7.7)        # parpadea cada tanto
            u = (t - 1.1 - math.floor((t - 1.1) / 3.4) * 3.4) / .24
            if 0 <= u <= 1 and t > .5:
                k = math.sin(math.pi * u)
                for l in ("eyeBlinkLeft", "eyeBlinkRight"):
                    cara[N_GESTOS[l]] = max(cara[N_GESTOS[l]], k)
        c.cara = cara
        C.resolver(c)
        return c

    def _mano_mundo(self, c, s):
        W, H = c.manos[s]
        return T3(self.C.alla(W), self.C.R @ H)

    def donde(self, cosa, t, c=None):
        """La matriz de un objeto en un instante."""
        _, s, v = cosa.tramo(t)
        return v if s is None else self._mano_mundo(c or self.en(t), s) @ v

    def mundo(self):
        """Dónde está parado ahora, en el mundo."""
        return self.C.alla(Vector((self.lugar.x, self.lugar.y, self.piso)))

    def nota(self, texto):
        if texto not in self.notas:
            self.notas.append(texto)

    def _piel(self, t, sin=()):
        self.C.escribir(self.en(t))
        self._actualizar()
        return self.C.arbol_piel(sin)

    @staticmethod
    def _actualizar():
        escena.actualizar()

    # .................................................. posturas
    def _cadera(self, medio, pel):
        """La cabeza del hueso de la cadera, para que el medio de los muslos quede en un punto."""
        e = self.C.esq
        return medio + pel @ (e.cab("pelvis") - e.mitad_caderas)

    def _parado(self, lugar, rumbo):
        """De pie y suelto, con el peso un poco en una pierna."""
        C, e, k = self.C, self.C.esq, self.C.k
        R, (a, b) = rz(rumbo), C.largo["l"][2:]
        pies = {}
        for s, ad, ab in (("l", .012, 7), ("r", -.028, 14)):
            p = Vector((lugar.x, lugar.y, self.piso + e.alto_tobillo)) + R @ Vector((SIG[s] * .098 * k, ad * k, 0))
            q = R @ rz(G(SIG[s] * ab))
            pies[s] = (p, q, R @ rz(G(SIG[s] * ab * .8)) @ FRENTE, q)
        pel, pec = R @ ry(G(1.6)), R @ rx(G(1.2)) @ ry(G(-1.4))
        m = Vector((lugar.x, lugar.y, 0)) + R @ Vector((.014 * k, .012 * k, 0))
        m.z = self.piso + e.alto_tobillo + math.sqrt(((a + b) * .994) ** 2 - (.012 * k) ** 2)
        return self._cadera(m, pel), pel, pec, pies

    def _ponerse(self, t0, t1, cad, pel, pec, pies=None, alza=.05, curva=suave):
        p = self.p
        p["cad"].poner(t0, t1, fijo(cad), curva)
        p["pel"].poner(t0, t1, fijo(pel), curva)
        p["pec"].poner(t0, t1, fijo(pec), curva)
        p["extra"].poner(t0, t1, fijo(ID3))
        for s in (pies or {}):
            a, b = self.en(t0).pies[s], pies[s]
            sube = alza if (a[0] - b[0]).length > .03 else 0.0
            p["pie_" + s].poner(t0, t1, fijo(b), suave, lambda x, y, u, h=sube: m_pie(x, y, u, h))

    def _natural(self, s, t0, t1):
        """El brazo vuelve a su sitio: colgado de pie, en el muslo sentado, al costado echado."""
        if self.tiene[s] is not None:
            return
        p = self.p
        self.pegado[s] = ""
        if self.postura == "sentado":
            self._en_muslo(s, t0, t1)
            return
        if self.postura == "acostado":
            p["brazo_" + s].poner(t0, t1, self._al_costado(s))
        else:
            p["brazo_" + s].poner(t0, t1, self.C.colgado(s))
        p["dedos_" + s].poner(t0, t1, fijo(dedos("relajada")))

    def _al_costado(self, s):
        """Echado: el brazo descansa a lo largo del cuerpo."""
        C, sg = self.C, SIG[s]
        U = C.giro_mano  # alias para que se lea abajo
        r = C.esq.r

        def f(c):
            ut = c.pec @ nor(Vector((sg * .30, .06, -.95)))
            ft = c.pec @ nor(Vector((sg * .10, -.06, -.99)))
            ej = nor(ut.cross(ft), c.pec @ Vector((-1, 0, 0)))
            A = nucleo.giro_entre(r["brazo_" + s], r["codo_" + s], ut, ej)
            B = nucleo.giro_entre(r["ante_" + s], r["codo_" + s], ft, ej)
            F, H = C._repartir(s, B, U(s, ft, c.pec @ Vector((-sg * .75, .6, 0))))
            return A, F, H, c.pec
        return f

    # .................................................. manos sobre cosas y cuerpos
    def _pegado(self, parte, W, H, c):
        """Un lugar fijo respecto a un hueso: si el hueso se mueve, la mano lo sigue. Vacío: fijo en el aire."""
        if not parte:
            return W, H
        i, e = self.C.i[parte], self.C.esq
        giro = lambda x: x.g[i] @ e.reposo[i].transposed()
        R = giro(c).transposed()
        w, h = R @ (W - c.P[i]), R @ H
        return (lambda x: x.P[i] + giro(x) @ w), (lambda x: giro(x) @ h)

    def _alcance(self, s, t0, t1, W, tope=48):
        """Si la mano no llega, el cuerpo se inclina lo justo hacia ahí. Devuelve cuánto le faltó."""
        C, k = self.C, self.C.k
        a, b = C.largo[s][:2]
        lim = (a + b) * .985
        c = self.en(t1)
        base, ang, S = self.p["extra"].en(t1, c), 0.0, None
        E = base
        for _ in range(14):
            C.resolver(c)
            S = c.P[C.i["brazo_" + s]]
            d = (W - S).length - lim
            if d <= 0 or ang >= tope or self.postura == "acostado":
                break
            v = W - c.P[C.i["pelvis"]]
            v.z = 0
            ang += max(2.0, math.degrees(d / (.52 * k)) * .8)
            E = Quaternion(Z.cross(nor(v, FRENTE)), G(min(tope, ang))).to_matrix() @ base
            c.pec = E @ self.p["pec"].en(t1, c)
        if ang:
            self.p["extra"].poner(t0, t1, fijo(E))
        return max(0.0, (W - S).length - (a + b))

    def _mano_a(self, s, t0, t1, W, H, dedos_, parte="", codo=None, curva=suave, inclina=True):
        """Lleva una mano a un punto exacto y la deja ahí."""
        c = self.en(t1)
        Wv = W(c) if callable(W) else W
        falta = self._alcance(s, t0, t1, Wv) if inclina else 0
        c = self.en(t1)
        w, h = self._pegado(parte, Wv, H, c) if not callable(W) else (W, H)
        f = self.C.alcanzar(s, w, h, codo)
        f(self.en(t1))                                       # elige el codo con el cuerpo ya en su sitio
        self.p["brazo_" + s].poner(t0, t1, f, curva)
        self.pegado[s] = parte
        if dedos_ is not None:
            self.p["dedos_" + s].poner(t0, t1, fijo(dedos_ if not isinstance(dedos_, str) else dedos(dedos_)))
        if falta > .03 * self.C.k:
            self.nota("la mano %s no llegó: le faltaron %d cm; hay que acercarlo" % ("izquierda" if s == "l" else "derecha", round(falta * 100 * self.C.esc)))
        return falta

    def _palma_en(self, s, p, afuera, hacia, separa=0.0):
        """Dónde van muñeca y giro para que la palma quede sobre un punto."""
        C = self.C
        n = -nor(afuera)
        h = nor(hacia - n * hacia.dot(n), n.orthogonal())
        h = nor(h - n * .10)                                 # los dedos caen un poco hacia la superficie
        H = C.giro_mano(s, h, n)
        return p - n * (C.grueso + separa) - h * C.palma * .60, H

    def _en_muslo(self, s, t0, t1, donde=.60):
        C, k, sg = self.C, self.C.k, SIG[s]
        lados = ("brazo_" + s, "ante_" + s, "mano_" + s) + tuple("%s%d_%s" % (d, j, s) for d in DEDOS for j in (1, 2, 3))
        A = self._piel(t1, lados)
        c = self.en(t1)
        H0, K = c.P[C.i["muslo_" + s]], c.P[C.i["pierna_" + s]]
        u = nor(K - H0)
        o = nor(Z - u * Z.dot(u), Z)
        lat = nor(o.cross(u))                                 # a la derecha del personaje o a su izquierda, según el lado
        lat = lat if lat.dot(c.pel @ X) > 0 else -lat
        p = H0.lerp(K, donde) + lat * sg * .012 * k
        q, n, _, _ = A.ray_cast(p + o * .30 * k, -o) if A else (None,) * 4
        q = q if q is not None and (q - p).length < .2 * k else p + o * .075 * k
        W, H = self._palma_en(s, q, nor(o + lat * sg * .18), nor(u - lat * sg * .28))
        self._mano_a(s, t0, t1, W, H, "apoyada", "muslo_" + s, inclina=False)

    # .................................................. los pasos
    def paso(self, d):
        """Hace un paso. d: {"haz": …, …}. Devuelve cuánto dura."""
        d = {k: v for k, v in dict(d).items() if v not in (None, "")}
        que = llano(d.pop("haz", d.pop("accion", ""))).replace(" ", "_")
        nombre = que if hasattr(self, "p_" + que) else next((k for k, v in SINONIMOS.items() if que in [llano(x).replace(" ", "_") for x in v.split()]), None)
        if nombre is None:
            raise ValueError("No sé hacer «%s». Pasos: %s" % (que, ", ".join(SINONIMOS)))
        junto = bool(d.pop("a_la_vez", False))
        t = getattr(self, "_antes", self.t) if junto else self.t
        seg = d.pop("segundos", None)
        seg = max(.15, min(60.0, float(seg))) if seg else None
        self._antes = t
        f = getattr(self, "p_" + nombre)
        acepta = set(inspect.signature(f).parameters) - {"t", "seg"}
        if "lado_grados" in d:
            d["lado"] = d.pop("lado_grados")
        for bueno, otros in (("en", ("a", "objeto", "sobre", "mueble")), ("a", ("en", "objeto", "hacia", "persona")), ("objeto", ("a", "en", "cosa")), ("como", ("postura", "pose", "posicion"))):
            if bueno in acepta and bueno not in d:           # la IA a veces le pone otro nombre al mismo dato
                q = next((x for x in otros if x in d and x not in acepta), None)
                if q:
                    d[bueno] = d.pop(q)
        dura = f(t, seg, **{k: v for k, v in d.items() if k in acepta})
        self.t = max(self.t, t + (dura or 0))
        return dura

    def _mano_de(self, mano, cerca=None):
        m = llano(mano)
        if m.startswith("izq") or m == "l":
            return "l"
        if m.startswith("der") or m == "r":
            return "r"
        if cerca is not None:
            c = self.en(self.t)
            x = (c.pec.transposed() @ (cerca - c.P[C_i(self, "cuello", "cabeza")])).x
            if x > .17 * self.C.k:                             # la mayoría es diestra
                return "l"
        return "r"

    def _libre(self, s):
        if self.tiene[s] is not None:
            o = "l" if s == "r" else "r"
            if self.tiene[o] is None:
                return o
        return s

    # --- cuerpo entero
    def p_pararse(self, t, seg=None):
        d = self.d(seg or (1.5 if self.postura == "sentado" else 2.4 if self.postura == "acostado" else .7))
        if self.postura != "de_pie":
            c = self.en(t)
            f = rz(self.rumbo) @ FRENTE
            m = (c.pies["l"][0] + c.pies["r"][0]) / 2 if self.postura == "sentado" else Vector((c.cad.x, c.cad.y, 0)) + rz(self.rumbo) @ X * (.62 * self.C.k)
            self.lugar = Vector((m.x, m.y, 0))
            if self.postura == "acostado":
                self.piso = self._piso_en(self.lugar)
            if self.animar and self.postura == "sentado":     # el cuerpo va adelante y recién después sube
                self.p["extra"].poner(t, t + d * .38, fijo(self._doblar(f, 34)))
                cad, pel, pec, pies = self._parado(self.lugar, self.rumbo)
                self.postura = "de_pie"
                self._ponerse(t + d * .28, t + d, cad, pel, pec, pies, .02)
                for s in "lr":
                    self._natural(s, t + d * .3, t + d)
                return d
        self.postura, self.mueble = "de_pie", ""
        self._ponerse(t, t + d, *self._parado(self.lugar, self.rumbo))
        for s in "lr":
            self._natural(s, t, t + d)
        self.p["cab"].poner(t, t + d, self._cabeza_rel(rx(G(-1))))
        return d

    @staticmethod
    def _doblar(hacia, grados):
        return Quaternion(Z.cross(nor(hacia)), G(grados)).to_matrix()

    def _piso_en(self, p):
        q = self.C.alla(Vector((p.x, p.y, self.piso + 1.0)))
        return self.C.aca((q.x, q.y, lugares.piso(q, [o.o for o in self.cosas.values()], self.C.alla(Vector((p.x, p.y, self.piso))).z))).z

    def _ir(self, t, meta, rumbo, ignorar=()):
        """Llega a un lugar: caminando si es un video, de una vez si es una foto."""
        dif = abs((rumbo - self.rumbo + math.pi) % (2 * math.pi) - math.pi)
        lejos = (Vector((meta.x, meta.y, 0)) - Vector((self.lugar.x, self.lugar.y, 0))).length
        if not self.animar:
            self.lugar, self.rumbo = Vector((meta.x, meta.y, 0)), rumbo
            return 0.0
        t0 = t
        if self.postura != "de_pie" and (lejos > .25 or dif > .5):
            t += self.p_pararse(t)
        if self.postura != "de_pie":
            return t - t0
        if lejos > .30:
            t += self._andar(t, meta, rumbo, "normal", ignorar)
        elif dif > .2 or lejos > .04:
            t += self._voltear(t, meta, rumbo)
        return t - t0

    def _acercar(self, t, p, s, dist=.50, lado=0.0, ignorar=()):
        """De pie y lejos de algo: da los pasos que hagan falta para tenerlo a la mano."""
        k = self.C.k
        if self.postura != "de_pie" or (p - self.en(t).P[self.C.i["brazo_" + s]]).xy.length <= .60 * k:
            return 0.0
        w = nor(Vector((p.x - self.lugar.x, p.y - self.lugar.y, 0)), rz(self.rumbo) @ FRENTE)
        r = math.atan2(w.x, -w.y)
        d = self._ir(t, Vector((p.x, p.y, 0)) - w * dist * k + rz(r) @ X * SIG[s] * -lado * k, r, ignorar)
        if not self.animar:
            self._ponerse(t, t + .01, *self._parado(self.lugar, r))
            d = .012
        self.t = max(self.t, t + d)
        return d

    def _otros(self):
        """Dónde está la gente que ya está en la escena."""
        out = []
        for n in vivo.personajes():
            if n != self.rig.name and not bpy.data.objects[n].hide_get():
                out.append(centro_de(bpy.data.objects[n]))
        return out

    def p_sentarse(self, t, seg=None, en="", piernas="normal", espalda="", lado="", hacia="", manos="muslos"):
        C, k, e = self.C, self.C.k, self.C.esq
        a, b = C.largo["l"][2:]
        t0 = t
        en_piso = not en or llano(en) in ("piso", "suelo", "el piso", "el suelo")
        if en_piso:
            return self._sentarse_piso(t, seg, piernas)
        o = lugares.buscar(en, self.mundo())
        meta = lugar_de(hacia, self) if hacia else None
        if meta is None and o.get("actor_cosa") in (None, "taburete"):   # sin respaldo: de cara a la mesa que tenga cerca
            m = [x for x in lugares.cosas() if "mesa" in llano(x.name) or "escritorio" in llano(x.name)]
            m = [x for x in m if x != o and (x.matrix_world.translation - o.matrix_world.translation).length < 1.6]
            meta = centro_de(min(m, key=lambda x: (x.matrix_world.translation - o.matrix_world.translation).length)) if m else None
        S = lugares.asiento(o, self.mundo(), lado, meta, self._otros())
        f = C.dir_aca(S.frente)
        f = nor(Vector((f.x, f.y, 0)), FRENTE)
        rum, R = math.atan2(f.x, -f.y), None
        R = rz(rum)
        izq = R @ X
        esp = llano(espalda)
        blando = o.get("actor_cosa") in ("sofa", "sillon") or any(x in llano(o.name) for x in ("sofa", "sillon", "mueble", "cama"))
        espalda = "adelante" if esp.startswith(("adel", "incl")) else "recta" if esp.startswith("rect") else "recostada" if esp.startswith(("reco", "atra", "rela")) else \
            "recostada" if blando and S.respaldo is not None else "recta"
        respaldo = S.respaldo if S.respaldo is not None else S.fondo
        v = max(respaldo + .125 * k, S.borde + .045 * k - a)
        if S.respaldo is None and S.borde - S.fondo > .9:     # una cama: al borde
            v = S.borde + .045 * k - a
        cad0 = C.aca(S.punto(v))
        niv, borde = cad0.z, v
        piso = C.aca(S.punto(S.borde + .15, S.piso)).z
        hol = v - respaldo - .125 * k                          # cuánto aire queda hasta el respaldo
        atras = max(6.0, min(33.0, math.degrees(math.atan2(max(0.0, hol) + .03, .40 * k)))) if espalda == "recostada" else 0
        pel = R @ rx(G({"recta": -7, "adelante": 7}.get(espalda, -atras - 5)))
        pec = R @ rx(G({"recta": 1, "adelante": 39}.get(espalda, -atras)))
        medio = Vector((cad0.x, cad0.y, niv + .088 * k))
        # las piernas
        P = llano(piernas)
        abre = .055 if P.startswith(("jun", "cerr")) else .20 if P.startswith("abi") else .112
        ank_z = piso + e.alto_tobillo
        cuelga = medio.z - b > ank_z + .07 * k
        largo_h = math.sqrt(max(.01, a * a - max(-a * .8, min(a * .8, (medio.z - (ank_z + b * .985)))) ** 2)) if not cuelga else a * .97
        pies = {}
        for s in "lr":
            sg = SIG[s]
            cad_s = medio + izq * sg * (e.cab("muslo_l").x)
            p = Vector((medio.x, medio.y, 0)) + izq * sg * abre * k + f * (largo_h + (.33 * k if P.startswith("esti") else .035 * k))
            p.z = medio.z - b * .97 if cuelga else ank_z
            q = R @ rz(G(sg * (4 if abre < .1 else 9 if abre < .15 else 20))) @ rx(G(24 if cuelga else 0))
            pies[s] = (p, q, nor(f + izq * sg * (.0 if abre < .1 else .08 if abre < .15 else .55) + Z * .9), q)
        if P.startswith("cruz"):
            s, sg = "r", -1
            cad_s = medio + izq * sg * e.cab("muslo_l").x
            rod = cad_s + nor(izq * .30 + f * .92 + Z * .245) * a
            tob = rod + nor(izq * .30 + f * .28 - Z * .92) * b
            q = R @ rz(G(12)) @ rx(G(30))
            pies[s] = (tob, q, nor(rod - (cad_s + nor(tob - cad_s) * (rod - cad_s).dot(nor(tob - cad_s)))), q)
        apoyo = pies["l"] if P.startswith("cruz") else None
        m = (pies["l"][0] + pies["r"][0]) / 2 if apoyo is None else pies["l"][0] - izq * .1 * k
        # primero llega caminando y se pone de espaldas al asiento
        self.piso = piso
        if self.postura != "sentado" or self.mueble != o.name:
            t += self._ir(t, Vector((m.x, m.y, 0)), rum, [o])
        self.lugar, self.rumbo = Vector((m.x, m.y, 0)), rum
        d = self.d(seg or 1.6)
        era = self.postura
        self.postura, self.mueble = "sentado", o.name
        cad = self._cadera(medio, pel)
        quien = Vector(cad)
        if self.animar and era == "de_pie":
            self.p["extra"].poner(t, t + d * .45, fijo(self._doblar(f, 32)))
            self.p["cad"].poner(t, t + d * .86, lambda c: quien, suave, lambda A, B, u: Vector((*A.lerp(B, frena(u))[:2], A.z + (B.z - A.z) * suave(u))))
            self.p["pel"].poner(t, t + d * .86, fijo(pel))
            self.p["pec"].poner(t + d * .2, t + d, fijo(pec))
            self.p["extra"].poner(t + d * .5, t + d, fijo(ID3))
            for s in "lr":
                self.p["pie_" + s].poner(t + (.55 * d if apoyo and s == "r" else 0), t + d * (1.15 if apoyo and s == "r" else .5), fijo(pies[s]), suave,
                                         lambda x, y, u: m_pie(x, y, u, .02 if u < 1 else 0))
        else:
            self._ponerse(t, t + d, quien, pel, pec, pies)
            self.p["cad"].tramos[-1] = (*self.p["cad"].tramos[-1][:2], lambda c: quien, *self.p["cad"].tramos[-1][3:])
        if self.p["cab"].valor(t) is self.p["cab"].inicial or not getattr(self, "_mirando", False):
            self.p["cab"].poner(t, t + d, self._cabeza_rel(pec.transposed() @ R @ rx(G(2 if espalda != "adelante" else 8))))
        # la ropa toca el asiento: ni flota ni se hunde
        for _ in range(2):
            self.C.escribir(self.en(t + d * 1.2))
            self._actualizar()
            q = C.puntos_piel(("pelvis", "muslo_l", "muslo_r"))
            if not len(q):
                break
            fr = q @ np.array(f)
            q = q[(fr < np.dot(C.aca(S.punto(S.borde - .03)), f)) & (fr > np.dot(C.aca(S.punto(S.fondo)), f))]
            if not len(q):
                break
            quien.z += niv - float(np.percentile(q[:, 2], 1.0)) - (.028 if blando else .010) * k
        for s in "lr":
            if self.tiene[s] is None:
                if llano(manos).startswith("mesa"):
                    self._mano_en_mesa(s, t + d * .3, t + d)
                elif espalda == "adelante" and llano(manos).startswith("mus"):
                    sg = SIG[s]
                    W = lambda c, s=s, sg=sg: c.P[C.i["pierna_" + s]] + f * .045 * k + Z * .055 * k - izq * sg * .045 * k
                    self.p["brazo_" + s].poner(t + d * .3, t + d, C.alcanzar(s, W, C.giro_mano(s, nor(f * .6 - Z * .75 - izq * sg * .55), nor(-izq * sg - f * .3)),
                                                                             lambda c, sg=sg: izq * sg * .35 - Z - f * .2))
                    self.p["dedos_" + s].poner(t + d * .3, t + d, fijo(dedos("relajada")))
                elif self.p["brazo_" + s].valor(t) is self.p["brazo_" + s].inicial or era != "sentado" or llano(manos).startswith("mus"):
                    self._natural(s, t + d * .3, t + d)
        return t + d - t0

    def _mano_en_mesa(self, s, t0, t1):
        C, k = self.C, self.C.k
        c = self.en(t1)
        f = rz(self.rumbo) @ FRENTE
        m = [x for x in lugares.cosas() if x.name != self.mueble and any(w in llano(x.name) for w in ("mesa", "escritorio", "barra", "cocina"))]
        if not m:
            self.nota("no hay una mesa cerca para apoyar las manos")
            return self._natural(s, t0, t1)
        yo = C.alla(c.cad)
        o = min(m, key=lambda x: (centro_de(x) - yo).length)
        T = lugares.tapa(o)
        p = C.aca(lugares.sitio(T, C.alla(c.cad + f * .47 * k + rz(self.rumbo) @ X * SIG[s] * .15 * k), .02, [q.o for q in self.cosas.values()]))
        W, H = self._palma_en(s, p, Z, nor(f - rz(self.rumbo) @ X * SIG[s] * .45))
        self._mano_a(s, t0, t1, W, H, "apoyada")

    def _sentarse_piso(self, t, seg, piernas):
        C, k, e = self.C, self.C.k, self.C.esq
        a, b = C.largo["l"][2:]
        R = rz(self.rumbo)
        f, izq, P = R @ FRENTE, R @ X, llano(piernas)
        d = self.d(seg or 2.0)
        self.piso = self._piso_en(self.lugar)
        pel, pec = R @ rx(G(-14)), R @ rx(G(4))
        medio = Vector((self.lugar.x, self.lugar.y, self.piso + .095 * k))
        pies = {}
        for s in "lr":
            sg = SIG[s]
            if P.startswith("esti"):
                p, q, h = medio + izq * sg * .10 * k + f * (a + b) * .985, R @ rx(G(-68)), Z
                p.z = self.piso + .055 * k
            elif P.startswith(("abra", "jun", "reco")):
                p, q, h = medio + izq * sg * .07 * k + f * .34 * k, R, nor(Z + f * .4)
                p.z = self.piso + e.alto_tobillo
            else:                                            # cruzadas, como en yoga
                p, q, h = medio - izq * sg * .13 * k + f * (.30 if s == "r" else .22) * k, R @ rz(G(sg * 62)) @ rx(G(38)) @ ry(G(sg * 48)), nor(izq * sg + f * .30 + Z * .22)
                p.z = self.piso + .062 * k
            pies[s] = (p, q, h, q)
        self.postura, self.mueble = "sentado", "piso"
        self._ponerse(t, t + d, self._cadera(medio, pel), pel, pec, pies)
        self.p["cab"].poner(t, t + d, self._cabeza_rel(rx(G(-2))))
        for s in "lr":
            if self.tiene[s] is None and P.startswith(("abra", "jun", "reco")):
                sg = SIG[s]
                rod = lambda c: (c.P[C.i["pierna_l"]] + c.P[C.i["pierna_r"]]) / 2
                W = lambda c, sg=sg, s=s: rod(c) + f * (.085 if s == "r" else .105) * k - Z * (.115 if s == "r" else .15) * k + izq * sg * .045 * k
                self.p["brazo_" + s].poner(t + d * .3, t + d, C.alcanzar(s, W, C.giro_mano(s, nor(-izq * sg - Z * .1), -f), lambda c, sg=sg: izq * sg * .8 - Z))
                self.p["dedos_" + s].poner(t + d * .3, t + d, fijo(dedos("apoyada")))
            else:
                self._natural(s, t + d * .3, t + d)
        return d

    def p_acostarse(self, t, seg=None, en="", como="boca_arriba", cabeza=""):
        C, k, e = self.C, self.C.k, self.C.esq
        a, b = C.largo["l"][2:]
        d = self.d(seg or 2.8)
        co = llano(como)
        if en and llano(en) not in ("piso", "suelo", "el piso"):
            o = lugares.buscar(en, self.mundo())
            cen, niv, cab, largo, ancho = lugares.lecho(o, self.mundo())
            self.mueble = o.name
        else:
            o, cen, cab, largo = None, self.mundo(), C.dir_alla(rz(self.rumbo) @ -FRENTE), 3
            cen.z = lugares.piso(cen + Vector((0, 0, 1)), si_no=cen.z)
            self.mueble = "piso"
        if cabeza:
            q = lugar_de(cabeza, self)
            if q is not None and (q - cen).dot(cab) < 0:
                cab = -cab
        c0, h = C.aca(cen), nor(C.dir_aca(cab))
        h.z = 0
        h = nor(h)
        rum = math.atan2(-h.x, h.y)                            # de pie miraría hacia los pies de la cama
        lado = "l" if "izq" in co else "r"
        if co.startswith(("boca_ab", "boca ab")) or "abajo" in co:
            tipo = "abajo"
            R = rz(rum + math.pi)
            pel = R @ rx(G(90))
        elif "lado" in co or "costado" in co:
            tipo = "lado"
            pel = rz(rum) @ rx(G(-90)) @ rz(G(88 if lado == "l" else -88))
        else:
            tipo = "arriba"
            pel = rz(rum) @ rx(G(-90))
        codos = tipo == "abajo" and any(x in co for x in ("codo", "tele", "mirando", "leyendo"))
        arriba = pel @ Z                                      # hacia la cabeza
        frente = pel @ FRENTE
        lat = pel @ X
        tronco = .45 * k
        medio = Vector((c0.x, c0.y, 0)) - h * (.02 * k)
        if o is not None and largo > 1.5:                      # la cabeza sobre la almohada
            medio = Vector((c0.x, c0.y, 0)) + h * (largo / 2 / C.esc - (.13 if tipo != "abajo" else .24) * k - (C.esq.alto - e.cab("pelvis").z))
        medio.z = c0.z + .12 * k
        pec = (Quaternion(lat, G(-26 if codos else -2 if tipo == "abajo" else 0)).to_matrix() @ pel) if tipo != "lado" else pel @ rx(G(6))
        pies = {}
        for s in "lr":
            sg = SIG[s]
            cad_s = medio + lat * sg * e.cab("muslo_l").x
            if tipo == "lado":
                arr = s != lado                                # la pierna de encima va un poco más doblada
                rod = cad_s + nor(-arriba * (.66 if arr else .93) + frente * (.70 if arr else .24)) * a
                p = rod + nor(-arriba * .95 - frente * (.40 if arr else .32)) * b
                p.z = medio.z - e.cab("muslo_l").x + (-.02 if arr else -.055) * k
                q, hh = pel @ rx(G(30)), nor(frente - Z * (.35 if arr else 0))
            elif tipo == "abajo":
                p = cad_s - arriba * (a + b) * .992 + lat * sg * .03 * k
                q, hh = pel @ rx(G(62)), nor(frente + lat * sg * .1)
            else:
                p = cad_s - arriba * (a + b) * .985 + lat * sg * .035 * k
                q, hh = pel @ rz(G(sg * 18)) @ rx(G(32)), nor(frente + lat * sg * .25)
            pies[s] = (p, q, hh, q)
        self.postura, self.rumbo = "acostado", rum
        quien = Vector(self._cadera(medio, pel))
        self.lugar = Vector((quien.x, quien.y, 0))
        self._ponerse(t, t + d, quien, pel, pec, pies, .12)
        self.p["cad"].tramos[-1] = (*self.p["cad"].tramos[-1][:2], lambda c: quien, suave,
                                    lambda A, B, u: A.lerp(B, u) + Z * (.10 * k * math.sin(math.pi * u)))
        giro = {"arriba": rx(G(8)), "lado": rx(G(6)), "abajo": rx(G(-38)) if codos else rz(G(68)) @ rx(G(-6))}[tipo]
        self.p["cab"].poner(t, t + d, self._cabeza_rel(giro))
        for s in "lr":
            sg = SIG[s]
            if tipo == "abajo":                               # brazos doblados, manos cerca de la cara
                r = C.esq.r

                def f(c, s=s, sg=sg):
                    B = c.pec
                    ut = B @ nor(Vector((sg * (.30 if codos else .80), -.86 if codos else -.10, -.10 if codos else .42)))
                    ft = B @ nor(Vector((-sg * (.42 if codos else .62), -.22 if codos else -.02, .80 if codos else .70)))
                    ej = nor(ut.cross(ft), B @ X)
                    U, F = nucleo.giro_entre(r["brazo_" + s], r["codo_" + s], ut, ej), nucleo.giro_entre(r["ante_" + s], r["codo_" + s], ft, ej)
                    F, H = C._repartir(s, F, C.giro_mano(s, ft, B @ FRENTE))
                    return U, F, H, C._sube_hombro(s, B, ut)
                self.p["brazo_" + s].poner(t, t + d, f)
                self.p["dedos_" + s].poner(t, t + d, fijo(dedos("apoyada")))
            elif tipo == "lado" and s == lado:                # la mano de abajo, bajo la cara
                self.p["brazo_" + s].poner(t, t + d, C.alcanzar(s, lambda c, sg=sg: c.P[C.i["cabeza"]] + c.pec @ Vector((sg * .085, -.13, .0)) * k,
                                                                 lambda c, s=s, sg=sg: C.giro_mano(s, c.pec @ Vector((0, .15, 1)), c.pec @ Vector((-sg, 0, 0))),
                                                                 lambda c: c.pec @ Vector((0, -1, -.5))))
                self.p["dedos_" + s].poner(t, t + d, fijo(dedos("apoyada")))
            elif tipo == "lado":                              # la de arriba, delante del pecho
                self.p["brazo_" + s].poner(t, t + d, C.alcanzar(s, lambda c, s=s: (lambda v: Vector((v.x, v.y, c0.z + .035 * k)))(c.P[C.i["brazo_" + s]] + c.pec @ Vector((0, -.27, -.13)) * k),
                                                                 lambda c, s=s: C.giro_mano(s, c.pec @ Vector((0, -.45, .9)), -Z), lambda c: c.pec @ Vector((0, -.3, -1)) + Z * .5))
                self.p["dedos_" + s].poner(t, t + d, fijo(dedos("apoyada")))
            else:
                self._natural(s, t, t + d)
        for _ in range(2):                                    # el cuerpo toca el colchón
            C.escribir(self.en(t + d * 1.05))
            self._actualizar()
            q = C.puntos_piel(("pelvis", "muslo_l", "muslo_r", "columna"))
            if not len(q):
                break
            dz = c0.z - float(np.percentile(q[:, 2], .7)) - (.030 if o is not None else .006) * k
            quien.z += dz
            for s in "lr":
                x = pies[s]
                x[0].z += dz
        if not codos:                                         # la cabeza descansa sobre la almohada
            A = arbol_de(lugares.familia(o), C.Mi) if o is not None else None
            for g in range(0, 60, 4):
                m_ = giro @ rx(G(g)) if tipo == "arriba" else (ry(G((1 if lado == "l" else -1) * -g)) @ giro if tipo == "lado" else rx(G(-g * .8)) @ giro)
                self.p["cab"].poner(t, t + d, self._cabeza_rel(m_))
                C.escribir(self.en(t + d * 1.05))
                self._actualizar()
                q = C.puntos_piel(("cabeza",))
                if not len(q):
                    break
                q = q[q[:, 2] < np.percentile(q[:, 2], 12)][::9]
                hondo = 0.0
                for v in q:
                    r_ = A.ray_cast(Vector((v[0], v[1], c0.z + 1.0)), -Z)[0] if A else None
                    hondo = max(hondo, (r_.z if r_ is not None else c0.z) - v[2])
                if hondo < (.030 if o is not None else .008) * k:
                    break
        q = C.puntos_piel(("pie_l", "pie_r", "pierna_l", "pierna_r"))
        if len(q) and tipo != "lado":                         # y los pies también
            dz = c0.z - float(np.percentile(q[:, 2], .7)) - (.012 if o is not None else 0) * k
            for s in "lr":
                pies[s][0].z += dz
        return d

    # --- caminar
    def p_caminar(self, t, seg=None, a="", estilo="normal", mirando="", distancia=.55):
        C, k = self.C, self.C.k
        t0 = t
        if self.postura != "de_pie":
            t += self.p_pararse(t)
            t = max(t, t0)
        yo = self.mundo()
        if a:
            q = lugar_de(a, self, piso=True)
            if q is None:
                raise ValueError("No sé dónde es «%s»." % (a,))
            v = Vector((q.x - yo.x, q.y - yo.y, 0))
            aire = 0.0
            if not isinstance(a, (dict, list, tuple)):
                aire = float(distancia) + (radio_de(a, self) if es_mueble(a, self) else 0)
            meta = q - nor(v, X) * min(v.length, aire) if aire else q
        else:
            v = C.dir_alla(rz(self.rumbo) @ FRENTE) * 2.0
            meta = yo + v
        m = C.aca((meta.x, meta.y, yo.z))
        fin = math.atan2(*(lambda w: (w.x, -w.y))(C.dir_aca(v))) if v.length > .05 else self.rumbo
        if mirando:
            q = lugar_de(mirando, self)
            if q is not None:
                w = C.dir_aca(q - meta)
                fin = math.atan2(w.x, -w.y)
        ign = [lugares.buscar(a)] if isinstance(a, str) and a and es_mueble(a, self) else []
        if self.animar:
            if (m - self.lugar).xy.length < .12:
                return t + self._voltear(t, self.lugar, fin) - t0
            return t + self._andar(t, m, fin, estilo, ign, seg) - t0
        # en una foto: a medio paso, ya cerca de donde va
        self.lugar, self.rumbo = Vector((m.x, m.y, 0)), fin
        cad, pel, pec, pies, col = self._zancada(self.lugar, fin, estilo)
        self._ponerse(t, t + .01, cad, pel, pec, pies)
        for s in "lr":
            if self.tiene[s] is None:
                self.p["brazo_" + s].poner(t, t + .01, C.colgado(s, 8, 22 + 6 * (col[s] > 0), columpio=col[s]))
                self.p["dedos_" + s].poner(t, t + .01, fijo(dedos("relajada")))
        self.p["cab"].poner(t, t + .01, self._cabeza_rel(rx(G(-1))))
        return .01

    def _modo(self, estilo):
        e = llano(estilo)
        if e.startswith(("len", "tran", "sens")):
            return .72, 2, 13, 0
        if e.startswith(("apu", "rap", "corr", "deci")):
            return 1.65, 6, 30, 0
        if e.startswith(("can", "tri", "borr")):
            return .66, 9, 9, 16
        return 1.15, 2.5, 20, 0                                # metros por segundo, inclinación, columpio y cabeza gacha

    def _zancada(self, lugar, rumbo, estilo):
        """Una pose a medio paso: la pierna izquierda adelante."""
        C, k, e = self.C, self.C.k, self.C.esq
        a, b = C.largo["l"][2:]
        vel, inc, amp, gacha = self._modo(estilo)
        p = min(.84, .34 + .27 * vel) * k
        R = rz(rumbo)
        f, izq = R @ FRENTE, R @ X
        z = self.piso + e.alto_tobillo
        ta = lugar + f * p * .52 + izq * .045 * k
        tb = lugar - f * p * .48 - izq * .045 * k
        ta.z, tb.z = z + .012 * k, z
        qa = R @ rz(G(4)) @ rx(G(-17))
        yb = R @ rz(G(-6))
        qb = yb @ rx(G(33))
        punta = yb @ (e.cab("punta_r") - e.cab("pie_r")) if "punta_r" in e.m else yb @ (FRENTE * .13 * k)
        tb = tb + punta - qb @ yb.transposed() @ punta         # el talón de atrás ya se levantó, sobre la punta
        medio = Vector((lugar.x, lugar.y, 0)) + f * .035 * k
        medio.z = min(z + math.sqrt(max(.01, ((a + b) * .992) ** 2 - (p * .50) ** 2)), z + (a + b) * .975)
        pel, pec = R @ rz(G(-6)) @ rx(G(inc)), R @ rz(G(6)) @ rx(G(inc + 1))
        pies = {"l": (ta, qa, f, qa), "r": (tb, qb, f, yb)}
        return self._cadera(medio, pel), pel, pec, pies, {"l": -amp, "r": amp}

    def _voltear(self, t, lugar, rumbo):
        d = self.d(max(.55, abs((rumbo - self.rumbo + math.pi) % (2 * math.pi) - math.pi) * .42))
        self.lugar, self.rumbo = Vector((lugar.x, lugar.y, 0)), rumbo
        cad, pel, pec, pies = self._parado(self.lugar, rumbo)
        self.p["cad"].poner(t, t + d, fijo(cad))
        self.p["pel"].poner(t + .1 * d, t + d, fijo(pel))
        self.p["pec"].poner(t, t + d * .85, fijo(pec))
        for s, u0, u1 in (("l", .05, .6), ("r", .4, 1.0)):
            self.p["pie_" + s].poner(t + d * u0, t + d * u1, fijo(pies[s]), suave, lambda x, y, u: m_pie(x, y, u, .05))
        return d

    def p_girar(self, t, seg=None, a="", grados=None):
        C = self.C
        if a:
            q = lugar_de(a, self)
            if q is None:
                raise ValueError("No sé dónde es «%s»." % (a,))
            w = C.dir_aca(q - self.mundo())
            r = math.atan2(w.x, -w.y)
        else:
            r = self.rumbo + G(float(grados or 90))
        if self.postura != "de_pie":                         # sentado: gira el tronco
            dif = max(-50, min(50, math.degrees((r - self.rumbo + math.pi) % (2 * math.pi) - math.pi)))
            d = self.d(seg or .7)
            self.p["extra"].poner(t, t + d, fijo(rz(G(dif))))
            return d
        if not self.animar:
            self.rumbo = r
            self._ponerse(t, t + .01, *self._parado(self.lugar, r))
            return .01
        return self._voltear(t, self.lugar, r)

    def _andar(self, t0, meta, rumbo_fin, estilo="normal", ignorar=(), seg=None):
        """Camina hasta un lugar pisando de verdad: cada pie se queda en su sitio mientras lleva el peso."""
        C, k, e = self.C, self.C.k, self.C.esq
        a, b = C.largo["l"][2:]
        vel, inc, amp, gacha = self._modo(estilo)
        P = [C.aca((q.x, q.y, 0)) for q in lugares.camino(self.mundo(), C.alla(meta), list(ignorar) + [q.o for q in self.cosas.values()])]
        P = [Vector((q.x, q.y)) for q in P]
        # el camino, con las esquinas redondeadas
        den = []
        for p, q in zip(P, P[1:]):
            n = max(1, int((q - p).length / .04))
            den += [p.lerp(q, i / n) for i in range(n)]
        den.append(P[-1])
        A = np.array([tuple(q) for q in den])
        if len(P) > 2:
            for _ in range(60):
                A[1:-1] = .5 * A[1:-1] + .25 * (A[:-2] + A[2:])
        lon = np.r_[0, np.cumsum(np.linalg.norm(np.diff(A, axis=0), axis=1))]
        L = float(lon[-1])
        en = lambda s: Vector((float(np.interp(s, lon, A[:, 0])), float(np.interp(s, lon, A[:, 1])), 0))

        def rumbo_en(s):
            v = en(min(L, s + .16)) - en(max(0, min(L, s + .16) - .32))
            return math.atan2(v.x, -v.y)
        gira = abs((rumbo_en(0) - self.rumbo + math.pi) % (2 * math.pi) - math.pi)
        if gira > G(65):
            x = self._voltear(t0, self.lugar, rumbo_en(0))
            return x + self._andar(t0 + x, meta, rumbo_fin, estilo, ignorar, seg)
        paso = min(.84, .34 + .27 * vel) * k
        N = max(1, int(round(L / paso)))
        paso = L / N
        Ts = seg / (N + 1) if seg else paso / (vel * k)
        Ts = max(.30, min(1.3, Ts))
        T = Ts * (N + 1)
        r0 = self.rumbo
        cerca = lambda x, y, u: x + ((y - x + math.pi) % (2 * math.pi) - math.pi) * u
        rum = lambda u: cerca(cerca(r0, rumbo_en(0), suave(min(1, u / 1.0))) if u < 1 else rumbo_en(paso * max(0, min(N, u - .5))), rumbo_fin,
                              suave(max(0.0, min(1.0, u - N + .15))))
        ini = self.en(t0).pies
        # el pie que quedó más atrás sale primero
        f0 = rz(r0) @ FRENTE
        prim = "l" if ini["l"][0].dot(f0) < ini["r"][0].dot(f0) - .015 else "r"
        orden = [prim, "l" if prim == "r" else "r"]
        fin_cad, fin_pel, fin_pec, fin_pies = self._parado(Vector((en(L).x, en(L).y, 0)), rumbo_fin)
        z = self.piso + e.alto_tobillo
        huellas = {"l": [(-9.0, 0.0, ini["l"][0].copy(), ini["l"][1])], "r": [(-9.0, 0.0, ini["r"][0].copy(), ini["r"][1])]}
        for i in range(N + 1):
            s = orden[i % 2]
            u0, u1 = i + (.06 if i else .26), i + .98         # el primer paso carga el peso antes de salir
            if i >= N - 1:
                q, R = fin_pies[s][0].copy(), fin_pies[s][1]
                if i == N - 1 and N > 0:                      # el penúltimo ya llega a su lugar final
                    pass
            else:
                sp = paso * (i + 1)
                R = rz(rumbo_en(sp))
                q = en(sp) + R @ Vector((SIG[s] * .052 * k, 0, 0))
                R = R @ rz(G(SIG[s] * 5))
                q.z = z
            huellas[s].append((u0, u1, q, R))
        rel = {s: (e.cab("punta_" + s) - e.cab("pie_" + s)) if "punta_" + s in e.m else FRENTE * .13 * k for s in "lr"}
        talon = Vector((0, .045 * k, -e.alto_tobillo))

        def pie(s):
            H = huellas[s]

            def f(c):
                u = (c.t - t0) / Ts
                j = max(i for i, h in enumerate(H) if u >= h[0])
                _, u1, B, Rb = H[j]
                h = nor(rz(rum(max(0, min(N + 1, u)))) @ FRENTE)
                if j and u < u1:                              # en el aire
                    u0, _, _, _ = H[j]
                    A0, Ra = H[j - 1][2], H[j - 1][3]
                    x = (u - u0) / (u1 - u0)
                    corto = min(1.0, (B - A0).length / (.8 * paso + 1e-6))
                    pa, pb = 34 * corto, -17 * corto * (0 if u1 > N + .5 else 1)
                    R = mezclar(Ra, Rb, suave(x))
                    g = pa * (1 - x) ** 1.5 + pb * suave(max(0, (x - .35) / .65)) - 10 * corto * math.sin(math.pi * x)
                    Q = R @ rx(G(g))
                    sale = A0 + Ra @ rel[s] - Ra @ rx(G(pa)) @ rel[s]
                    llega = B + Rb @ talon - Rb @ rx(G(pb)) @ talon
                    y = x * x * (3 - 2 * x) * .7 + x * .3
                    p = sale.lerp(llega, y)
                    p.z += (.052 * k * corto + .012 * k) * math.sin(math.pi * min(1, x * 1.05)) ** 1.3
                    return p, Q, h, Q
                corto = min(1.0, (B - H[j - 1][2]).length / (.8 * paso + 1e-6)) if j else 0.0
                pb = -17 * corto * (0 if u1 > N + .5 else 1)
                if j and u < u1 + .17 and pb:                 # apoya el talón y baja la planta
                    g = pb * (1 - (u - u1) / .17)
                    Q = Rb @ rx(G(g))
                    return B + Rb @ talon - Q @ talon, Q, h, Q
                antes = min(.34, H[j + 1][0]) if j + 1 < len(H) else 0
                if j + 1 < len(H) and u > H[j + 1][0] - antes:   # levanta el talón sobre la punta
                    sig = H[j + 1]
                    corto = min(1.0, (sig[2] - B).length / (.8 * paso + 1e-6))
                    x = (u - sig[0] + antes) / antes
                    Q = Rb @ rx(G(34 * corto * x * x))
                    return B + Rb @ rel[s] - Q @ rel[s], Q, h, Rb
                return B, Rb, h, Rb
            return f

        def avance(u):
            u = max(0.0, min(N + 1.0, u))
            if N == 1:
                return L * suave(u / 2)
            return paso * (u * u / 2 if u < 1 else u - .5 if u < N else N - (N + 1 - u) ** 2 / 2)
        fuerza = lambda u: max(0.0, min(1.0, u / .9, (N + 1 - u) / .9))
        z0 = fin_cad.z

        def tramo(c):
            u = (c.t - t0) / Ts
            i = min(N, max(0, int(u)))
            return u, fuerza(u), SIG[orden[i % 2]], math.sin(math.pi * (u - i)) if 0 <= u <= N + 1 else 0.0

        def pel(c):
            u, F, mueve, x = tramo(c)
            onda = -math.cos(math.pi * u) * SIG[orden[0]]       # +: la pierna izquierda va adelante
            return rz(rum(u)) @ rz(G(-5.0 * onda * F)) @ rx(G(inc * .5 * F)) @ ry(G(2.6 * mueve * x * F))

        def pec(c):
            u, F, mueve, x = tramo(c)
            onda = -math.cos(math.pi * u) * SIG[orden[0]]
            return rz(rum(u)) @ rz(G(5.5 * onda * F)) @ rx(G(1.2 + inc * F)) @ ry(G(-1.6 * mueve * x * F))

        def cad(c):
            u, F, mueve, x = tramo(c)
            q = en(avance(u)) + rz(rum(u)) @ Vector((-mueve * .020 * k * x * F, .012 * k, 0))
            q.z = z0 - (.030 + .015 * math.cos(2 * math.pi * u)) * k * F * min(1.0, paso / (.55 * k))
            m = self._cadera(q, pel(c))
            m.z = q.z
            return m
        p = self.p
        w = min(.35, Ts * .8)
        p["cad"].poner(t0, t0 + w, cad)
        p["pel"].poner(t0, t0 + w, pel)
        p["pec"].poner(t0, t0 + w, pec)
        p["extra"].poner(t0, t0 + w, fijo(ID3))
        for s in "lr":
            p["pie_" + s].poner(t0, t0 + 1e-3, pie(s))
            if self.tiene[s] is None:
                sg = SIG[s]

                def br(c, s=s, sg=sg):
                    u, F, _, _ = tramo(c)
                    onda = -math.cos(math.pi * (u - .06)) * SIG[orden[0]]
                    x = -onda * sg * F                          # al revés que la pierna de su lado
                    return C.colgado(s, 8.5, 18 + 7 * F, columpio=amp * x + 3 * F)(c)
                p["brazo_" + s].poner(t0, t0 + w, br)
                p["dedos_" + s].poner(t0, t0 + w, fijo(dedos("relajada")))
        if not getattr(self, "_mirando", False):
            p["cab"].poner(t0, t0 + w, lambda c: (rz(rum((c.t - t0) / Ts + .5)) @ rx(G(gacha)), (0.0, 0.0, 0.0)))
        t1 = t0 + T
        p["cad"].poner(t1 - .02, t1 + .25, fijo(fin_cad))
        p["pel"].poner(t1 - .02, t1 + .25, fijo(fin_pel))
        p["pec"].poner(t1 - .02, t1 + .25, fijo(fin_pec))
        for s in "lr":
            p["pie_" + s].poner(t1 + .01, t1 + .02, fijo(fin_pies[s]))
        self.lugar, self.rumbo = Vector((en(L).x, en(L).y, 0)), rumbo_fin
        for s in "lr":
            if self.tiene[s] is None:
                p["brazo_" + s].poner(t1 - .05, t1 + .4, C.colgado(s))
        if not getattr(self, "_mirando", False):
            p["cab"].poner(t1 - .1, t1 + .3, self._cabeza_rel(rx(G(-1))))
        return T + .05

    # --- cosas en la mano
    def _agarre(self, o, s, M):
        """Cómo se toma un objeto que está en M (mundo): (matriz con que queda el objeto, muñeca, giro, dedos, forma)."""
        C, k, sg = self.C, self.C.k, SIG[s]
        cosa = o.get("actor_cosa") or adivinar(o)
        c = self.en(self.t)
        S = c.P[C.i["brazo_" + s]]
        M = M.copy()
        cen = C.aca(M.translation)
        v = cen - S
        v.z = 0
        v = nor(v, rz(self.rumbo) @ FRENTE)
        lo, hi = medidas(o)
        esc = M.to_scale().z
        alto, r = (hi.z - lo.z) * esc, min(hi.x - lo.x, hi.y - lo.y) / 2 * esc
        eje = C.dir_aca(M.to_3x3().normalized() @ Z)
        if cosa in ("taza", "vaso", "copa", "botella", "lata", "cilindro"):
            h = nor(rz(sg * G(-16)) @ v)                       # los dedos van un poco hacia adentro
            h = nor(h - eje * h.dot(eje))
            n = eje.cross(h) if s == "r" else h.cross(eje)      # la palma mira al objeto
            sube = {"taza": .53, "vaso": .50, "copa": .36, "botella": .42}.get(cosa, .5) * alto
            base = cen + eje * (lo.z * esc)
            if cosa == "taza" and o.get("actor_cosa") == "taza":
                # Por el asa: gira la taza para que el asa mire a la mano.
                asa = C.dir_alla(-n)
                X0 = (M.to_3x3().normalized() @ X)
                g = math.atan2(X0.cross(asa).dot(M.to_3x3().normalized() @ Z), X0.dot(asa))
                M = M @ Matrix.Rotation(g, 4, "Z")
                rb = .041 * esc + .0315 * esc
                pun = base + eje * sube - n * rb
                W = pun - n * (.0055 + C.grueso * .80) - h * (C.palma * 1.13) + eje * .004
                H = C.giro_mano(s, nor(h + n * .10), n)
                T = self._arbol(o, M)
                return M, W, H, self._dedos_asa(s), cosa
            if cosa == "copa":
                r = .0065 + .012
            W = base + eje * sube - n * (r + C.grueso * .92) - h * (C.palma * .80)
            H = C.giro_mano(s, h, n)
            return M, W, H, C.cerrar_en(s, W, H, self._arbol(o, M)), cosa
        if cosa in ("celular", "libro", "control_remoto", "plano"):
            # Echado en la palma: la pantalla mira hacia donde mira la palma y lo largo cruza los dedos.
            n = eje if eje.z > 0 or eje.length > 0 else Z
            Y0 = nor(C.dir_aca(M.to_3x3().normalized() @ Vector((0, 1, 0))))
            h = Quaternion(n, G(sg * -52)).to_matrix() @ Y0
            c0 = cen + n * (lo.z * esc) - Y0 * (hi.y - lo.y) * esc * .10
            H = C.giro_mano(s, h, n)
            W = c0 - n * (C.grueso + .002) - h * C.palma * .78
            d_ = C.cerrar_en(s, W, H, self._arbol(o, M)) if (hi.x - lo.x) * esc < .10 else np.array([(20, 8, 10, 8), (10, 14, 10, 4), (10, 14, 10, 1), (10, 14, 10, -3), (12, 16, 10, -8)], float)
            return M, W, H, d_, "plano"
        if cosa == "maleta":
            asa = C.aca(M @ Vector((0, (hi.y + lo.y) / 2 if o.get("actor_cosa") != "maleta" else .095, hi.z - .012)))
            n = -Z
            h = nor(C.dir_aca(M.to_3x3().normalized() @ Vector((0, -1, 0))))
            H = C.giro_mano(s, h, n)
            W = asa - n * (C.grueso * .9 + .012) - h * C.palma * .95
            return M, W, H, C.cerrar_en(s, W, H, self._arbol(o, M)), "maleta"
        # cualquier otra cosa: por el costado, a media altura
        h = nor(rz(sg * G(-16)) @ v)
        n = Z.cross(h) if s == "r" else h.cross(Z)
        Tm = self._arbol(o, M)
        mid = C.aca(M @ ((lo + hi) / 2))
        q = Tm.ray_cast(mid - n * .8, n)[0] if Tm else None
        q = q if q is not None else mid - n * r
        W, H = q - n * (C.grueso * .95) - h * C.palma * .72, C.giro_mano(s, h, n)
        return M, W, H, C.cerrar_en(s, W, H, Tm) if Tm else dedos("relajada"), "otra"

    def _arbol(self, o, M):
        """La forma de un objeto como si estuviera en M, en los ejes del personaje."""
        return arbol_de([o], self.C.Mi @ M @ o.matrix_world.inverted())

    @staticmethod
    def _dedos_asa(s):
        return np.array([(20, 26, 34, 0), (58, 88, 44, 0), (62, 92, 46, 0), (66, 92, 48, 0), (70, 88, 46, 0)], float)

    def _sostener(self, s, forma, G_, o):
        """Cómo se lleva algo cómodamente: devuelve (muñeca, giro de la mano) como funciones del cuadro."""
        C, k, sg = self.C, self.C.k, SIG[s]
        Gi = G_.inverted()
        t, R = Gi.translation / C.esc, Gi.to_3x3().normalized()   # la mano vista desde el objeto

        def base(c):
            y = (c.pec @ FRENTE)
            return rz(math.atan2(y.x, -y.y))
        if forma == "plano":                                  # mirando la pantalla
            def obj(c):
                B = base(c)
                o_ = C.en_cabeza(C.ojos0, c.g, c.P)
                p = o_ + B @ Vector((sg * .035, -.285, -.215)) * k
                n = nor(o_ - p)
                arr = nor(Z - n * Z.dot(n))
                return p, Matrix((arr.cross(n), arr, n)).transposed()
        elif forma == "maleta":
            def obj(c):
                B = base(c)
                p = c.P[C.i["pelvis"]] + B @ Vector((sg * .29, -.12, 0)) * k
                p.z = self.piso
                return p, B @ rz(G(180))
        else:
            lo, hi = medidas(o)
            baja = (hi.z - lo.z) * .45

            def obj(c):
                B = base(c)
                S = c.P[C.i["brazo_" + s]]
                p = Vector((0, 0, 0)) + S + B @ Vector((-sg * .075, -.285, -.255)) * k
                p.z -= baja
                giro = 0.0 if forma != "taza" else (180 if s == "r" else 0) - sg * 22
                return p, B @ rz(G(giro)) @ (rz(G(-sg * 25)) if forma != "taza" else ID3)
        if forma in ("vaso", "copa", "botella", "lata", "cilindro", "otra"):
            # El objeto conserva el giro con que se tomó, visto desde el cuerpo.
            c0 = self.en(self.t)
            H0 = c0.manos[s][1]
            libre = obj

            def obj(c):
                p, _ = libre(c)
                B = base(c)
                h = B @ rz(G(-sg * 20)) @ FRENTE
                n = Z.cross(h) if s == "r" else h.cross(Z)
                H = C.giro_mano(s, h, n)
                return p, H @ R.transposed()
        mano = lambda c: (lambda p, Q: (p + Q @ t, Q @ R))(*obj(c))
        return (lambda c: mano(c)[0]), (lambda c: mano(c)[1])

    def p_agarrar(self, t, seg=None, objeto="", mano="", levantar=True):
        C, k = self.C, self.C.k
        o = lugares.buscar(objeto, self.mundo())
        if any(q is not None and q.o == o for q in self.tiene.values()):
            return 0.0
        for n in vivo.personajes():                           # si lo tenía otra persona, se lo recibe
            if n != self.rig.name:
                soltar_estado(bpy.data.objects[n], o)
        q = self.cosa(o)
        t0 = t
        M = self.donde(q, t)
        s = self._libre(self._mano_de(mano, C.aca(M.translation)))
        if self.tiene[s] is not None:
            raise ValueError("Ya tiene algo en esa mano (%s). Primero que lo deje." % self.tiene[s].o.name)
        if self.animar or not levantar:
            t += self._acercar(t, C.aca(M.translation), s, .50, .12)
        self.t = max(self.t, t)
        if (self.animar or not levantar) and self.postura != "de_pie" and getattr(self, "previa", None) is None:
            M = self._a_la_mano(o, s, M, t)
        M2, W, H, ded, forma = self._agarre(o, s, M)
        q.tramos[-1] = (q.tramos[-1][0], None, M2) if q.tramos[-1][1] is None else q.tramos[-1]
        self.orden = s + ("l" if s == "r" else "r")
        o["actor_forma"] = forma
        d = self.d(seg or .95)
        mira = self.p["cab"].valor(t)
        if self.animar:
            abierta = np.array(ded) * np.array([.35, .3, .3, 1]) + np.array([0, 4, 4, 0])
            _, n, _ = C.ejes_mano(s, H)
            h = C.ejes_mano(s, H)[0]
            self._mano_a(s, t, t + d * .74, W - n * .035 - h * .045 + Z * .012, H, abierta)
            self._mano_a(s, t + d * .74, t + d, W, H, ded)
            if not getattr(self, "_mirando", False):
                self.p["cab"].poner(t + .02, t + .4, self._hacia(lambda c: C.aca(M2.translation)))
        else:
            self._mano_a(s, t, t + d, W, H, ded, inclina=not levantar)
        c = self.en(t + d)
        # Lo que guarda la mano es dónde queda el objeto respecto a ella (según el agarre, no según lo que alcanzó).
        Gm = T3(C.alla(W), C.R @ H).inverted() @ M2
        q.en_mano(t + d, s, Gm)
        self.tiene[s] = q
        t += d
        if levantar in (False, "no", "false"):
            return t - t0
        d = self.d(.75)
        self.t = max(self.t, t)
        w, h = self._sostener(s, forma, Gm, o)
        self.p["extra"].poner(t, t + d, fijo(ID3))
        self._mano_a(s, t, t + d, w, h, None, inclina=False)
        if self.animar and not getattr(self, "_mirando", False):
            self.p["cab"].poner(t, t + d, mira)
        return t + d - t0

    def _a_la_mano(self, o, s, M, t):
        """Sentado y con el objeto lejos en la mesa: se le acerca, como lo haría quien arma la escena."""
        C, k = self.C, self.C.k
        c = self.en(t)
        if (C.aca(M.translation) - c.P[C.i["brazo_" + s]]).xy.length < .56 * k:
            return M
        r = lugares.rayo(M.translation + Vector((0, 0, .03)), (0, 0, -1), .4, [o])
        if r is None or r[2] is None:
            return M
        lo, hi = medidas(o)
        R = rz(self.rumbo)
        ideal = C.alla(c.cad + R @ Vector((SIG[s] * .09, -.43, 0)) * k)
        p = lugares.sitio(lugares.tapa(r[2]), ideal, max(hi.x - lo.x, hi.y - lo.y) / 2, [o])
        if (p - ideal).xy.length + .05 > (M.translation - ideal).xy.length:
            return M
        M = M.copy()
        M.translation = Vector((p.x, p.y, M.translation.z - r[0].z + p.z))
        self.nota("acerqué «%s» para que lo alcance bien" % o.name)
        return M

    def p_sujetar(self, t, seg=None, objeto="", mano=""):
        """La mano en el objeto, sin levantarlo: por ejemplo, alrededor de la taza sobre la mesa."""
        return self.p_agarrar(t, seg, objeto, mano, False)

    def _tomable(self, objeto):
        """Qué va a beber: lo que tiene en la mano, lo que se pidió o lo más cercano; si no hay, una taza de café."""
        for s in "rl":
            q = self.tiene[s]
            if q is not None and (not objeto or llano(objeto) in llano(q.o.name) or llano(q.o.name) in llano(objeto) or llano(objeto) in ("cafe", "te", "agua", "vino")) \
                    and q.o.get("actor_forma", adivinar(q.o)) in ("taza", "vaso", "copa", "botella", "lata", "cilindro"):
                return s, q
        try:
            o = lugares.buscar(objeto, self.mundo()) if objeto else None
        except ValueError:
            o = None
        if o is None:
            cerca = [x for x in lugares.cosas() if (x.get("actor_cosa") or adivinar(x)) in ("taza", "vaso", "copa", "lata", "botella")]
            ocup = {d for n in vivo.personajes() if n != self.rig.name for d in estado(bpy.data.objects[n]).get("tiene", {}).values()}
            cerca = [x for x in cerca if (x.matrix_world.translation - self.mundo()).length < 2.2 and x.name not in ocup]
            o = min(cerca, key=lambda x: (x.matrix_world.translation - self.mundo()).length) if cerca else None
        if o is None:
            que = llano(objeto)
            o = objetos.hacer("copa" if "vino" in que else "vaso" if any(x in que for x in ("agua", "vaso", "jugo", "gaseosa", "cerveza")) else "taza")
            vivo.escena().collection.objects.link(o)
            c = self.en(self.t)
            o.matrix_world = T3(self.C.alla(c.P[self.C.i["pelvis"]] + rz(self.rumbo) @ Vector((-.22, -.38, .12)) * self.C.k), ID3)
            self._actualizar()
            self.creados.append(o.name)
            self.nota("no había qué tomar, así que puse «%s» en su mano" % o.name)
        return None, self.cosa(o)

    def p_beber(self, t, seg=None, objeto="", mano="", sorbos=1):
        C, k = self.C, self.C.k
        t0 = t
        s, q = self._tomable(objeto)
        if s is None:
            t += self.p_agarrar(t, None, q.o.name, mano)
            s = next(x for x in "lr" if self.tiene[x] is q)
        elif self.p["brazo_" + s].valor(t) is not None and getattr(self, "_sujeta", None) == s:
            pass
        self.t = max(self.t, t)
        o, sg = q.o, SIG[s]
        forma = o.get("actor_forma", "cilindro")
        Gm = q.tramo(t)[2]
        lo, hi = medidas(o)
        r = min(hi.x - lo.x, hi.y - lo.y) / 2 if forma != "botella" else .016
        if forma == "copa":
            r *= .82
        if forma == "taza" and o.get("actor_cosa") == "taza":
            r = .041
        Gi = Gm.inverted()
        tm, Rm = Gi.translation / C.esc, Gi.to_3x3().normalized()
        incl = {"botella": 74, "copa": 34, "vaso": 40}.get(forma, 36)

        def con(giro, grados):
            """Mano para que el borde toque los labios con el vaso inclinado."""
            def mano_(c):
                b = C.en_cabeza(C.boca0, c.g, c.P)
                i = C.i["cabeza"]
                cab = c.g[i] @ C.esq.reposo[i].transposed()
                y = cab @ FRENTE
                B = rz(math.atan2(y.x, -y.y))
                Q = B @ rx(-G(grados)) @ rz(giro)
                borde = B @ rx(-G(grados)) @ Vector((0, r - .003, hi.z - (.0 if forma != "botella" else 0)))
                p = b + cab @ Vector((0, .001, -.004 * k)) - borde
                return p + Q @ tm, Q @ Rm
            return mano_
        # De qué lado queda la mano: el que menos fuerza la muñeca.
        ini, fin = self.d(.95), self.d(seg or 1.3)
        cabeza_atras = self._cabeza_beber(o, G(-9))
        tb = t + ini
        self.p["cab"].poner(t, tb, cabeza_atras)
        c = self.en(tb)
        mejor = None
        # El asa mira hacia su lado y un poco adelante; un vaso puede quedar en cualquier giro.
        giros = [(180 if s == "r" else 0) - sg * x for x in range(-10, 61, 7)] if forma == "taza" and o.get("actor_cosa") == "taza" else range(0, 360, 15)
        for g in giros:
            m = con(G(g), incl * .55)
            W, H = m(c)
            x, codo = self._costo_brazo(c, s, W, H)
            if mejor is None or x < mejor[0]:
                mejor = (x, g, codo)
        g = G(mejor[1])
        ra, rb = con(g, incl * .30), con(g, incl)
        rel = c.pec.transposed() @ mejor[2]
        codo = lambda c: c.pec @ rel
        f1 = C.alcanzar(s, lambda c: ra(c)[0], lambda c: ra(c)[1], codo)
        f2 = C.alcanzar(s, lambda c: rb(c)[0], lambda c: rb(c)[1], codo)
        antes = self.p["brazo_" + s].valor(t)
        labios = cara_de(mouthPucker=.30, mouthFunnel=.22, jawOpen=.07, eyeLookDown=.30, eyeBlink=.16)
        self.p["extra"].poner(t, tb, fijo(ID3))
        if not self.animar:
            self.p["brazo_" + s].poner(t, tb, C.alcanzar(s, lambda c: con(g, incl * .62)(c)[0], lambda c: con(g, incl * .62)(c)[1], codo))
            self.p["boca"].poner(t, tb, fijo(labios))
            self.pegado[s] = "cabeza"
            return tb - t0
        mira = self.p["cab"].valor(t - 1e-3) if t > 0 else self.p["cab"].inicial
        for i in range(max(1, min(6, int(sorbos or 1)))):
            a = tb if i == 0 else self.t
            if i:
                self.p["brazo_" + s].poner(a, a + .7, f1)
                self.p["boca"].poner(a + .3, a + .7, fijo(labios))
                a += .7
            else:
                self.p["brazo_" + s].poner(t, tb, f1)
                self.p["boca"].poner(tb - .3, tb, fijo(labios))
            self.p["brazo_" + s].poner(a + .02, a + fin * .45, f2)
            self.p["brazo_" + s].poner(a + fin * .7, a + fin, f1)
            trago = labios + cara_de(jawOpen=.0, mouthPress=.25)
            self.p["boca"].poner(a + fin * .75, a + fin, fijo(trago))
            self.p["boca"].poner(a + fin + .05, a + fin + .45, fijo(NADA))
            self.t = a + fin
        w, h = self._sostener(s, forma, Gm, o)
        baja = antes
        self.p["brazo_" + s].poner(self.t, self.t + .85, baja)
        self.p["cab"].poner(self.t + .1, self.t + .8, mira)
        return self.t + .85 - t0

    def _cabeza_beber(self, o, atras):
        C = self.C

        def f(c):
            y = c.pec @ FRENTE
            R = rz(math.atan2(y.x, -y.y))
            return R @ rx(atras), (0.0, -9.0, 1.0)
        return f

    def _costo_brazo(self, c, s, W, H):
        """Qué tan incómoda queda una mano (muñeca doblada, codo raro): sirve para elegir de qué lado agarrar."""
        C, sg = self.C, SIG[s]
        codo = C._codo_comodo(c, s, W, H)
        U, F, H2, clav, falta, E, base = C._ik(c, s, W, H, codo)
        dif = (H2.transposed() @ H).to_quaternion()
        dif = 2 * math.acos(min(1, abs(dif.w)))
        rel = (base.transposed() @ H).to_quaternion()
        ang = 2 * math.acos(min(1, abs(rel.w)))
        cruza = max(0.0, -sg * (c.pec.transposed() @ (W - c.P[C.i["cabeza"]])).x + .02)
        S = C.hombro(c, s, clav)
        return dif * 6 + falta * 30 + ang * .8 + max(0, (E - S).z) * 4 + cruza * 9, codo

    def p_dejar(self, t, seg=None, objeto="", en="", mano=""):
        C, k = self.C, self.C.k
        s = next((x for x in "rl" if self.tiene[x] is not None and (not objeto or llano(objeto) in llano(self.tiene[x].o.name) or llano(self.tiene[x].o.name) in llano(objeto))), None)
        if s is None:
            if objeto and en:                                 # no lo tiene en la mano: solo se pone ahí
                o, m = lugares.buscar(objeto, self.mundo()), lugares.buscar(en, self.mundo())
                p = lugares.sitio(lugares.tapa(m), self.mundo(), .05, [o])
                self.cosa(o).quieta(t, T3(p, o.matrix_world.to_3x3()))
                return 0.0
            raise ValueError("No tiene nada en la mano.")
        q, sg = self.tiene[s], SIG[s]
        o = q.o
        t0 = t
        c = self.en(t)
        R = rz(self.rumbo)
        f = R @ FRENTE
        yo = C.alla(c.cad)
        del_piso = medidas(o)[1].z - medidas(o)[0].z > .45 or re.search(r"maleta|mochila|silla|bolsa|lampara_de_pie", str(o.get("actor_cosa", "")) + llano(o.name)) is not None
        if en and llano(en) not in ("piso", "suelo"):
            m = lugares.buscar(en, self.mundo())
        else:
            m = None if en or del_piso else next(iter(sorted([x for x in lugares.cosas() if x != o and x.name != self.mueble and any(w in llano(x.name) for w in (
                "mesa", "escritorio", "velador", "cocina", "barra", "repisa"))], key=lambda x: (centro_de(x) - yo).length)), None)
        lo, hi = medidas(o)
        ancho = max(hi.x - lo.x, hi.y - lo.y) / 2
        if m is not None:
            T = lugares.tapa(m)
            x = self._acercar(t, C.aca(lugares.sitio(T, self.mundo(), ancho, [o])), s)
            if x:
                t += x
                c, R = self.en(t), rz(self.rumbo)
                f = R @ FRENTE
            pre = C.alla(c.cad + f * .42 * k + R @ X * sg * .17 * k)
            p = lugares.sitio(T, pre, ancho, [o])
        else:
            p = C.alla(c.cad + f * .40 * k + R @ X * sg * .25 * k)
            p.z = lugares.piso(p + Vector((0, 0, .3)), [o], C.alla(Vector((0, 0, self.piso))).z)
        self.t = max(self.t, t)
        Gm = q.tramo(t)[2]
        Gi = Gm.inverted()
        tm, Rm = Gi.translation / C.esc, Gi.to_3x3().normalized()
        d = self.d(seg or .95)
        c = self.en(t)
        pa = C.aca(p) - Z * lo.z
        mejor = None
        for g in range(0, 360, 15):                            # con qué giro lo deja más cómodo
            Q = R @ rz(G(g))
            W, H = pa + Q @ tm, Q @ Rm
            if abs((Q @ Z).z) < .9:
                continue
            x, codo = self._costo_brazo(c, s, W, H)
            if mejor is None or x < mejor[0]:
                mejor = (x, Q, W, H)
        _, Q, W, H = mejor
        if self.animar and not getattr(self, "_mirando", False):
            mira = self.p["cab"].valor(t)
            self.p["cab"].poner(t, t + .4, self._hacia(lambda c: C.aca(p)))
        self._mano_a(s, t, t + d * .78, W + Z * .03, H, None)
        self._mano_a(s, t + d * .78, t + d, W, H, None)
        q.quieta(t + d, T3(p - Vector((0, 0, lo.z)), C.R @ Q))
        self.tiene[s] = None
        t += d
        self.t = max(self.t, t)
        _, n, _ = C.ejes_mano(s, H)
        if self.animar:                                       # abre la mano y recién la quita
            self.p["dedos_" + s].poner(t, t + .30, fijo(dedos("relajada")))
            self._mano_a(s, t + .16, t + .46, W - n * .05 - C.ejes_mano(s, H)[0] * .05 + Z * .02, H, None, inclina=False)
            t += .40
            self.t = max(self.t, t)
        e = self.d(.7)
        self.p["extra"].poner(t, t + e, fijo(ID3))
        self._natural(s, t, t + e)
        if self.animar and not getattr(self, "_mirando", False):
            self.p["cab"].poner(t, t + .5, mira)
        return t + e - t0

    def p_soltar(self, t, seg=None, mano=""):
        d = self.d(seg or .7)
        for s in ("l",) if llano(mano).startswith("izq") else ("r",) if llano(mano).startswith("der") else "lr":
            q = self.tiene[s]
            if q is not None and mano:
                self.p_dejar(t, None, q.o.name)
            else:
                self._natural(s, t, t + d)
        self.p["extra"].poner(t, t + d, fijo(ID3))
        return d

    # --- una mano en algún lado
    def p_pon_mano(self, t, seg=None, en="", parte="", mano="", segundos_quieta=0):
        """En un objeto, en otra persona («Sondra», parte «hombro») o en su propio cuerpo («mejilla»)."""
        C, k = self.C, self.C.k
        d = self.d(seg or .85)
        t0 = t
        n = llano(en)
        propio = n in ("si mismo", "su cuerpo", "yo", "propia", "propio", "") or llano(self.rig.name) == n
        if not parte and parte_del_cuerpo(en):
            propio, parte = True, en
        persona = None if propio else quien_es(en)
        if propio or persona is not None:
            pt = parte_del_cuerpo(parte or "hombro")
            if pt is None:
                raise ValueError("Partes del cuerpo: " + ", ".join(sorted(PARTES)))
            if propio:
                s = self._libre(self._mano_de(mano))
                self._en_mi_cuerpo(s, pt, t, t + d, parte)
                return d
            B = Cuerpo(persona)
            cb = B.leer()
            B.resolver(cb)
            tx = llano(parte)
            lados = ["l"] if tx.endswith(("izquierda", "izquierdo")) else ["r"] if tx.endswith(("derecha", "derecho")) else ["l", "r"]
            manos = [self._libre(self._mano_de(mano))] if mano else [x for x in "rl" if self.tiene[x] is None] or ["r"]
            c, mejor = self.en(t), None
            for sb in lados:
                p, o, _ = punto_del_cuerpo(B, cb, pt, sb)
                q = C.aca(B.alla(p))
                for s in manos:
                    x = (q - c.P[C.i["brazo_" + s]]).length + (.04 if s == "l" else 0) + .15 * max(0, -nor(C.dir_aca(B.dir_alla(o))).dot(nor(c.P[C.i["brazo_" + s]] - q)))
                    if mejor is None or x < mejor[0]:
                        mejor = (x, sb, s, p, o)
            _, sb, s, p, o = mejor
            A = B.arbol_piel(pelo=pt == "cabeza")
            q = A.ray_cast(p + o * .35 * B.k, -o)[0] if A else None
            q = q if q is not None and (q - p).length < .25 * B.k else p
            q, o = C.aca(B.alla(q)), nor(C.dir_aca(B.dir_alla(o)))
            t += self._acercar(t, q, s, .44, .14)
            S = self.en(t).P[C.i["brazo_" + s]]
            v = q - S
            v.z *= .4
            W, H = self._palma_en(s, q, o, nor(v))
            self.t = max(self.t, t)
            self._mano_a(s, t, t + d, W, H, C.cerrar_en(s, W, H, arbol_mundo(B, A, C)))
            return t + d - t0
        o = lugares.buscar(en, self.mundo())
        T = lugares.tapa(o)
        c = self.en(t)
        s = self._libre(self._mano_de(mano, C.aca(centro_de(o))))
        R = rz(self.rumbo)
        pre = C.alla(c.cad + R @ Vector((SIG[s] * .18, -.45, 0)) * k)
        p = C.aca(lugares.sitio(T, pre, .03, [q.o for q in self.cosas.values()]))
        x = self._acercar(t, p, s, .45)
        if x:
            t += x
            c = self.en(t)
        h = nor(Vector((p.x, p.y, 0)) - Vector((*c.P[C.i["brazo_" + s]][:2], 0)), R @ FRENTE)
        W, H = self._palma_en(s, p, Z, h)
        self.t = max(self.t, t)
        self._mano_a(s, t, t + d, W, H, "apoyada")
        return t + d - t0

    def _en_mi_cuerpo(self, s, pt, t0, t1, texto=""):
        C, k = self.C, self.C.k
        o_ = "l" if s == "r" else "r"
        c = self.en(t1)
        cruz = pt in ("brazo", "codo", "hombro", "antebrazo", "mano")   # esas se tocan del otro lado
        tx = llano(texto)
        sb = "l" if "izq" in tx else "r" if "derech" in tx else (o_ if cruz else s)
        p, o, hacia = punto_del_cuerpo(C, c, pt, sb)
        sin = ("brazo_" + s, "ante_" + s, "mano_" + s) + tuple("%s%d_%s" % (d, j, s) for d in DEDOS for j in (1, 2, 3))
        A = self._piel(t1, sin)
        q = A.ray_cast(p + o * .30 * k, -o)[0] if A else None
        q = q if q is not None and (q - p).length < .2 * k else p
        S = c.P[C.i["brazo_" + s]]
        h = hacia(s) if hacia is not None else nor(q - S)
        W, H = self._palma_en(s, q, o, h)
        self._mano_a(s, t0, t1, W, H, C.cerrar_en(s, W, H, A), PARTES[pt][0].replace("#", sb), inclina=False)

    def p_brazos(self, t, seg=None, como="sueltos"):
        """Posturas de los dos brazos."""
        C, k = self.C, self.C.k
        d = self.d(seg or .8)
        c_ = llano(como)
        B = lambda c: c.pec
        P = lambda c: (c.P[C.i["brazo_l"]] + c.P[C.i["brazo_r"]]) / 2

        def en(s, w, h, n, ded, codo=None):
            sg = SIG[s]
            W = lambda c: P(c) + B(c) @ Vector((sg * w[0], w[1], w[2])) * k
            H = lambda c: C.giro_mano(s, B(c) @ Vector((sg * h[0], h[1], h[2])), B(c) @ Vector((sg * n[0], n[1], n[2])))
            self.pegado[s] = ""
            self.p["brazo_" + s].poner(t, t + d, C.alcanzar(s, W, H, (lambda c: B(c) @ Vector((sg * codo[0], codo[1], codo[2]))) if codo else None))
            self.p["dedos_" + s].poner(t, t + d, fijo(dedos(ded)))
        if c_.startswith("cruz"):
            en("r", (-.090, -.185, -.200), (-1, .62, .26), (.45, 1, .1), "relajada", (.5, .1, -1))
            en("l", (-.050, -.160, -.262), (-1, .60, .02), (.45, 1, 0), "relajada", (.5, .1, -1))
        elif "cintura" in c_ or "cadera" in c_ or "jarra" in c_:
            for s in "lr":
                en(s, (.235, .015, -.385), (-.62, -.62, -.42), (-.75, .55, .1), "apoyada", (1, .55, -.1))
        elif "bolsillo" in c_:
            for s in "lr":
                en(s, (.205, -.035, -.475), (-.10, -.22, -1), (-1, .1, 0), "relajada", (.8, .8, 0))
        elif "atras" in c_ or "espalda" in c_:
            en("r", (-.02, .165, -.43), (-.90, .06, -.42), (0, 1, 0), "relajada", (.7, .7, -.3))
            en("l", (.05, .150, -.40), (-.90, .06, -.42), (0, 1, 0), "relajada", (.7, .7, -.3))
        elif "cabeza" in c_ or "nuca" in c_:
            for s in "lr":
                en(s, (.075, .115, .225), (-.93, .10, .25), (0, -1, 0), "apoyada", (1, .15, .55))
        elif "arriba" in c_ or "alto" in c_:
            for s in "lr":
                en(s, (.24, -.05, .48), (.08, -.05, 1), (0, -1, 0), "plana", (1, .1, 0))
        elif "abierto" in c_:
            for s in "lr":
                en(s, (.46, -.21, -.08), (.75, -.62, .15), (0, -.35, 1), "plana", (.5, .4, -1))
        elif "junt" in c_ or "adelante" in c_ or "rezando" in c_:
            for s in "lr":
                en(s, (.030, -.30, -.31), (-.42, -.85, .10), (-1, .30, 0), "apoyada")
        else:
            for s in "lr":
                self._natural(s, t, t + d)
        return d

    def p_senalar(self, t, seg=None, a="", mano=""):
        C = self.C
        q = lugar_de(a or "frente", self)
        d = self.d(seg or .7)
        p = C.aca(q)
        s = self._libre(self._mano_de(mano, p))
        S = self.en(t).P[C.i["brazo_" + s]]
        v = nor(p - S)
        W = S + v * sum(C.largo[s][:2]) * .95
        n = nor(Vector((0, 0, -1)) - v * -v.z)
        self._mano_a(s, t, t + d, W, C.giro_mano(s, v, n), "senalar", inclina=False)
        return d + self.d(.4)

    def p_saludar(self, t, seg=None, mano=""):
        C, k = self.C, self.C.k
        s = self._libre(self._mano_de(mano))
        sg, d = SIG[s], self.d(.55)
        W = lambda c: c.P[C.i["brazo_" + s]] + c.pec @ Vector((sg * .17, -.18, .20)) * k

        def H(c):
            g = 14 * math.sin((c.t - t) * 11) if self.animar else 6
            return C.giro_mano(s, c.pec @ ry(G(g)) @ Vector((sg * .10, -.10, 1)), c.pec @ FRENTE)
        self.p["brazo_" + s].poner(t, t + d, C.alcanzar(s, W, H, lambda c: c.pec @ Vector((sg * .55, .2, -1))))
        self.p["dedos_" + s].poner(t, t + d, fijo(dedos("plana")))
        if not self.animar:
            return d
        fin = t + d + (seg or 1.5)
        self._natural(s, fin, fin + .7)
        return fin + .7 - t

    def p_telefono(self, t, seg=None, mano=""):
        """El celular en la oreja."""
        C, k = self.C, self.C.k
        t0 = t
        s = next((x for x in "rl" if self.tiene[x] is not None and self.tiene[x].o.get("actor_forma") == "plano"), None)
        if s is None:
            try:
                o = lugares.buscar("celular", self.mundo())
            except ValueError:
                o = objetos.hacer("celular")
                vivo.escena().collection.objects.link(o)
                o.matrix_world = T3(self.C.alla(self.en(t).P[C.i["pelvis"]] + rz(self.rumbo) @ Vector((-.2, -.35, .15)) * k), ID3)
                self._actualizar()
                self.creados.append(o.name)
            t += self.p_agarrar(t, None, o.name, mano)
            s = next(x for x in "lr" if self.tiene[x] is not None and self.tiene[x].o == o)
        self.t = max(self.t, t)
        sg, Gm = SIG[s], self.tiene[s].tramo(t)[2]
        Gi = Gm.inverted()
        tm, Rm = Gi.translation / C.esc, Gi.to_3x3().normalized()

        def mano_(c):
            i = C.i["cabeza"]
            cab = c.g[i] @ C.esq.reposo[i].transposed()
            p = c.P[i] + cab @ Vector((sg * .086, -.045, .012)) * k
            n = cab @ nor(Vector((-sg, -.10, .06)))              # la pantalla contra la oreja
            y = cab @ nor(Vector((-sg * .10, .52, .84)))
            y = nor(y - n * y.dot(n))
            Q = Matrix((y.cross(n), y, n)).transposed()
            return p + Q @ tm, Q @ Rm
        d = self.d(seg or .8)
        self._mano_a(s, t, t + d, lambda c: mano_(c)[0], lambda c: mano_(c)[1], None, inclina=False)
        self.pegado[s] = "cabeza"
        return t + d - t0

    def p_abrazar(self, t, seg=None, a=""):
        """Los dos brazos alrededor de otra persona que está enfrente."""
        C, k = self.C, self.C.k
        per = quien_es(a)
        if per is None:
            raise ValueError("Dime a quién abraza. Hay: " + ", ".join(vivo.personajes()))
        B = Cuerpo(per)
        cb = B.leer()
        B.resolver(cb)
        pecho = C.aca(B.alla((cb.P[B.i["brazo_l"]] + cb.P[B.i["brazo_r"]]) / 2))
        t0 = t
        w = nor(Vector((pecho.x - self.lugar.x, pecho.y - self.lugar.y, 0)), rz(self.rumbo) @ FRENTE)
        r = math.atan2(w.x, -w.y)
        if self.postura == "de_pie":
            t += self._ir(t, Vector((pecho.x, pecho.y, 0)) - w * .30 * k + rz(r) @ X * .075 * k, r, [])
            if not self.animar:
                self._ponerse(t, t + .01, *self._parado(self.lugar, r))
        self.t = max(self.t, t)
        d = self.d(seg or 1.0)
        A = arbol_mundo(B, B.arbol_piel(), C)
        izq = rz(r) @ X
        for s, z, x in (("l", -.12, .03), ("r", .02, -.02)):
            sg = SIG[s]
            p = Vector((pecho.x, pecho.y, pecho.z)) + izq * (x + sg * .045) * k + w * .05 * k + Z * z * k
            q = A.ray_cast(p + w * .45 * k, -w)[0] if A else None
            q = q if q is not None else p + w * .13 * k
            W, H = self._palma_en(s, q, w, nor(-izq * sg + Z * (.22 if s == "r" else -.05)))
            self._mano_a(s, t, t + d, W, H, "apoyada", codo=izq * sg + w * .2 - Z * .35, inclina=False)
        self.p["cab"].poner(t, t + d, self._cabeza_rel(rz(G(-14)) @ ry(G(12)) @ rx(G(6))))
        return t + d - t0

    # --- cabeza y cara
    def _hacia(self, punto):
        def f(c):
            R, (oi, oa) = self.C.mirar(c, punto(c))
            return R, (oi, oa, 1.0)
        return f

    def p_mirar(self, t, seg=None, a="camara"):
        C, d = self.C, self.d(seg or .55)
        n = llano(a)
        DIR = {"frente": (0, -1, 0), "adelante": (0, -1, 0), "arriba": (0, -1, .62), "cielo": (0, -1, .9), "techo": (0, -1, .8), "abajo": (0, -1, -.62), "piso": (0, -1, -.95), "suelo": (0, -1, -.95),
               "izquierda": (1, -.8, 0), "derecha": (-1, -.8, 0), "lejos": (.22, -1, .03), "atras": (.95, .35, 0), "horizonte": (.1, -1, .02)}
        self._mirando = True
        per = quien_es(a) if n not in DIR else None
        self.mira = per.name if per is not None else "camara" if "camara" in n else ""
        if n in DIR:
            v = Vector(DIR[n])
            punto = lambda c: C.en_cabeza(C.ojos0, c.g, c.P) + (rz(math.atan2(*(lambda y: (y.x, -y.y))(c.pel @ FRENTE))) if self.postura != "acostado" else c.pec) @ v * 4
        elif n in ("mano", "sus manos", "manos", "la mano"):
            punto = lambda c: c.P[C.i["pelvis"]] + c.pec @ Vector((0, -.35, .12)) * C.k
        else:
            q = next((x for x in self.tiene.values() if x is not None and (llano(x.o.name) in n or n in llano(x.o.name))), None)
            if q is not None:                                  # algo que lleva en la mano: lo sigue
                s = next(x for x in "lr" if self.tiene[x] is q)
                br = self.p["brazo_" + s]

                def punto(c):
                    U, F, H, clav = br.en(c.t, c)
                    S, e = C.hombro(c, s, clav or c.pec), C.esq
                    return S + U @ (e.cab("ante_" + s) - e.cab("brazo_" + s)) + F @ (e.cab("mano_" + s) - e.cab("ante_" + s)) + H @ e.r["mano_" + s] * .1
            else:
                m = lugar_de(a, self, ojos=True)
                if m is None:
                    raise ValueError("No sé dónde es «%s»." % (a,))
                m = C.aca(m)
                punto = lambda c: m
        self.p["cab"].poner(t, t + d, self._hacia(punto))
        return self.d(.25) if self.animar else d

    def p_cara(self, t, seg=None, emocion="", fuerza=1.0, gestos=None):
        v = NADA.copy()
        if emocion:
            for k, x in escena.EMOCIONES[escena.cara_lista(emocion)].items():
                v[N_GESTOS[k]] = x * float(fuerza or 1)
        for k, x in (gestos or {}).items():
            if k in N_GESTOS:
                v[N_GESTOS[k]] = float(x)
        self.p["cara"].poner(t, t + self.d(seg or .4), fijo(np.clip(v, 0, 1)))
        return self.d(.15)

    def p_inclinar(self, t, seg=None, adelante=0.0, lado=0.0, giro=0.0):
        d = self.d(seg or .7)
        R = rz(self.rumbo)
        E = R @ rz(G(max(-60, min(60, float(giro))))) @ ry(G(max(-35, min(35, float(lado))))) @ rx(G(max(-35, min(75, float(adelante))))) @ R.transposed()
        self.p["extra"].poner(t, t + d, fijo(E))
        return d

    def p_hablar(self, t, seg=None, texto=""):
        """Mueve la boca según las letras de lo que dice."""
        letras = [x for x in llano(texto or "bueno, la verdad no se que decirte") if x.isalpha() or x in " ,.?!"]
        F = {"a": cara_de(jawOpen=.44, mouthLowerDown=.18), "e": cara_de(jawOpen=.25, mouthStretch=.28, mouthSmile=.10), "i": cara_de(jawOpen=.11, mouthSmile=.28, mouthStretch=.18),
             "o": cara_de(jawOpen=.30, mouthFunnel=.48), "u": cara_de(jawOpen=.14, mouthPucker=.58), "m": cara_de(mouthPress=.28, mouthRollLower=.16), "f": cara_de(jawOpen=.06, mouthRollLower=.30, mouthUpperUp=.16),
             "l": cara_de(jawOpen=.17), " ": cara_de(jawOpen=.02)}
        F.update({"b": F["m"], "p": F["m"], "v": F["m"], "w": F["u"], "y": F["i"], ",": F[" "], ".": F[" "], "?": F[" "], "!": F[" "]})
        if not self.animar:
            self.p["boca"].poner(t, t + .01, fijo(F["e"]))
            return .01
        dur = [(.34 if x in ".?!" else .22 if x == "," else .045 if x == " " else .092 if x in "aeiou" else .058) for x in letras]
        T = sum(dur)
        k = (seg / T) if seg else 1.0
        marcas = np.r_[0, np.cumsum(dur)] * k
        V = np.array([F.get(x, F["l"]) for x in letras])

        def f(c):
            u = c.t - t
            w = np.exp(-.5 * ((marcas[:-1] + np.array(dur) * k / 2 - u) / .045) ** 2)
            return (V * w[:, None]).sum(0) / max(w.sum(), 1e-6) * min(1.0, max(0.0, (T * k - u) / .1)) if 0 <= u <= T * k else NADA
        self.p["boca"].poner(t, t + .05, f)
        self.p["boca"].poner(t + T * k, t + T * k + .1, fijo(NADA))
        base = self.p["extra"].valor(t)
        self.p["extra"].poner(t, t + .2, lambda c: base(c) @ rx(G(1.6 * math.sin((c.t - t) * 4.1))) @ rz(G(2.2 * math.sin((c.t - t) * 2.3))))
        self.p["extra"].poner(t + T * k, t + T * k + .3, base)
        return T * k

    def _cabecear(self, t, seg, eje, grados, veces):
        base = self.p["cab"].valor(t)
        d = self.d(seg or .42 * veces + .2)
        R = (lambda x: rx(G(x))) if eje == "x" else (lambda x: rz(G(x)))
        if not self.animar:
            self.p["cab"].poner(t, t + .01, lambda c: (lambda b: (b[0] @ R(grados * .7), b[1]))(base(c)))
            return .01
        self.p["cab"].poner(t, t + .12, lambda c: (lambda b: (b[0] @ R(grados * math.sin((c.t - t) / d * math.pi * 2 * veces) * min(1, (t + d - c.t) / .2)), b[1]))(base(c)))
        self.p["cab"].poner(t + d, t + d + .15, base)
        return d

    def p_asentir(self, t, seg=None):
        return self._cabecear(t, seg, "x", 9, 2)

    def p_negar(self, t, seg=None):
        return self._cabecear(t, seg, "z", 15, 2)

    def p_esperar(self, t, seg=None):
        return self.d(seg or 1.0)

    def p_pierna(self, t, seg=None, lado="derecha", adelante=0.0, abre=0.0, sube=0.0):
        """Mueve un pie desde donde está, en centímetros."""
        s, d, k = "l" if llano(lado).startswith("izq") else "r", self.d(seg or .7), .01
        a = self.en(t).pies[s]
        R = rz(self.rumbo)
        p = a[0] + R @ Vector((SIG[s] * float(abre), -float(adelante), float(sube))) * k
        self.p["pie_" + s].poner(t, t + d, fijo((p, a[1], a[2], a[3])), suave, lambda x, y, u: m_pie(x, y, u, .03))
        return d

    # .................................................. dejarlo en Blender
    def guardar_estado(self):
        c = self.en(self.t + .02)
        base = c.pel.transposed() @ self.p["pec"].en(self.t + .02, c)
        self.rig["actor_estado"] = json.dumps({"postura": self.postura, "mueble": self.mueble, "pecho": [round(x, 5) for x in base.to_quaternion()], "mira": getattr(self, "mira", estado(self.rig).get("mira", "")),
                                               "pegado": {s: x for s, x in self.pegado.items() if x},
                                               "tiene": {s: q.o.name for s, q in self.tiene.items() if q is not None}})

    def foto(self):
        """Deja la pose del final y a los objetos en su sitio."""
        C, t = self.C, self.t + .02
        c = self.en(t)
        q, loc = C.escribir(c)
        self._actualizar()
        mats = {n: self.donde(x, t, c) for n, x in self.cosas.items()}
        self._centrar(c)
        self._actualizar()
        for n, x in self.cosas.items():
            _, s, _ = x.tramo(t)
            soltar_animacion(x.o)
            desatar(x.o)
            x.o.matrix_world = mats[n]
            if s is not None:
                atar(x.o, self.rig, C.esq.m["mano_" + s], mats[n])
        self._actualizar()
        self.guardar_estado()

    def _centrar(self, c):
        """El objeto del personaje queda debajo de él: así se lo puede mover a mano sin sorpresas."""
        rig, C = self.rig, self.C
        if rig.parent is not None or any(not x.mute for x in rig.constraints):
            return
        c = C.leer()
        M1 = C.M.copy()
        p = C.alla(Vector((c.cad.x, c.cad.y, 0)) if self.postura != "de_pie" else self.lugar)
        rig.rotation_mode = "XYZ"
        yaw = (C.R @ rz(self.rumbo)).to_euler("XYZ").z
        rig.matrix_world = Matrix.Translation((p.x, p.y, M1.translation.z)) @ Matrix.Rotation(yaw, 4, "Z") @ Matrix.Diagonal((*M1.to_scale(), 1))
        self._actualizar()
        C.colocar()
        T = C.Mi @ M1
        A = T.to_3x3().normalized()
        c.cad = T @ c.cad
        c.pel, c.pec, c.cab = A @ c.pel, A @ c.pec, A @ c.cab
        for s in "lr":
            x = c.pies[s]
            c.pies[s] = (T @ x[0], A @ x[1], A @ x[2], A @ x[3] if x[3] is not None else None)
        C.escribir(c)

    def video(self, nombre="", sigue=False, cola=.6):
        """Guarda todos los cuadros como una toma. Devuelve la acción."""
        C, s = self.C, vivo.escena()
        fps = s.render.fps / s.render.fps_base
        n = int(math.ceil((self.t + cola) * fps)) + 1
        n = min(n, int(fps * 180))
        Q, L, F, O = [], [], [], {k: [] for k in self.cosas}
        for i in range(n):
            t = i / fps
            c = self.en(t)
            q, loc = C.resolver(c)
            q = q.reshape(-1, 4)
            if Q:
                q = np.where((q * Q[-1]).sum(1, keepdims=True) < 0, -q, q)
            Q.append(q)
            L.append(loc)
            F.append(np.clip(c.cara, 0, 1).astype(np.float32))
            for k, x in self.cosas.items():
                O[k].append(self.donde(x, t, c))
            if i % 12 == 11:
                yield i / n
        Q, L, F = np.array(Q).reshape(n, -1), np.array(L), np.array(F)
        objs = {k: _curvas_de(v) for k, v in O.items()}
        previa = self.previa if sigue else None
        if previa is not None:                               # sigue a la toma anterior: se juntan
            q0 = previa[0][-1].reshape(-1, 4)
            sg = np.where((q0 * Q[0].reshape(-1, 4)).sum(1, keepdims=True) < 0, -1.0, 1.0).astype(np.float32)
            Q = (Q.reshape(n, -1, 4) * sg[None]).reshape(n, -1)
            m = len(previa[0])
            for k in set(objs) | set(previa[3]):
                a, b = previa[3].get(k), objs.get(k)
                a = a if a is not None else np.repeat(b[:1], m, 0)
                b = b if b is not None else np.repeat(a[-1:], n, 0)
                g = np.where((a[-1, 3:7] * b[0, 3:7]).sum() < 0, -1.0, 1.0)
                b = b.copy()
                b[:, 3:7] *= g
                objs[k] = np.concatenate((a, b[1:]))
            Q, L, F = np.concatenate((previa[0], Q[1:])), np.concatenate((previa[1], L[1:])), np.concatenate((previa[2], F[1:]))
        a = vivo.llenar_accion(vivo.nueva_accion("toma", self.rig, nombre), C.esq, Q, L, F)
        for k, v in objs.items():
            o = bpy.data.objects.get(k)
            if o is None:
                continue
            soltar_animacion(o)
            desatar(o)
            animar_objeto(a, o, v)
        a["texto"] = True
        self.guardar_estado()
        vivo.ajustar_tiempo()
        return a


# ------------------------------------------------------------------ ayudas
def C_i(obra, *partes):
    return next(obra.C.i[p] for p in partes if p in obra.C.i)


def estado(rig):
    try:
        return json.loads(rig.get("actor_estado", "{}"))
    except ValueError:
        return {}


def soltar_estado(rig, o):
    e = estado(rig)
    t = {s: n for s, n in e.get("tiene", {}).items() if n != o.name}
    if t != e.get("tiene", {}):
        e["tiene"] = t
        rig["actor_estado"] = json.dumps(e)


def medidas(o):
    b = np.array([tuple(x) for x in o.bound_box])
    lo, hi = Vector(b.min(0)), Vector(b.max(0))
    if o.get("actor_cosa") == "taza":                        # sin contar el asa
        hi.x = -lo.x
    return lo, hi


def adivinar(o):
    """Qué forma tiene una cosa que no hice yo, por su nombre y sus medidas."""
    n = llano(o.name)
    for k, v in (("taza", "vaso"), ("mug", "vaso"), ("vaso", "vaso"), ("copa", "copa"), ("botella", "botella"), ("lata", "lata"), ("celular", "plano"), ("telefono", "plano"),
                 ("libro", "plano"), ("control", "plano"), ("tablet", "plano"), ("maleta", "maleta")):
        if k in n:
            return v
    lo, hi = medidas(o)
    d = sorted((hi - lo) * 1.0)
    if d[0] < .03 and d[2] < .35 and (hi - lo).z == d[0]:
        return "plano"
    x, y, z = hi - lo
    return "cilindro" if max(x, y) < .11 and z < .4 and max(x, y) / max(1e-6, min(x, y)) < 1.4 else "otra"


def centro_de(o):
    """El centro de un objeto o persona, en el mundo."""
    if o.type == "ARMATURE":
        m = nucleo.reconocer(o)
        return o.matrix_world @ o.pose.bones[m["pelvis"]].head
    fam = lugares.familia(o)
    if not fam:
        return o.matrix_world.translation.copy()
    lo, hi = lugares.limites(fam)
    return (lo + hi) / 2


def quien_es(nombre):
    n = llano(nombre)
    for x in vivo.personajes():
        if n and (n in llano(x) or llano(x) in n):
            return bpy.data.objects[x]
    return None


def ojos_de(rig):
    C = Cuerpo(rig)
    c = C.leer()
    C.resolver(c)
    return C.alla(C.en_cabeza(C.ojos0, c.g, c.P))


def lugar_de(a, obra=None, ojos=False, piso=False):
    """Un punto del mundo a partir de lo que se pida: {x, y}, «camara», una persona o un objeto."""
    if isinstance(a, dict) and ("x" in a or "y" in a):
        return Vector((float(a.get("x") or 0), float(a.get("y") or 0), float(a.get("z") or 0)))
    if isinstance(a, (list, tuple)) and len(a) >= 2:
        return Vector((float(a[0]), float(a[1]), float(a[2]) if len(a) > 2 else 0))
    n = llano(a)
    if "camara" in n or n in ("nosotros", "jugador", "espectador"):
        s = vivo.escena()
        if s.camera is None and obra is not None:             # todavía no hay cámara: mira hacia donde suele ir
            return obra.C.alla(Vector((obra.lugar.x, obra.lugar.y, obra.piso + 1.5 * obra.C.k))) + Vector((0, -3, 0))
        return s.camera.matrix_world.translation.copy() if s.camera else None
    p = quien_es(n)
    if p is not None and (obra is None or p != obra.rig):
        return ojos_de(p) if ojos else centro_de(p)
    if obra is not None:
        q = {"izquierda": (1, 0, 0), "derecha": (-1, 0, 0), "adelante": (0, -1, 0), "frente": (0, -1, 0), "atras": (0, 1, 0)}.get(n)
        if q:
            return obra.C.alla(Vector((obra.lugar.x, obra.lugar.y, obra.piso + 1.2 * obra.C.k)) + rz(obra.rumbo) @ Vector(q) * 1.5)
    o = lugares.buscar(a, obra.mundo() if obra is not None else None)
    if obra is not None and o.name in obra.cosas:
        return obra.donde(obra.cosas[o.name], obra.t).translation.copy()
    return centro_de(o)


def es_mueble(a, obra):
    return not isinstance(a, (dict, list, tuple)) and quien_es(a) is None and "camara" not in llano(a) and llano(a) not in ("izquierda", "derecha", "adelante", "frente", "atras")


def radio_de(a, obra):
    o = lugares.buscar(a, obra.mundo())
    lo, hi = lugares.limites(lugares.familia(o) or [o])
    v = obra.mundo() - (lo + hi) / 2
    v.z = 0
    v = nor(v, X)
    return min(abs((hi.x - lo.x) / 2 / v.x) if abs(v.x) > 1e-3 else 9, abs((hi.y - lo.y) / 2 / v.y) if abs(v.y) > 1e-3 else 9)


# parte: (hueso, dónde (en metros, para alguien de 1.70: x hacia afuera), hacia afuera, hacia dónde apuntan los dedos)
PARTES = {
    "cabeza": ("cabeza", (.02, -.02, .17), (.25, 0, 1), (-.6, -.8, 0)), "frente": ("cabeza", (.01, -.10, .10), (.1, -1, .35), (-1, 0, .25)),
    "mejilla": ("cabeza", (.052, -.066, -.030), (.88, -.42, -.18), (0, .62, 1)), "menton": ("cabeza", (.012, -.105, -.062), (.15, -.55, -.80), (-.35, .5, .6)),
    "boca": ("cabeza", (.0, -.108, -.028), (.05, -1, 0), (-1, 0, .25)), "oreja": ("cabeza", (.075, -.015, .025), (1, -.15, 0), (0, .3, 1)),
    "nuca": ("cabeza", (.02, .055, -.01), (.25, 1, -.1), (-1, .1, .2)), "cuello": ("cuello", (.045, -.035, .045), (.75, -.6, 0), (-.3, .9, .3)),
    "hombro": ("brazo_#", (.010, -.005, .035), (.30, -.10, 1), None), "brazo": ("brazo_#", (.055, 0, -.12), (1, -.25, 0), None),
    "codo": ("ante_#", (.03, .03, 0), (.8, .5, 0), None), "antebrazo": ("ante_#", (.02, -.02, -.10), (.3, -.6, .7), None),
    "mano": ("mano_#", (.02, -.03, -.05), (.4, -.6, .7), None),
    "pecho": ("pecho", (.035, -.13, .13), (.1, -1, .15), (-1, 0, .30)), "espalda": ("pecho", (.05, .13, .10), (.1, 1, 0), None),
    "estomago": ("pelvis", (.015, -.13, .20), (.1, -1, 0), (-1, 0, .05)), "cintura": ("pelvis", (.155, -.01, .14), (1, -.15, 0), (-.2, -1, -.25)),
    "cadera": ("pelvis", (.165, -.02, .03), (1, -.2, 0), (-.25, -1, -.5)), "muslo": ("muslo_#", (.03, -.08, -.20), (.15, -1, .1), None),
    "rodilla": ("pierna_#", (0, -.055, .01), (.05, -1, .15), None),
}
OTROS_NOMBRES = {"cachete": "mejilla", "cara": "mejilla", "barbilla": "menton", "labios": "boca", "corazon": "pecho", "barriga": "estomago", "vientre": "estomago", "abdomen": "estomago",
                 "pelo": "cabeza", "cabello": "cabeza", "pierna": "muslo", "muneca": "antebrazo", "sien": "oreja"}


def parte_del_cuerpo(t):
    n = llano(t)
    for k in (n, n.split(" ")[0] if n else ""):
        k = OTROS_NOMBRES.get(k, k)
        if k in PARTES:
            return k
        if k.rstrip("s") in PARTES:
            return k.rstrip("s")
    return None


def punto_del_cuerpo(C, c, parte, s, desde=None):
    """(punto, hacia afuera, dedos) de una parte del cuerpo como está ahora, en los ejes de ese personaje."""
    hueso, p, o, dd = PARTES[parte]
    hueso = hueso.replace("#", s)
    e, sg, k = C.esq, SIG[s], C.k
    if hueso == "pecho":
        col = e.m.get("columna")
        i = e.indice[col[-1]] if col else C.i["pelvis"]
    else:
        i = C.i.get(hueso, C.i["cabeza"])
    R = c.g[i] @ e.reposo[i].transposed()
    if hueso[:5] in ("brazo", "ante_"):                       # esos cuelgan: el eje Z va de vuelta por el hueso
        u = R @ -e.r[hueso[:5] + s if hueso[:5] == "ante_" else "brazo_" + s]
        f = c.pec @ FRENTE
        f = nor(f - u * f.dot(u), c.pec @ X)
        R = Matrix((u.cross(-f) * 1, -f, u)).transposed()
        if (R @ X).dot(c.pec @ X) < 0:
            R = R @ Matrix.Diagonal((-1, 1, 1))
    v = lambda x: R @ Vector((x[0] * sg, x[1], x[2]))
    fuera = nor(v(o))
    if parte == "espalda" and desde is not None:
        pass
    dedos_ = None if dd is None else (lambda s2: R @ nor(Vector((dd[0] * SIG[s2], dd[1], dd[2]))))
    return c.P[i] + v(p) * k, fuera, dedos_


class arbol_mundo:
    """El árbol de otro personaje, visto desde los ejes de este."""

    def __init__(self, B, A, C):
        self.A, self.T = A, B.Mi @ C.M
        self.Ti = self.T.inverted()
        self.R, self.Ri = self.T.to_3x3().normalized(), self.Ti.to_3x3().normalized()

    def _v(self, r):
        return (None, None, None, None) if r[0] is None else (self.Ti @ r[0], self.Ri @ r[1], r[2], r[3])

    def find_nearest(self, p):
        return self._v(self.A.find_nearest(self.T @ p))

    def ray_cast(self, p, d):
        return self._v(self.A.ray_cast(self.T @ p, self.R @ d))


AGARRE = "En la mano"


def atar(o, rig, hueso, M):
    """El objeto sigue a la mano aunque después muevas al personaje."""
    x = o.constraints.new("CHILD_OF")
    x.name = AGARRE
    x.target, x.subtarget = rig, hueso
    x.inverse_matrix = (rig.matrix_world @ rig.pose.bones[hueso].matrix).inverted()


def desatar(o):
    for x in [x for x in o.constraints if x.name.startswith(AGARRE)]:
        o.constraints.remove(x)


def soltar_animacion(o):
    ad = o.animation_data
    if ad is not None and ad.action is not None:
        ad.action.use_fake_user = True
        ad.action = None


def _curvas_de(Ms):
    """Lugar, giro y tamaño por cuadro: [n, 10]."""
    out = np.empty((len(Ms), 10), np.float32)
    for i, M in enumerate(Ms):
        l, q, e = M.decompose()
        q = np.array(q)
        if i and (q * out[i - 1, 3:7]).sum() < 0:
            q = -q
        out[i] = (*l, *q, *e)
    return out


def animar_objeto(accion, o, v, inicio=1):
    """Los cuadros de un objeto van en la misma toma del personaje."""
    o.rotation_mode = "QUATERNION"
    if o.parent is not None:
        M = o.matrix_world.copy()
        o.parent = None
        o.matrix_world = M
    ad = o.animation_data_create()
    ad.action = accion
    n = len(v)
    co = np.empty(n * 2, np.float32)
    co[0::2] = np.arange(n) + inicio
    for ruta, a, cuantos in (("location", 0, 3), ("rotation_quaternion", 3, 4), ("scale", 7, 3)):
        for j in range(cuantos):
            f = accion.fcurve_ensure_for_datablock(o, ruta, index=j, group_name="Objeto")
            f.keyframe_points.add(n)
            co[1::2] = v[:, a + j]
            f.keyframe_points.foreach_set("co", co)
            f.keyframe_points.foreach_set("interpolation", np.full(n, 1, np.int32))
            f.update()


def leer_toma(rig, esq):
    """Los cuadros de la toma que tiene puesta, para seguirla: (giros, lugares, cara, {objeto: cuadros}) o None."""
    ad = rig.animation_data
    a = ad.action if ad is not None else None
    if a is None or a.get("modo_actor") != "toma":
        return None
    n = int(round(a.frame_range[1] - a.frame_range[0])) + 1
    f0 = a.frame_range[0]
    Q = np.tile(np.array([1, 0, 0, 0], np.float32), (n, len(esq.huesos)))
    L, F, O = np.zeros((n, len(esq.huesos) * 3), np.float32), np.zeros((n, len(nucleo.GESTOS)), np.float32), {}
    for capa in a.layers:
        for tira in capa.strips:
            for bolsa in tira.channelbags:
                ran = next((s for s in a.slots if s.handle == bolsa.slot_handle), None)
                nom = ran.name_display if ran is not None else ""
                for f in bolsa.fcurves:
                    v = np.array([f.evaluate(f0 + i) for i in range(n)], np.float32)
                    p, j = f.data_path, f.array_index
                    if p.startswith("pose.bones["):
                        h, prop = p[12:].split('"].', 1)
                        i = esq.indice.get(h)
                        if i is not None and prop == "rotation_quaternion":
                            Q[:, i * 4 + j] = v
                        elif i is not None and prop == "location":
                            L[:, i * 3 + j] = v
                    elif p.startswith("key_blocks["):
                        g = nucleo.N_GESTOS.get(p[12:].split('"]', 1)[0].replace("!ex-", ""))
                        if g is not None:
                            F[:, g] = v
                    elif p in ("location", "rotation_quaternion", "scale") and nom != rig.name:
                        M = O.setdefault(nom, np.tile(np.array([0, 0, 0, 1, 0, 0, 0, 1, 1, 1], np.float32), (n, 1)))
                        M[:, {"location": 0, "rotation_quaternion": 3, "scale": 7}[p] + j] = v
    return Q, L, F, O


def refrescar_miradas(quien=""):
    """Los que estaban mirando a alguien (o a la cámara) que se movió, lo siguen mirando."""
    escena.actualizar()
    for n in vivo.personajes():
        rig = bpy.data.objects[n]
        m = estado(rig).get("mira", "")
        if n != quien and m and m == (quien or "camara") and (rig.animation_data is None or rig.animation_data.action is None):
            try:
                O = Obra(rig, False)
                O.p_mirar(0.0, None, m)
                O.t = .02
                O.C.escribir(O.en(.03))
                O.guardar_estado()
            except ValueError:
                pass


# ------------------------------------------------------------------ lo que llama la IA
def actuar(personaje="", pasos=(), modo="foto", sigue=False, nombre=""):
    """Generador: hace los pasos y va soltando el control para que la pantalla no se trabe."""
    rig = escena.rig_de(personaje)
    if isinstance(pasos, dict):
        pasos = [pasos]
    if not pasos:
        raise ValueError("Faltan los pasos.")
    animar = llano(modo).startswith(("vid", "anim"))
    escena._pose_lista(rig)
    s = vivo.escena()
    vivo.reproducir(False)
    previa = None
    if animar and sigue:
        previa = leer_toma(rig, nucleo.Esqueleto(rig))
        if previa is not None:
            s.frame_set(int(rig.animation_data.action.frame_range[1]))
    escena.actualizar()
    # Se suelta la animación que tenía (queda guardada) sin que se pierda la pose en que está.
    esq = nucleo.Esqueleto(rig)
    for d in vivo._datos_animables(esq):
        ad = d.animation_data
        if ad is not None and ad.action is not None:
            vals = {k.name: k.value for k in d.key_blocks} if hasattr(d, "key_blocks") else None
            ad.action.use_fake_user = True
            ad.action = None
            for k, v in (vals or {}).items():
                d.key_blocks[k].value = v
    escena.actualizar()
    yield
    O = Obra(rig, animar)
    O.previa = previa
    hechos, fallas = [], []
    for i, p in enumerate(pasos):
        p = {"haz": p} if isinstance(p, str) else dict(p)
        cual = str(p.get("haz", p.get("accion", "?")))
        try:
            O.paso(p)
            hechos.append(cual)
        except ValueError as e:
            fallas.append("paso %d (%s): %s" % (i + 1, cual, e))
        yield
    if not hechos:
        raise ValueError("; ".join(fallas))
    out = {"personaje": rig.name, "hecho": hechos, "postura": O.postura}
    if animar:
        g = O.video(nombre, sigue)
        while True:
            try:
                next(g)
                yield
            except StopIteration as fin:
                a = fin.value
                break
        fps = s.render.fps / s.render.fps_base
        out.update(toma=a.name, segundos=round((a.frame_range[1] - a.frame_range[0]) / fps, 1))
        s.frame_set(int(a.frame_range[0]))
    else:
        O.foto()
        refrescar_miradas(rig.name)
    if O.creados:
        out["puse"] = O.creados
    if any(O.tiene.values()):
        out["en_la_mano"] = {("izquierda" if x == "l" else "derecha"): q.o.name for x, q in O.tiene.items() if q is not None}
    if O.notas:
        out["ojo"] = O.notas
    if fallas:
        out["no_salio"] = fallas
    escena._recordar(rig)
    vivo.redibujar()
    return out
