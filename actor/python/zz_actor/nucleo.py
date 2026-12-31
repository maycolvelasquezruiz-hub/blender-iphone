"""Modo Actor: de los puntos que lee la cámara a los giros de los huesos del personaje.

No sabe nada del iPhone ni de la pantalla: recibe una lectura (cuerpo, manos, cara, inclinación del
teléfono) y mueve un esqueleto de Blender. Por eso se puede probar en cualquier computadora.

Ejes: X a la derecha de la imagen, Y alejándose de la cámara, Z hacia arriba. El personaje mira hacia
-Y, o sea hacia la cámara, como quien actúa.
"""
import math
import re

import numpy as np
from mathutils import Matrix, Quaternion, Vector

GESTOS = (  # el orden en que los manda el iPhone (el de ARKit)
    "browDownLeft browDownRight browInnerUp browOuterUpLeft browOuterUpRight cheekPuff cheekSquintLeft "
    "cheekSquintRight eyeBlinkLeft eyeBlinkRight eyeLookDownLeft eyeLookDownRight eyeLookInLeft eyeLookInRight "
    "eyeLookOutLeft eyeLookOutRight eyeLookUpLeft eyeLookUpRight eyeSquintLeft eyeSquintRight eyeWideLeft "
    "eyeWideRight jawForward jawLeft jawOpen jawRight mouthClose mouthDimpleLeft mouthDimpleRight mouthFrownLeft "
    "mouthFrownRight mouthFunnel mouthLeft mouthLowerDownLeft mouthLowerDownRight mouthPressLeft mouthPressRight "
    "mouthPucker mouthRight mouthRollLower mouthRollUpper mouthShrugLower mouthShrugUpper mouthSmileLeft "
    "mouthSmileRight mouthStretchLeft mouthStretchRight mouthUpperUpLeft mouthUpperUpRight noseSneerLeft "
    "noseSneerRight tongueOut").split()
N_GESTOS = {n: i for i, n in enumerate(GESTOS)}
# Al hacer de espejo, lo izquierdo pasa a la derecha.
ESPEJO_GESTOS = np.array([N_GESTOS[n.replace("Left", "#").replace("Right", "Left").replace("#", "Right")] for n in GESTOS])
ESPEJO_CUERPO = np.array([0, 4, 5, 6, 1, 2, 3, 8, 7, 10, 9, 12, 11, 14, 13, 16, 15, 18, 17, 20, 19, 22, 21,
                          24, 23, 26, 25, 28, 27, 30, 29, 32, 31])
DEDOS = (("pulgar", 1), ("indice", 5), ("medio", 9), ("anular", 13), ("menique", 17))
LADOS = {"l": dict(ho=11, co=13, mu=15, me=17, ix=19, pu=21, ca=23, ro=25, to=27, ta=29, pi=31),
         "r": dict(ho=12, co=14, mu=16, me=18, ix=20, pu=22, ca=24, ro=26, to=28, ta=30, pi=32)}
X, Y, Z = Vector((1, 0, 0)), Vector((0, 1, 0)), Vector((0, 0, 1))
FRENTE = Vector((0, -1, 0))
ID3 = Matrix.Identity(3)


# ------------------------------------------------------------------ utilidades
def nor(v, si_cero=Z):
    n = v.length
    return v / n if n > 1e-8 else si_cero.copy()


def marco(u, s):
    """Tres ejes perpendiculares: el primero sigue a «u»; «s» dice hacia dónde queda el segundo plano."""
    u = nor(u)
    n = u.cross(s)
    if n.length < 1e-6:
        n = u.orthogonal()
    n = nor(n)
    return Matrix((u, n, u.cross(n))).transposed()


def giro_entre(ur, sr, ut, st):
    """El giro que lleva la pareja de direcciones de reposo a la medida."""
    return marco(ut, st) @ marco(ur, sr).transposed()


def mezclar(a, b, k):
    if k <= 0:
        return a.copy()
    if k >= 1:
        return b.copy()
    return a.to_quaternion().slerp(b.to_quaternion(), k).to_matrix()


def limitar_giro(m, grados):
    """Recorta un giro para que no pase de tantos grados."""
    q = m.to_quaternion()
    if q.w < 0:
        q.negate()
    if q.angle > math.radians(grados):
        q = Quaternion(q.axis, math.radians(grados))
    return q.to_matrix()


def torsion(m, eje):
    """Cuánto gira «m» alrededor de «eje», en radianes (-pi a pi)."""
    q = m.to_quaternion()
    a = 2 * math.atan2(q.x * eje.x + q.y * eje.y + q.z * eje.z, q.w)
    return (a + math.pi) % (2 * math.pi) - math.pi


class Suave:
    """Filtro «un euro»: quieto cuando estás quieto y sin retraso cuando te mueves rápido."""

    apagado = False  # para una toma ya suavizada entera

    def __init__(self, corte=1.4, beta=.9, corte_d=1.0):
        self.corte, self.beta, self.corte_d = corte, beta, corte_d
        self.x = self.dx = self.t = None

    def reiniciar(self):
        self.x = None

    def __call__(self, x, t):
        if self.apagado:
            self.x = x
            return x
        if self.x is None or self.x.shape != x.shape or t - self.t > .6 or t < self.t:
            self.x, self.dx, self.t = x.copy(), np.zeros_like(x), t
            return x
        dt = t - self.t
        if dt <= 1e-4:
            return self.x
        self.t = t
        k = lambda c: 1 / (1 + 1 / (2 * math.pi * c * dt))
        d = (x - self.x) / dt
        self.dx = self.dx + k(self.corte_d) * (d - self.dx)
        rap = np.linalg.norm(self.dx, axis=-1, keepdims=True) if x.ndim > 1 else np.abs(self.dx)
        a = k(self.corte + self.beta * rap * 4)
        self.x = self.x + a * (x - self.x)
        return self.x


# ------------------------------------------------------------------ esqueletos
def _patrones():
    dedo = {"pulgar": "thumb|pulgar", "indice": "index|indice", "medio": "middle|medio", "anular": "ring|anular",
            "menique": "pinky|menique|little"}
    p = [("pelvis", r"pelvis|hips|cadera"), ("cuello", r"neck(_?0?1)?|cuello"), ("cabeza", r"head|cabeza")]
    for r, e in (("clav", "clavicle|clav|leftshoulder|rightshoulder|shoulder"), ("ante", "lowerarm|forearm|antebrazo"),
                 ("brazo", "upperarm|upper_arm|arm|brazo"), ("mano", "hand|mano"), ("muslo", "thigh|upleg|muslo"),
                 ("pierna", "calf|shin|leg|pierna"), ("punta", "ball|toebase|toe|toes|punta|dedos_?pie|dedos"), ("pie", "foot|pie")):
        p.append((r, e))
    return p, dedo


def reconocer(rig):
    """Busca qué hueso es cada parte por su nombre (personajes del Modo Actor, el Damián de tu Samsung,
    Mixamo y parecidos). Devuelve {parte: nombre del hueso}."""
    pats, dedo = _patrones()
    out, columna = {}, []
    for b in rig.data.bones:
        n = b.name.lower().replace("mixamorig:", "").replace("mixamorig", "").replace("def-", "")
        lado = ""
        m = re.search(r"[._\- ]([lr])$", n)
        if m:
            lado, n = m.group(1), n[:m.start()]
        elif n.startswith("left"):
            lado, n = "l", n[4:]
        elif n.startswith("right"):
            lado, n = "r", n[5:]
        if lado and n.startswith("hand") and len(n) > 5:
            n = n[4:]  # Mixamo: LeftHandThumb1
        hecho = False
        for d, e in dedo.items():
            m = re.fullmatch(rf"(?:{e})_?0?([1-3])", n)
            if m and lado:
                out.setdefault(f"{d}{m.group(1)}_{lado}", b.name)
                hecho = True
        if hecho:
            continue
        if not lado and re.fullmatch(r"spine(_?\d+|\.\d+)?|lumbar|torax|pecho|columna\d?|chest", n):
            columna.append(b)
            continue
        for r, e in pats:
            if re.fullmatch(rf"(?:{e})", n) and (r in ("pelvis", "cuello", "cabeza")) != bool(lado):
                out.setdefault(f"{r}_{lado}" if lado else r, b.name)
                break
    columna.sort(key=lambda b: b.head_local.z)
    if columna:
        out["columna"] = [b.name for b in columna]
    return out


OBLIGATORIAS = ["pelvis", "cabeza"] + [f"{p}_{s}" for s in "lr" for p in ("brazo", "ante", "mano", "muslo", "pierna", "pie")]


def sirve(rig):
    m = reconocer(rig)
    return all(k in m for k in OBLIGATORIAS)


class Esqueleto:
    """Las medidas del esqueleto en reposo y cómo escribirle una pose."""

    def __init__(self, rig):
        self.rig, self.nombre = rig, rig.name
        self.m = reconocer(rig)
        faltan = [k for k in OBLIGATORIAS if k not in self.m]
        if faltan:
            raise ValueError("A «%s» le faltan huesos: %s" % (rig.name, ", ".join(faltan)))
        B = rig.data.bones
        self.huesos = [b.name for b in B]
        self.indice = {n: i for i, n in enumerate(self.huesos)}
        self.padre = [self.indice[b.parent.name] if b.parent else -1 for b in B]
        self.reposo = [b.matrix_local.to_3x3().normalized() for b in B]
        self.cabeza_h = [b.head_local.copy() for b in B]
        self.cola = [b.tail_local.copy() for b in B]
        self.orden = sorted(range(len(B)), key=lambda i: len(B[i].parent_recursive))
        # De hueso en reposo (respecto a su padre), para no calcularlo en cada cuadro.
        self.local = [(self.reposo[p].transposed() @ self.reposo[i]) if p >= 0 else self.reposo[i] for i, p in enumerate(self.padre)]
        self.local_inv = [q.transposed() for q in self.local]
        c = self.cab
        r = self.r = {}
        for s in "lr":
            r["brazo_" + s] = nor(c("ante_" + s) - c("brazo_" + s))
            r["ante_" + s] = nor(c("mano_" + s) - c("ante_" + s))
            r["codo_" + s] = nor(r["brazo_" + s].cross(FRENTE), X)
            r["muslo_" + s] = nor(c("pierna_" + s) - c("muslo_" + s))
            r["pierna_" + s] = nor(c("pie_" + s) - c("pierna_" + s))
            pie = self.m.get("punta_" + s)
            r["pie_" + s] = nor((c("punta_" + s) if pie else self.col("pie_" + s)) - c("pie_" + s), FRENTE)
            tiene = "indice1_" + s in self.m and "menique1_" + s in self.m
            if tiene:
                i, me = c("indice1_" + s), c("menique1_" + s)
                medio = c("medio1_" + s) if "medio1_" + s in self.m else (i + me) / 2
                r["mano_" + s], r["palma_" + s] = nor(medio - c("mano_" + s)), nor(i - me)
            else:
                r["mano_" + s], r["palma_" + s] = nor(self.col("mano_" + s) - c("mano_" + s)), FRENTE
            self.r["largo_muslo_" + s] = (c("pierna_" + s) - c("muslo_" + s)).length
            self.r["largo_pierna_" + s] = (c("pie_" + s) - c("pierna_" + s)).length
            for d, _ in DEDOS:
                for k in (1, 2, 3):
                    p = f"{d}{k}_{s}"
                    if p in self.m:
                        sig = f"{d}{k + 1}_{s}"
                        r[p] = nor((c(sig) if sig in self.m else self.col(p)) - c(p))
        self.alto_tobillo = min(c("pie_l").z, c("pie_r").z)
        self.alto_cadera = c("pelvis").z
        self.alto = max(v.z for v in self.cola)
        self.mitad_hombros = (c("brazo_l") + c("brazo_r")) / 2
        self.mitad_caderas = (c("muslo_l") + c("muslo_r")) / 2
        self.mallas = [o for o in rig.children_recursive if o.type == "MESH" and o.data.shape_keys]
        self.claves = []
        for o in self.mallas:
            kb = o.data.shape_keys.key_blocks
            idx = np.full(len(kb), -1)
            for j, k in enumerate(kb):
                n = k.name.replace("!ex-", "")
                if n in N_GESTOS:
                    idx[j] = N_GESTOS[n]
            if (idx >= 0).any():
                self.claves.append((o.data.shape_keys, idx))

    def cab(self, parte):
        return self.cabeza_h[self.indice[self.m[parte]]]

    def col(self, parte):
        return self.cola[self.indice[self.m[parte]]]

    def vivo(self):
        try:
            return self.rig.name == self.nombre or bool(self.rig.data)
        except ReferenceError:
            return False

    # .................................................. calcular dónde queda cada hueso
    def armar(self, D, base):
        """D: {parte: giro}. Devuelve (giros globales, posiciones) con la cadera en «base»."""
        por_hueso = {self.m[k]: v for k, v in D.items() if k in self.m}
        G, P = [None] * len(self.huesos), [None] * len(self.huesos)
        ip = self.indice[self.m["pelvis"]]
        for i in self.orden:
            p = self.padre[i]
            d = por_hueso.get(self.huesos[i])
            if d is not None:
                G[i] = d @ self.reposo[i]
            elif p >= 0:
                G[i] = G[p] @ self.local[i]
            else:
                G[i] = self.reposo[i].copy()
            if i == ip:
                P[i] = base.copy()
            elif p >= 0:
                P[i] = P[p] + G[p] @ (self.reposo[p].transposed() @ (self.cabeza_h[i] - self.cabeza_h[p]))
            else:
                P[i] = self.cabeza_h[i].copy()
        return G, P

    def locales(self, G, P):
        """De giros globales a lo que guarda Blender: cuaternión y lugar de cada hueso."""
        n = len(self.huesos)
        q = np.empty(n * 4, np.float32)
        loc = np.zeros(n * 3, np.float32)
        for i in range(n):
            p = self.padre[i]
            g = G[p] @ self.local[i] if p >= 0 else self.reposo[i]
            q[i * 4:i * 4 + 4] = (g.transposed() @ G[i]).to_quaternion()
        ip = self.indice[self.m["pelvis"]]
        p = self.padre[ip]
        if p >= 0:
            espera = P[p] + G[p] @ (self.reposo[p].transposed() @ (self.cabeza_h[ip] - self.cabeza_h[p]))
            g = G[p] @ self.local[ip]
        else:
            espera, g = self.cabeza_h[ip], self.reposo[ip]
        loc[ip * 3:ip * 3 + 3] = g.transposed() @ (P[ip] - espera)
        return q, loc

    def escribir(self, q, loc):
        """Pasa la pose a Blender, toda de una vez."""
        pb = self.rig.pose.bones
        if any(b.rotation_mode != "QUATERNION" for b in pb):
            for b in pb:
                b.rotation_mode = "QUATERNION"
        pb.foreach_set("rotation_quaternion", q)
        pb.foreach_set("location", loc)
        self.rig.update_tag(refresh={"OBJECT", "DATA"})

    def poner_gestos(self, cara):
        for sk, idx in self.claves:
            v = np.empty(len(idx), np.float32)
            sk.key_blocks.foreach_get("value", v)
            si = idx >= 0
            v[si] = cara[idx[si]]
            sk.key_blocks.foreach_set("value", v)
            sk.update_tag()


# ------------------------------------------------------------------ lectura
class Lectura:
    """Lo que vio la cámara en un instante. Cualquier parte puede faltar (None)."""
    __slots__ = ("t", "ancho", "alto", "foco", "cuerpo", "cuerpo2d", "manos", "cara", "cabeza", "gravedad")

    def __init__(self, t=0.0, ancho=1, alto=1, foco=None, cuerpo=None, cuerpo2d=None, manos=None, cara=None,
                 cabeza=None, gravedad=None):
        self.t, self.ancho, self.alto = t, ancho, alto
        self.foco = foco or .722 * max(ancho, alto)
        self.cuerpo, self.cuerpo2d = cuerpo, cuerpo2d  # (33,4) metros y visibilidad; (33,2) píxeles
        self.manos = manos or {}                       # {"l"/"r": (21,3)}
        self.cara, self.cabeza = cara, cabeza          # (52,) 0..1; giro 3x3 respecto a la cámara
        self.gravedad = gravedad                       # hacia dónde cae, en ejes de la imagen (x der, y abajo, z adelante)


class Actor:
    """Sigue a la persona cuadro a cuadro y le pasa la pose a un esqueleto."""
    MANO_MAX = 80        # cuánto dobla una muñeca, en grados
    TORSION_MAX = 1.85   # cuánto gira un antebrazo desde el pulgar adelante, en radianes

    def __init__(self, esq=None, filtrar=True):
        self.esq = esq
        self.filtrar = filtrar
        self.espejo = True
        self.usar_cuerpo = self.usar_manos = self.usar_cara = True
        self.caminar = True
        self.fuerza_gestos = 1.0
        self.reiniciar()

    def reiniciar(self):
        self.s_cuerpo = Suave(1.5, 1.0)
        self.s_manos = {"l": Suave(1.8, 1.2), "r": Suave(1.8, 1.2)}
        self.s_cara = Suave(6.0, 1.5)
        self.s_cabeza = Suave(2.2, 1.2)
        self.s_lugar = Suave(1.0, .8)
        for f in (self.s_cuerpo, self.s_manos["l"], self.s_manos["r"], self.s_cara, self.s_cabeza, self.s_lugar):
            f.apagado = not self.filtrar
        self.eje_codo, self.eje_rodilla, self.vieja_mano, self.t_mano = {}, {}, {}, {}
        self.duda = {}
        self.apoyo = {"l": True, "r": True}
        self.neutro_cara = None
        self.inclina = {"torso": 0.0, "piernas": 0.0, "cabeza": 0.0}
        self.lugar0 = self.ancla = None
        self.t_ancla, self.yendo = 0.0, False
        self.D = {}
        self.cara = np.zeros(len(GESTOS), np.float32)
        self.muestras = None
        self.estado = {"cuerpo": False, "piernas": False, "manos": 0, "cara": False}
        self.se_ve = "cuerpo"

    def reiniciar_suavizado(self):
        """Empieza de nuevo sin perder la calibración (al cambiar de personaje o de cámara)."""
        i, n, l0 = self.inclina, self.neutro_cara, self.lugar0
        self.reiniciar()
        self.inclina, self.neutro_cara, self.lugar0 = i, n, l0

    def copiar_de(self, otro):
        """Los mismos ajustes y la misma calibración que otro actor."""
        for k in ("espejo", "usar_cuerpo", "usar_manos", "usar_cara", "caminar", "fuerza_gestos"):
            setattr(self, k, getattr(otro, k))
        self.inclina = dict(otro.inclina)
        self.neutro_cara = None if otro.neutro_cara is None else otro.neutro_cara.copy()
        self.lugar0 = None if otro.lugar0 is None else otro.lugar0.copy()
        self.ancla = None if otro.ancla is None else otro.ancla.copy()

    # .................................................. calibrar
    def calibrar(self, segundos=1.5):
        """Quédate derecho, mirando a la cámara y con la cara tranquila: eso será «lo normal»."""
        self.muestras = {"hasta": None, "seg": segundos, "torso": [], "piernas": [], "cabeza": [], "cara": [], "lugar": [], "vio": []}
        self.inclina = {"torso": 0.0, "piernas": 0.0, "cabeza": 0.0}
        self.neutro_cara = None

    def _cerrar_calibracion(self):
        m, self.muestras = self.muestras, None
        lim = lambda v, g: float(np.clip(np.median(v), -math.radians(g), math.radians(g))) if len(v) else 0.0
        self.inclina = {"torso": lim(m["torso"], 25), "piernas": lim(m["piernas"], 25), "cabeza": lim(m["cabeza"], 35)}
        if m["cara"]:
            self.neutro_cara = np.clip(np.median(np.array(m["cara"]), 0), 0, .6)
        if m["lugar"]:
            self.lugar0, self.ancla = np.median(np.array(m["lugar"]), 0), None
        if m["vio"]:  # cuánto se te ve desde donde estás: cuerpo entero, medio cuerpo o solo la cara
            c, q = np.mean(np.array(m["vio"], float), 0)
            self.se_ve = "cuerpo" if q > .5 else "medio" if c > .5 else "cara"

    # .................................................. paso principal
    def leer(self, l):
        """Devuelve {parte: giro} con lo que se vio (y lo de antes para lo que no se ve)."""
        D = dict(self.D)
        est = self.estado = {"cuerpo": False, "piernas": False, "manos": 0, "cara": False}
        m = self.muestras
        if m is not None and m["hasta"] is None:
            m["hasta"] = l.t + m["seg"]
        W = None
        if l.cuerpo is not None and self.usar_cuerpo:
            W = self._cuerpo(l, D, est)
        self._cabeza(l, D, W, est)
        if l.cara is not None and self.usar_cara:
            c = np.asarray(l.cara, np.float32)
            if m is not None:
                m["cara"].append(c.copy())
            if self.neutro_cara is not None:
                c = np.clip((c - self.neutro_cara) / (1 - self.neutro_cara), 0, 1)
            if self.espejo:
                c = c[ESPEJO_GESTOS]
            self.cara = np.clip(self.s_cara(c * self.fuerza_gestos, l.t), 0, 1)
            est["cara"] = True
        if m is not None and (est["cuerpo"] or est["cara"]):
            m["vio"].append((est["cuerpo"], est["piernas"]))
        if m is not None and l.t >= m["hasta"]:
            self._cerrar_calibracion()
        self.D = D
        return D

    # .................................................. ejes
    def _rayo(self, l, px, py):
        """La cámara ve de lado lo que no está en el centro de la foto: se corrige ese ángulo."""
        v = Vector(((px - l.ancho / 2) / l.foco, 1, -(py - l.alto / 2) / l.foco))
        return Y.rotation_difference(v).to_matrix()

    def _nivel(self, l):
        """Endereza según la inclinación del teléfono."""
        if l.gravedad is None:
            return ID3
        g = Vector((l.gravedad[0], l.gravedad[2], -l.gravedad[1]))
        return ID3 if g.length < .5 else g.rotation_difference(-Z).to_matrix()

    def _girar(self, P, R):
        """Aplica un giro a una lista de puntos (n,3) de la cámara y la pasa a ejes de Blender."""
        B = np.stack((P[:, 0], P[:, 2], -P[:, 1]), 1)
        return B @ np.array(R).T

    def _cuerpo(self, l, D, est):
        vis = l.cuerpo[:, 3]
        q2 = l.cuerpo2d
        c = q2[[11, 12, 23, 24]].mean(0)
        N = self._nivel(l)
        P = self._girar(l.cuerpo[:, :3], N @ self._rayo(l, c[0], c[1]))
        if self.espejo:
            P = P[ESPEJO_CUERPO] * np.array([-1.0, 1, 1])
            vis = vis[ESPEJO_CUERPO]
        P = self.s_cuerpo(P, l.t)
        ve = lambda *i: float(vis[list(i)].min()) > .5
        if not ve(11, 12):
            return None
        if l.gravedad is None and ve(27, 28, 29, 30, 31, 32):
            P = P @ np.array(self._piso_de_los_pies(P)).T
        est["cuerpo"] = True
        piernas = ve(23, 24) and (float(vis[[25, 27]].min()) > .45 or float(vis[[26, 28]].min()) > .45)
        est["piernas"] = piernas
        W = [Vector(p) for p in P]
        caderas_ok = float(vis[[23, 24]].min()) > .35
        sube = nor((W[11] + W[12]) / 2 - (W[23] + W[24]) / 2) if caderas_ok else Z.copy()
        hombros, caderas = W[11] - W[12], W[23] - W[24]
        # Inclinación de adelante hacia atrás: es lo que peor mide una sola cámara.
        de_frente = abs(nor(Vector((hombros.x, hombros.y, 0)), X).x)
        pit = lambda v: math.atan2(v.y, v.z)
        m = self.muestras
        if m is not None and caderas_ok:
            m["torso"].append(pit(sube))
        R_t = Matrix.Rotation(self.inclina["torso"] * de_frente, 3, "X") if self.inclina["torso"] else ID3
        sube = R_t @ sube
        pecho_eje = R_t @ hombros
        # Cadera: sigue al torso y un poco a los muslos, para que la espalda se doble como la de una persona.
        piso = None
        if piernas:
            R_p = Matrix.Rotation(self.inclina["piernas"] * de_frente, 3, "X") if self.inclina["piernas"] else ID3
            muslos = nor((W[23] - W[25]) + (W[24] - W[26]))
            if m is not None:
                m["piernas"].append(pit(nor((W[23] - W[27]) + (W[24] - W[28]))))
            muslos = R_p @ muslos
            k = max(0.0, sube.dot(muslos)) * .4
            sube_cad = nor(sube * (1 - k) + muslos * k)
        else:
            sube_cad = nor(sube * .75 + Z * .25) if caderas_ok else sube
        sube_pecho = nor(sube * 2 - sube_cad)
        pel = giro_entre(Z, X, sube_cad, caderas if caderas_ok else pecho_eje)
        pec = giro_entre(Z, X, sube_pecho, pecho_eje)
        D["pelvis"], D["pecho"] = pel, pec
        for s, i in LADOS.items():
            D["clav_" + s] = pec.copy()
            if ve(i["ho"], i["co"]):
                self._brazo(l, W, vis, D, s, i, pec, R_t, N, est)
            if piernas and float(vis[[i["ca"], i["ro"]]].min()) > .4:
                self._pierna(W, vis, D, s, i, pel, R_p)
        if not piernas:
            for s in "lr":  # medio cuerpo: de pie, siguiendo a la cadera solo en el giro
                q = pel.to_euler("ZYX")
                R = Matrix.Rotation(q.z, 3, "Z")
                for p in ("muslo_", "pierna_", "pie_"):
                    D[p + s] = R.copy()
        if l.cuerpo2d is not None:
            self._lugar(l, P, vis, N, m)
        return W

    @staticmethod
    def _piso_de_los_pies(P):
        """El giro chico (hasta 18 grados) que mejor deja talones y puntas a la misma altura."""
        F = P[[29, 30, 31, 32]]
        c = F.mean(0)
        if abs(P[[23, 24], 2].mean() - c[2]) < .45 or abs(F[[0, 2], 2].mean() - F[[1, 3], 2].mean()) > .2:
            return ID3  # sentado en el piso, echado o con un pie en el aire: no se toca
        A, h = F[:, :2] - c[:2], F[:, 2] - c[2]
        # h + a*x + b*y = 0, frenado para no exagerar cuando los pies están juntos
        k = np.linalg.solve(A.T @ A + np.eye(2) * .035, -A.T @ h)
        n = Vector((-k[0], -k[1], 1)).normalized()
        return limitar_giro(Z.rotation_difference(n).to_matrix(), 18)

    def _hombro(self, s, ut, pec):
        """Al levantar el brazo, el hombro sube con él."""
        sube = math.asin(max(-1, min(1, (pec.transposed() @ ut).z)))
        k = max(0.0, min(1.0, (sube + math.radians(5)) / math.radians(85)))
        return pec @ Matrix.Rotation(math.radians(24) * k * (-1 if s == "l" else 1), 3, "Y")

    def _brazo(self, l, W, vis, D, s, i, pec, R_t, N, est):
        r = self.esq.r
        ur, fr, ejr = r["brazo_" + s], r["ante_" + s], r["codo_" + s]
        ut = nor(R_t @ (W[i["co"]] - W[i["ho"]]))
        mano_ok = float(vis[i["mu"]]) > .4
        ft = nor(R_t @ (W[i["mu"]] - W[i["co"]])) if mano_ok else (D["ante_" + s] @ fr if "ante_" + s in D else ut)
        c = ut.cross(ft)
        dobla = c.length
        ej0 = self.eje_codo.get(s) or (pec @ ejr)
        ej0 = nor(ej0 * .85 + (pec @ ejr) * .15)
        ej0 = nor(ej0 - ut * ej0.dot(ut), ut.orthogonal())
        k = min(1.0, max(0.0, (dobla - .12) / .3))
        ej = nor(ej0 * (1 - k) + (c / dobla if dobla > 1e-4 else ej0) * k, ej0)
        self.eje_codo[s] = ej
        D["brazo_" + s] = giro_entre(ur, ejr, ut, ej)
        D["clav_" + s] = self._hombro(s, ut, pec)
        base = giro_entre(fr, ejr, ft, ej)
        ve = l.manos.get(("r" if s == "l" else "l") if self.espejo else s) if self.usar_manos else None
        mano = dedos = None
        if ve is not None:
            px, py = l.cuerpo2d[ESPEJO_CUERPO[i["mu"]] if self.espejo else i["mu"]]
            H = self._girar(np.asarray(ve, float), N @ self._rayo(l, px, py))
            if self.espejo:
                H = H * np.array([-1.0, 1, 1])
            H = H - H[0]
            H = self.s_manos[s](H, l.t)
            L = [R_t @ Vector(p) for p in H]
            cand = giro_entre(r["mano_" + s], r["palma_" + s], L[9] - L[0], L[5] - L[17])
            # Una muñeca no se dobla más de unos 80 grados: si sale más, la mano se leyó mal.
            dif = (L[9] - L[0]).angle(ft, 0)
            if dif < math.radians(self.MANO_MAX + 15):
                mano, dedos = cand, L
                est["manos"] += 1
                self.t_mano[s] = l.t
        if mano is None:
            viejo = self.vieja_mano.get(s)
            if viejo is not None and l.t - self.t_mano.get(s, -9) < .5:
                mano = base @ viejo[0]
            elif mano_ok and float(vis[[i["ix"], i["me"]]].min()) > .5:
                a = R_t @ ((W[i["ix"]] + W[i["me"]]) / 2 - W[i["mu"]])
                b = R_t @ (W[i["ix"]] - W[i["me"]])
                mano = giro_entre(r["mano_" + s], r["palma_" + s], a, b)
            else:
                mano = base.copy()
        rel = limitar_giro(base.transposed() @ mano, 150)
        if dedos is not None:
            rel, dedos = self._mano_creible(s, rel, dedos, l.t)
            mano = base @ rel
        eje = fr
        tw = torsion(rel, eje)
        tw = max(-self.TORSION_MAX, min(self.TORSION_MAX, tw))
        # La muñeca no gira sola: giran los huesos del antebrazo. Se reparte.
        D["ante_" + s] = base @ Quaternion(eje, tw * .6).to_matrix()
        sin_giro = Quaternion(eje, -tw).to_matrix() @ rel
        doblez = limitar_giro(sin_giro, self.MANO_MAX)
        mano = base @ Quaternion(eje, tw).to_matrix() @ doblez
        D["mano_" + s] = mano
        if dedos is not None:
            self._dedos(D, s, mano, dedos)
        elif l.t - self.t_mano.get(s, -9) > .5 or f"indice1_{s}" not in D:
            self._dedos_quietos(D, s, mano)
        else:
            ant = getattr(self, "_mano_ant", {}).get(s)
            if ant is not None:
                giro = mano @ ant.transposed()
                for d, _ in DEDOS:
                    for k in (1, 2, 3):
                        p = f"{d}{k}_{s}"
                        if p in D:
                            D[p] = giro @ D[p]
        if not hasattr(self, "_mano_ant"):
            self._mano_ant = {}
        self._mano_ant[s] = mano.copy()

    def _mano_creible(self, s, rel, dedos, t):
        """De lejos, a veces la mano se lee al revés por un instante. Un salto grande tiene que repetirse
        en varias lecturas para que se crea; mientras tanto se queda como estaba."""
        ant = self.vieja_mano.get(s)
        if ant is None or not self.filtrar or t - ant[1] > .7:
            self.duda.pop(s, None)
            self.vieja_mano[s] = (rel, t)
            return rel, dedos
        dif = lambda a, b: (a.transposed() @ b).to_quaternion().angle
        dif = (lambda f: lambda a, b: min(f(a, b), 2 * math.pi - f(a, b)))(dif)
        if dif(ant[0], rel) < math.radians(50):
            self.duda.pop(s, None)
            self.vieja_mano[s] = (rel, t)
            return rel, dedos
        d = self.duda.get(s)
        n, t0 = (d[1] + 1, d[2]) if d is not None and dif(d[0], rel) < math.radians(45) and t - d[3] < .3 else (1, t)
        if n >= 3 and t - t0 > .09:
            self.duda.pop(s, None)
            self.vieja_mano[s] = (rel, t)
            return rel, dedos
        self.duda[s] = (rel, n, t0, t)
        return ant[0], None

    def _dedos(self, D, s, mano, L):
        r = self.esq.r
        lateral = nor(mano @ r["palma_" + s])       # del meñique al índice
        largo = nor(mano @ r["mano_" + s])
        for d, i in DEDOS:
            pa, antes = mano, None
            for k in (1, 2, 3):
                p = f"{d}{k}_{s}"
                if p not in r:
                    break
                tv = nor(L[i + k] - L[i + k - 1], largo)
                if d != "pulgar":
                    # Los dedos se cierran en su plano; solo el primer hueso se abre un poco hacia los lados.
                    lado = tv.dot(lateral)
                    tope = .34 if k == 1 else .12
                    lado = max(-tope, min(tope, lado * (1 if k == 1 else .4)))
                    tv = nor(tv - lateral * tv.dot(lateral), largo)
                    tv = nor(tv + lateral * lado)
                pa = (pa @ r[p]).rotation_difference(tv).to_matrix() @ pa
                D[p] = pa
                antes = tv

    def _dedos_quietos(self, D, s, mano):
        """Mano relajada cuando no se ve: dedos un poco cerrados."""
        r = self.esq.r
        lat = nor(mano @ r["palma_" + s])
        sig = -1 if s == "l" else 1
        # Hacia la palma: se decide con el pulgar, que siempre queda de ese lado.
        for d, _ in DEDOS:
            pa = mano
            for k in (1, 2, 3):
                p = f"{d}{k}_{s}"
                if p not in r:
                    break
                g = 0 if d == "pulgar" else (14, 20, 14)[k - 1] + (0, 0, 2, 4, 6)[[x[0] for x in DEDOS].index(d)]
                pa = Quaternion(lat, math.radians(g) * sig).to_matrix() @ pa
                D[p] = pa

    def _pierna(self, W, vis, D, s, i, pel, R_p):
        r = self.esq.r
        ut = nor(R_p @ (W[i["ro"]] - W[i["ca"]]))
        ft = nor(R_p @ (W[i["to"]] - W[i["ro"]])) if float(vis[i["to"]]) > .35 else ut
        pie = nor(R_p @ (W[i["pi"]] - W[i["ta"]]), pel @ FRENTE)
        lado = pel @ X
        lat_pie = (-ut).cross(pie)
        f = nor(lat_pie * .7 + lado * .5, lado) if lat_pie.length > .25 and lat_pie.dot(lado) > -.2 else lado
        ej0 = self.eje_rodilla.get(s) or f
        ej0 = nor(ej0 * .8 + f * .2, f)
        c = ut.cross(ft)
        k = min(1.0, max(0.0, (c.length - .14) / .3))
        if c.dot(f) < -.05:  # la rodilla no dobla para adelante
            k *= .15
        ej = nor(ej0 * (1 - k) + (c / c.length if c.length > 1e-4 else ej0) * k, ej0)
        self.eje_rodilla[s] = ej
        D["muslo_" + s] = giro_entre(r["muslo_" + s], X, ut, nor(ej - ut * ej.dot(ut), lado))
        D["pierna_" + s] = giro_entre(r["pierna_" + s], X, ft, nor(ej - ft * ej.dot(ft), lado))
        if float(vis[[i["pi"], i["to"]]].min()) > .4:
            dpie = nor(R_p @ (W[i["pi"]] - W[i["to"]]), pel @ FRENTE)
        else:
            dpie = D["pierna_" + s] @ r["pie_" + s]
        lat = nor(ej * .5 + lado * .5, lado)
        D["pie_" + s] = giro_entre(r["pie_" + s], X, dpie, nor(lat - dpie * lat.dot(dpie), lado))

    # .................................................. cabeza
    def _cabeza(self, l, D, W, est):
        R = None
        if l.cabeza is not None and self.usar_cara:
            C = Matrix(((1, 0, 0), (0, 0, -1), (0, 1, 0)))
            R = C @ Matrix(l.cabeza).normalized() @ C.transposed()
            R = self._nivel(l) @ R
            if self.espejo:
                S = Matrix(((-1, 0, 0), (0, 1, 0), (0, 0, 1)))
                R = S @ R @ S
            fuente = "cara"
        elif W is not None:
            orejas = W[7] - W[8]
            nariz = W[0] - (W[7] + W[8]) / 2
            boca_ojos = (W[2] + W[5]) / 2 - (W[9] + W[10]) / 2
            fr = nor(nariz + nor(boca_ojos) * .28 * nariz.length, FRENTE)  # la nariz queda más abajo que las orejas
            fr2 = nor(boca_ojos.cross(orejas), fr)
            if fr2.dot(fr) < 0:
                fr2 = fr
            R = giro_entre(X, FRENTE, orejas, nor(fr + fr2, fr))
            fuente = "cuerpo"
        if R is None:
            if "pecho" in D and "cabeza" not in D:
                D["cabeza"] = D["pecho"].copy()
            return
        m = self.muestras
        if m is not None:
            v = R @ FRENTE
            m["cabeza"].append(math.atan2(v.z, -v.y))
        if self.inclina["cabeza"]:
            R = Matrix.Rotation(self.inclina["cabeza"], 3, "X") @ R
        q = R.to_quaternion()
        ant = self.s_cabeza.x
        if ant is not None and np.dot(ant, np.array(q)) < 0:
            q.negate()
        q = Quaternion(self.s_cabeza(np.array(q), l.t)).normalized()
        R = q.to_matrix()
        pec = D.get("pecho")
        if pec is None or not est["cuerpo"]:
            # Solo se ve la cara: el torso acompaña un poco.
            pec = mezclar(ID3, R, .18)
            D["pecho"], D["pelvis"] = pec, ID3.copy()
            for s in "lr":
                D["clav_" + s] = pec.copy()
        rel = limitar_giro(pec.transposed() @ R, 78 if fuente == "cara" else 62)
        D["cabeza"] = pec @ rel
        D["cuello"] = mezclar(pec, D["cabeza"], .45)

    # .................................................. moverse por el cuarto
    def _lugar(self, l, P, vis, N, m):
        """Dónde está parada la persona, en metros, mirando cuánto mide en la foto."""
        i = [k for k in (11, 12, 23, 24, 25, 26, 27, 28) if vis[k] > .6]
        if len(i) < 4:
            return
        orig = [ESPEJO_CUERPO[k] if self.espejo else k for k in i]
        Pc = P[i] * (np.array([-1.0, 1, 1]) if self.espejo else 1.0)
        Pc = Pc @ np.array(N)  # de vuelta a ejes de la cámara (N es un giro: su inversa es la traspuesta)
        u = (l.cuerpo2d[orig, 0] - l.ancho / 2) / l.foco
        v = -(l.cuerpo2d[orig, 1] - l.alto / 2) / l.foco
        n = len(i)
        A, b = np.zeros((2 * n, 3)), np.zeros(2 * n)
        A[:n, 0], A[:n, 1], b[:n] = 1, -u, u * Pc[:, 1] - Pc[:, 0]
        A[n:, 2], A[n:, 1], b[n:] = 1, -v, v * Pc[:, 1] - Pc[:, 2]
        T = np.linalg.lstsq(A, b, rcond=None)[0]
        T = np.array(N) @ T
        if self.espejo:
            T = T * np.array([-1.0, 1, 1])
        if not (.3 < T[1] < 12):
            return
        T = self.s_lugar(T, l.t)
        if m is not None:
            m["lugar"].append(T.copy())
        if self.lugar0 is None:
            self.lugar0 = T.copy()
        self.lugar = T - self.lugar0
        self._anclar(self.lugar, l.t)

    def _anclar(self, L, t):
        """Parado en tu sitio los pies no patinan: el personaje se corre solo si de verdad caminas."""
        dt, self.t_ancla = min(.2, max(0.0, t - self.t_ancla)), t
        if self.ancla is None:
            self.ancla, self.yendo = L.copy(), False
            return
        d = L - self.ancla
        if abs(d[0]) > .05 or abs(d[1]) > .18:  # de lado se mide muy bien; hacia la cámara, menos
            self.yendo = True
        elif abs(d[0]) < .015 and abs(d[1]) < .05:
            self.yendo = False
        if self.yendo:
            self.ancla = self.ancla + d * np.array([1 - math.exp(-dt / .07), 1 - math.exp(-dt / .16), 0])

    # .................................................. al esqueleto
    def poner(self, esq, escribir=True):
        """La última lectura en este esqueleto, con los pies en el piso. Devuelve (giros, lugares)."""
        if not self.D:
            return None
        D = dict(self.D)
        col = esq.m.get("columna", [])
        pel, pec = D.get("pelvis", ID3), D.get("pecho", ID3)
        extra = {}
        for j, n in enumerate(col):
            extra[n] = mezclar(pel, pec, (j + 1) / len(col))
        for s in "lr":
            if "punta_" + s in esq.m and "pie_" + s in D:
                D["punta_" + s] = D["pie_" + s]
        D.pop("pecho", None)
        base = esq.cab("pelvis").copy()
        k_m = esq.alto / 1.70
        if self.caminar and self.ancla is not None:
            base.x += float(self.ancla[0]) * k_m
            base.y += float(self.ancla[1]) * k_m
        m0 = dict(esq.m)
        try:
            for n, g in extra.items():
                esq.m["_" + n], D["_" + n] = n, g
            G, P = esq.armar(D, base)
            D, G, P = self._pies(esq, D, base, G, P)
        finally:
            esq.m = m0
        q, loc = esq.locales(G, P)
        if escribir:
            esq.escribir(q, loc)
        return q, loc

    def _planta(self, esq, G, P, s):
        """Lo más bajo del pie: talón y punta."""
        ip = esq.indice[esq.m["pie_" + s]]
        R = G[ip] @ esq.reposo[ip].transposed()
        t0 = esq.cabeza_h[ip]
        talon = P[ip] + R @ Vector((0, .045, -t0.z))
        if "punta_" + s in esq.m:
            j = esq.indice[esq.m["punta_" + s]]
            punta = P[ip] + R @ (Vector((esq.cabeza_h[j].x, esq.cabeza_h[j].y, 0)) - t0)
            Rp = G[j] @ esq.reposo[j].transposed()
            dedos = P[j] + Rp @ Vector((0, -.075 * esq.alto / 1.7, -esq.cabeza_h[j].z))
            if dedos.z < punta.z:
                punta = Vector((punta.x, punta.y, dedos.z))
        else:
            punta = P[ip] + R @ (Vector((t0.x, t0.y - .13, 0)) - t0)
        return talon, punta

    def _pies(self, esq, D, base, G, P):
        r = esq.r
        # 1. Un pie apoyado y casi plano se pone plano.
        plantas = {s: self._planta(esq, G, P, s) for s in "lr"}
        bajo = min(min(a.z, b.z) for a, b in plantas.values())
        cambio = False
        for s, (ta, pu) in plantas.items():
            alto = min(ta.z, pu.z) - bajo
            self.apoyo[s] = alto < (.11 if self.apoyo[s] else .06)
            if self.apoyo[s]:
                R = D.get("pie_" + s, ID3)
                f = R @ FRENTE
                pend = abs(math.asin(max(-1, min(1, f.z))))
                f.z = 0
                if f.length > .3:
                    plano = giro_entre(FRENTE, Z, f, Z)
                    k = 1.0 if pend < math.radians(28) else max(0.0, 1 - (pend - math.radians(28)) / math.radians(22))
                    if (R @ Z).z > .4 and k > 0:
                        D["pie_" + s] = mezclar(R, plano, k)
                        cambio = True
                    if "punta_" + s in D:
                        # Talón arriba: los dedos quedan planos. Punta arriba: siguen al pie.
                        D["punta_" + s] = plano if (D["pie_" + s] @ FRENTE).z < -.05 else D["pie_" + s].copy()
                        cambio = True
        if cambio:
            G, P = esq.armar(D, base)
            plantas = {s: self._planta(esq, G, P, s) for s in "lr"}
        # 2. Los dos pies apoyados quedan a la misma altura: se dobla la pierna lo justo.
        bajos = {s: min(a.z, b.z) for s, (a, b) in plantas.items()}
        if self.apoyo["l"] and self.apoyo["r"] and abs(bajos["l"] - bajos["r"]) > .004:
            meta = (bajos["l"] + bajos["r"]) / 2
            for s in "lr":
                self._alcanzar(esq, D, G, P, s, meta - bajos[s])
            G, P = esq.armar(D, base)
        # 3. Nada queda bajo el piso ni flotando: manda lo más bajo de todo el cuerpo.
        radios = {"cabeza": .10, "pelvis": .115 * esq.alto / 1.7}
        for s in "lr":
            radios.update({"pierna_" + s: .055, "ante_" + s: .04, "mano_" + s: .035, "brazo_" + s: .07, "muslo_" + s: .10})
        piso = min(min(a.z, b.z) for a, b in (self._planta(esq, G, P, s) for s in "lr"))
        for k, ra in radios.items():
            piso = min(piso, P[esq.indice[esq.m[k]]].z - ra)
        base = base - Z * piso
        G, P = esq.armar(D, base)
        return D, G, P

    def _alcanzar(self, esq, D, G, P, s, sube):
        """Mueve el tobillo hacia arriba o abajo sin cambiar para dónde apunta la rodilla."""
        r = esq.r
        a, b = r["largo_muslo_" + s], r["largo_pierna_" + s]
        cad, tob = P[esq.indice[esq.m["muslo_" + s]]], P[esq.indice[esq.m["pie_" + s]]]
        rod = P[esq.indice[esq.m["pierna_" + s]]]
        meta = tob + Z * sube
        v = meta - cad
        d = max(abs(a - b) + 1e-3, min(a + b - 1e-4, v.length))
        u = nor(v, -Z)
        hacia = rod - (cad + u * (rod - cad).dot(u))
        if hacia.length < 1e-3:
            hacia = (D["muslo_" + s] @ FRENTE)
            hacia = hacia - u * hacia.dot(u)
        hacia = nor(hacia, FRENTE)
        x = (a * a - b * b + d * d) / (2 * d)
        h = math.sqrt(max(0.0, a * a - x * x))
        nueva = cad + u * x + hacia * h
        meta = cad + u * d
        um, up = nor(nueva - cad), nor(meta - nueva)
        for p, n in (("muslo_" + s, um), ("pierna_" + s, up)):
            D[p] = (D[p] @ r[p]).rotation_difference(n).to_matrix() @ D[p]



# ------------------------------------------------------------------ una toma entera, sin retraso
def _pesos(ts, t, ancho):
    """Con qué peso entra cada lectura en el instante «t»: ajusta una curva suave alrededor."""
    d = ts - t
    k = np.exp(-.5 * (d / ancho) ** 2) * (np.abs(d) < ancho * 3.2)
    if (k > 1e-3).sum() < 4:
        k = np.zeros(len(ts))
        j = np.argsort(np.abs(d))[:2]
        a, b = np.abs(d[j[0]]), np.abs(d[j[-1]])
        k[j[0]] = b / (a + b) if a + b > 0 else 1
        k[j[-1]] += a / (a + b) if a + b > 0 else 0
        return k / k.sum()
    A = np.stack((np.ones_like(d), d, d * d), 1)
    M = A.T @ (A * k[:, None]) + np.diag([0, 1e-9, 1e-9])
    return np.linalg.solve(M, np.eye(3)[0]) @ (A.T * k)


def _manos_buenas(tv, X):
    """Cuáles lecturas de una mano se parecen a las de su alrededor (las demás son errores de un instante)."""
    if len(tv) < 5:
        return np.ones(len(tv), bool)
    a = X[:, 9] - X[:, 0]
    b = X[:, 5] - X[:, 17]
    a /= np.linalg.norm(a, axis=1, keepdims=True) + 1e-9
    n = np.cross(a, b)
    n /= np.linalg.norm(n, axis=1, keepdims=True) + 1e-9
    R = np.stack((a, n, np.cross(a, n)), 2)
    cos = (np.einsum("aij,bij->ab", R, R) - 1) / 2
    ang = np.degrees(np.arccos(np.clip(cos, -1, 1)))
    bien = np.ones(len(tv), bool)
    for i in range(len(tv)):
        v = np.where(np.abs(tv - tv[i]) < .4)[0]
        if len(v) >= 4:
            m = v[np.median(ang[np.ix_(v, v)], 1).argmin()]  # la más parecida a todas
            bien[i] = ang[i, m] < 55
    return bien


def _distancia(l):
    """A cuántos metros de la cámara está la persona, comparando su tamaño real con el que tiene en la imagen."""
    if l.cuerpo is None or l.cuerpo2d is None or not l.foco:
        return None
    c, p = np.asarray(l.cuerpo, float), np.asarray(l.cuerpo2d, float)
    i = [k for k in (0, 11, 12, 13, 14, 23, 24, 25, 26) if c[k, 3] > .5]
    if len(i) < 3:
        return None
    r, q = c[i, :2] - c[i, :2].mean(0), p[i] - p[i].mean(0)
    return l.foco * float(np.sqrt((r * r).sum() / max(1e-6, (q * q).sum())))


def sin_el_final(lecturas, por):
    """Quita lo que sobra al terminar: la palabra «corte», o cuando la persona camina hasta el iPhone a tocar Parar."""
    if por not in ("voz", "boton") or len(lecturas) < 8:
        return lecturas
    fin = lecturas[-1].t - (.6 if por == "voz" else .3)
    if por == "boton":
        d = [(l.t, x) for l, x in ((l, _distancia(l)) for l in lecturas) if x is not None]
        if len(d) >= 8:
            ts, ds = np.array(d).T
            lejos = np.median(ds[:max(4, int(len(ds) * .7))])
            cerca = np.median(ds[ts > ts[-1] - .35])
            if cerca < 1.15 and cerca < .62 * lejos:  # llegó hasta el teléfono: se corta donde empezó a acercarse
                antes = ts[ds >= .9 * lejos]
                if len(antes) and lecturas[-1].t - antes[-1] < 6:
                    fin = min(fin, antes[-1])
    queda = [l for l in lecturas if l.t <= fin]
    return queda if len(queda) >= 6 and queda[-1].t - queda[0].t >= 1 else lecturas


def suavizar_toma(lecturas, fps, t0=None, t1=None):
    """Las lecturas de una toma, repartidas a «fps» y suavizadas mirando también hacia adelante."""
    lecturas = [l for l in lecturas if l.t is not None]
    ts = np.array([l.t for l in lecturas])
    t0, t1 = ts[0] if t0 is None else t0, ts[-1] if t1 is None else t1
    n = max(1, int(round((t1 - t0) * fps)) + 1)
    out = []
    campos = {"cuerpo": .11, "cuerpo2d": .11, "gravedad": .3, "cara": .05, "cabeza": .1}
    datos = {}
    for c in campos:
        ok = np.array([getattr(l, c) is not None for l in lecturas])
        datos[c] = (ts[ok], np.array([np.asarray(getattr(l, c), float) for l, si in zip(lecturas, ok) if si]))
    manos = {}
    for s in "lr":
        ok = np.array([s in l.manos for l in lecturas])
        tv, X = ts[ok], np.array([np.asarray(l.manos[s], float) for l, si in zip(lecturas, ok) if si])
        if len(tv):
            b = _manos_buenas(tv, X)
            tv, X = tv[b], X[b]
        manos[s] = (tv, X)

    def sacar(tv, X, t, ancho, hueco=.22):
        if len(tv) == 0 or np.abs(tv - t).min() > hueco:
            return None
        w = _pesos(tv, t, ancho)
        return np.tensordot(w, X, 1)
    for i in range(n):
        t = t0 + i / fps
        b = lecturas[int(np.abs(ts - t).argmin())]
        v = {c: sacar(*datos[c], t, a) for c, a in campos.items()}
        if v["cuerpo"] is not None:
            v["cuerpo"][:, 3] = np.clip(v["cuerpo"][:, 3], 0, 1)
        if v["cabeza"] is not None:
            u, _, w = np.linalg.svd(v["cabeza"])
            v["cabeza"] = u @ np.diag([1, 1, np.sign(np.linalg.det(u @ w))]) @ w
        if v["cara"] is not None:
            v["cara"] = np.clip(v["cara"], 0, 1)
        h = {s: sacar(*manos[s], t, .13) for s in "lr"}
        out.append(Lectura(t, b.ancho, b.alto, b.foco, v["cuerpo"], v["cuerpo2d"], {s: m for s, m in h.items() if m is not None},
                           v["cara"], v["cabeza"], v["gravedad"]))
    return out


def resolver_toma(actor, esq, lecturas, fps):
    """Devuelve (giros [n, huesos*4], lugares [n, huesos*3], gestos [n, 52]) de una toma."""
    limpio = Actor(esq, filtrar=False)
    limpio.copiar_de(actor)
    Q, L, F = [], [], []
    for l in suavizar_toma(lecturas, fps):
        limpio.leer(l)
        r = limpio.poner(esq, escribir=False)
        if r is None:
            continue
        q = r[0].reshape(-1, 4)
        if Q:  # el mismo giro tiene dos signos: se elige el que sigue al anterior
            q = np.where((q * Q[-1]).sum(1, keepdims=True) < 0, -q, q)
        Q.append(q)
        L.append(r[1])
        F.append(limpio.cara.copy())
    if not Q:
        return None
    return np.array(Q).reshape(len(Q), -1), np.array(L), np.array(F)


def resolver_pose(actor, esq, lecturas):
    """Una pose quieta a partir de las últimas lecturas: la mediana, que ignora los saltos."""
    ls = [l for l in lecturas if l.cuerpo is not None or l.cara is not None]
    if not ls:
        return None
    u = ls[-1]
    med = lambda c: (np.median(np.array([np.asarray(getattr(l, c), float) for l in ls if getattr(l, c) is not None]), 0)
                     if any(getattr(l, c) is not None for l in ls) else None)
    R = med("cabeza")
    if R is not None:
        a, _, b = np.linalg.svd(R)
        R = a @ np.diag([1, 1, np.sign(np.linalg.det(a @ b))]) @ b
    manos = {}
    for s in "lr":
        h = [np.asarray(l.manos[s], float) for l in ls if s in l.manos]
        if len(h) * 3 >= len(ls):
            manos[s] = np.median(np.array(h), 0)
    l = Lectura(u.t, u.ancho, u.alto, u.foco, med("cuerpo"), med("cuerpo2d"), manos, med("cara"), R, med("gravedad"))
    limpio = Actor(esq, filtrar=False)
    limpio.copiar_de(actor)
    limpio.leer(l)
    r = limpio.poner(esq, escribir=False)
    return None if r is None else (r[0], r[1], limpio.cara.copy())
