# SPDX-License-Identifier: GPL-2.0-or-later
"""Los colores de un personaje creado aquí: piel, ojos, pelo, barba, maquillaje y telas. Pinta las imágenes con numpy."""
import os

import bpy
import numpy as np

from . import gente, lib, objetos

LUZ = np.array([.3, .59, .11], np.float32)
# Con qué color sale cada prenda si no se pide otro. None: la tela como viene.
DE_FABRICA = {
    "camiseta_h": "blanco", "camiseta_m": "blanco", "camiseta_ancha": "negro", "manga_larga": "gris_oscuro", "camisa_h": "celeste", "camisa_m": "blanco",
    "polo": "azul_marino", "chompa": "vino", "casaca": "oliva", "saco_h": "azul_marino", "saco_m": "negro", "top": "negro", "tirantes": "blanco", "corse": "negro",
    "halter": "negro", "pantalon_h": "gris_oscuro", "pantalon_m": "negro", "cargo": "oliva", "buzo": "gris", "leggings": "negro", "falda": "negro",
    "falda_vuelo": "rosado", "falda_larga": None, "minifalda": "negro", "vestido": "negro", "vestido_manga": "blanco", "vestido_vuelo": None, "vestido_corto": None,
    "vestido_ajustado": "rojo", "vestido_largo": "vino", "vestido_gala": "rojo", "bata": "blanco", "overol": None, "esmoquin": "negro", "zapatos_finos": None,
    "balerinas": "negro", "botas": "marron", "sandalias": "marron", "lentes": "negro", "sombrero": None, "boina": "gris_oscuro", "gorra": "negro",
}
ZONAS = {"casaca": {1: "blanco"}, "saco_h": {1: "blanco", 2: "vino"}, "saco_m": {1: "blanco", 2: "vino"}, "overol": {1: "blanco", 2: "gris_oscuro"},
         "esmoquin": {1: "blanco", 2: "negro", 3: "negro"}, "zapatos": {1: "gris_oscuro"}, "zapatillas": {1: "blanco"}, "zapatos_finos": {1: "negro"}}
CUERO = ("zapatos", "zapatos_finos", "botines_h", "botines_m", "balerinas", "botas", "sandalias")


def srgb(c):
    return np.clip(np.array(c[:3], np.float32), 0, 1) ** (1 / 2.2)


def tinte(c):
    """El color de una tela. El negro de los muebles se vería gris en la ropa."""
    c = objetos.color(c)
    return tuple(x * .4 for x in c) if max(c) < .03 else c


def leer(nombre, lado=0):
    """Una imagen de las piezas como arreglo (la fila 0 es la de abajo)."""
    img = bpy.data.images.load(os.path.join(gente.CARPETA, nombre), check_existing=False)
    try:
        w, h = img.size
        if lado and h != lado:
            img.scale(int(w * lado / h), lado)
            w, h = img.size
        a = np.empty(w * h * 4, np.float32)
        img.pixels.foreach_get(a)
    finally:
        bpy.data.images.remove(img)
    return a.reshape(h, w, 4)


def guardar(nombre, a, alfa=False):
    h, w = a.shape[:2]
    if a.shape[2] == 3:
        a = np.concatenate([a, np.ones((h, w, 1), np.float32)], -1)
    if not alfa:
        a[..., 3] = 1
    img = bpy.data.images.new(nombre, w, h, alpha=alfa)
    img.pixels.foreach_set(np.clip(a, 0, 1).astype(np.float32).ravel())
    ruta = os.path.join(bpy.app.tempdir or lib.carpeta_salida(), "tinte_%d%s" % (os.getpid(), ".png" if alfa else ".jpg"))
    img.file_format = "PNG" if alfa else "JPEG"
    img.save(filepath=ruta, quality=90)
    bpy.data.images.remove(img)
    img = bpy.data.images.load(ruta, check_existing=False)
    img.name = nombre
    img.pack()
    try:
        os.remove(ruta)
    except OSError:
        pass
    img.filepath_raw = "//" + nombre + (".png" if alfa else ".jpg")
    return img


def material(nombre, img=None, color=(.8, .8, .8), rugo=.6, alfa=False, transparente=1.0):
    m = bpy.data.materials.new(nombre)
    if m.node_tree is None:
        m.use_nodes = True
    t = m.node_tree
    p = next(n for n in t.nodes if n.type == "BSDF_PRINCIPLED")
    p.inputs["Roughness"].default_value = rugo
    p.inputs["Specular IOR Level"].default_value = .35
    p.inputs["Base Color"].default_value = (*color[:3], 1)
    m.diffuse_color, m.roughness = (*color[:3], 1), rugo
    if img is not None:
        n = t.nodes.new("ShaderNodeTexImage")
        n.image = img
        n.location = (-320, 200)
        t.links.new(n.outputs["Color"], p.inputs["Base Color"])
        if alfa:
            t.links.new(n.outputs["Alpha"], p.inputs["Alpha"])
            m.surface_render_method = "DITHERED"
        t.nodes.active = n
    elif transparente < 1:
        p.inputs["Alpha"].default_value = transparente
        m.surface_render_method = "BLENDED"
    return m


def mechones(c, x):
    """Color de pelo «c» sobre el brillo «x» de cada mechón (0,36 es lo normal)."""
    s = (x / .36)[..., None]
    return np.clip(c * (.3 + .7 * s) + np.clip(x - .5, 0, 1)[..., None] * .3 * (.45 + c), 0, 1)


class Tintes:
    def __init__(self, ficha, z, I):
        self.f, self.I, self.nom = ficha, I, ficha["nombre"]
        self.azar = np.random.default_rng(7)

    # -------------------------------------------------------------- piel
    def piel(self):
        f, p = self.f, self.f["piel"]
        a = leer(p["base"] + ".jpg")
        lado = a.shape[0]
        if p.get("tono"):
            for k, (quiere, tiene) in enumerate(zip(p["tono"], self.I["pieles"][p["base"]])):
                a[..., k] = a[..., k] * (quiere / tiene) if quiere <= tiene else 1 - (1 - a[..., k]) * ((1 - quiere) / (1 - tiene))
        maq, barba, pelo = f.get("maquillaje", {}), f.get("barba", {}).get("pintada"), f["pelo"]
        # Debajo de la ropa siempre hay ropa interior, pintada sobre la piel.
        C = leer("cara_c.png", lado)
        self._pintar(a, np.clip(C[..., 1] * 5 - 2, 0, 1), (.10, .10, .11), 1, False)
        if f["sexo"] == "m":
            self._pintar(a, np.clip(C[..., 2] * 5 - 2, 0, 1), (.10, .10, .11), 1, False)
        if maq or f.get("pecas"):
            A = leer("cara_a.png", lado)
            if maq.get("labios"):
                self._pintar(a, A[..., 0], maq["labios"], .72 * maq.get("fuerza", 1), True)
            if maq.get("ojos"):
                self._pintar(a, np.clip(A[..., 1], 0, 1) * .8, maq["ojos"], .6 * maq.get("fuerza", 1), False)
            if maq.get("mejillas"):
                self._pintar(a, A[..., 2], maq["mejillas"], .32 * maq.get("fuerza", 1), False)
            if f.get("pecas"):
                n = np.repeat(np.repeat(self.azar.random((lado // 4, lado // 4)) > .93, 4, 0), 4, 1)
                n &= self.azar.random((lado, lado)) > .3
                self._pintar(a, np.clip(A[..., 2] * 1.6, 0, 1) * n, [x * .55 for x in p.get("tono") or self.I["pieles"][p["base"]]], .45, False)
        if barba or pelo["estilo"] == "rapado":
            B = leer("cara_b.png", lado)
            ruido = self.azar.random((lado, lado), np.float32)
            oscuro = np.clip(srgb(pelo["color"]) * .75, .02, .8)
            if pelo["estilo"] == "rapado":
                self._pintar(a, B[..., 0] * (.52 + .36 * (ruido > .45)), oscuro, 1, False)
            if barba:
                zona = {"barba": B[..., 1], "bigote": B[..., 2], "candado": np.maximum(C[..., 0], B[..., 2])}[barba["forma"]]
                base, puntos = (.16, .42) if barba.get("largo") == "dias" else (.5, .34)
                tinta = np.clip(srgb(f["barba"].get("color") or pelo["color"]) * .8, .02, .8)
                self._pintar(a, zona * (base + puntos * (ruido > .5)), tinta, 1, False)
        return material(self.nom + "_piel", guardar(self.nom + "_piel", a), rugo=.52)

    @staticmethod
    def _pintar(a, zona, c, fuerza, con_brillo):
        """Mezcla el color «c» (sRGB) donde diga «zona». Con brillo, conserva las luces y sombras de abajo."""
        k = zona > .004
        if not k.any():
            return
        x = a[k]
        t = np.repeat(np.array(c, np.float32)[None, :3], len(x), 0)
        if con_brillo:
            l = x[:, :3] @ LUZ
            t = t * np.clip(l / max(float(np.median(l)), .05), .5, 1.7)[:, None]
        w = np.clip(zona[k] * fuerza, 0, 1)[:, None]
        x[:, :3] = x[:, :3] * (1 - w) + t * w
        a[k] = x

    # -------------------------------------------------------------- ojos, dientes, cejas, pestañas y barba
    def cara(self, p):
        n = self.nom + "_" + ("cejas" if p.clase == "cejas" else "pestanas" if p.clase == "pestanas" else p.ide)
        if p.ide == "ojos":
            a, iris = leer("ojos.png"), leer("ojos_iris.png")[..., :1]
            s = np.clip((a[..., :3] @ LUZ)[..., None] / self.I["iris"], 0, 1.9)
            a[..., :3] = a[..., :3] * (1 - iris) + np.clip(np.array(self.f["ojos"], np.float32) * (.25 + .75 * s), 0, 1) * iris
            return material(n, guardar(n, a, True), rugo=.08, alfa=True)
        if p.ide in ("dientes", "lengua"):
            a = leer(p.ide + ".jpg")
            a[..., :3] *= .9 if p.ide == "dientes" else 1
            return material(n, guardar(n, a), rugo=.25 if p.ide == "dientes" else .4)
        c = srgb(self.f["pelo"]["color"])
        if p.clase == "pestanas":
            c = np.array([.05, .04, .04], np.float32)
        elif p.clase == "cejas":
            c = srgb(self.f["cejas_color"]) if self.f.get("cejas_color") else np.clip(c * .72, .03, .62)
        elif self.f.get("barba", {}).get("color"):
            c = srgb(self.f["barba"]["color"])
        return material(n, self._pelos(n, p.ide, c), rugo=.8 if p.clase != "barba" else .7, alfa=True)

    def _pelos(self, n, archivo, c):
        x = leer(archivo + ".jpg")
        lado = x.shape[0]
        a = np.empty((lado, lado, 4), np.float32)
        a[..., :3] = mechones(np.asarray(c, np.float32), x[:, :lado, 0])
        a[..., 3] = x[:, lado:, 0]
        return guardar(n, a, True)

    def pelo(self, p):
        n = self.nom + "_pelo"
        return material(n, self._pelos(n, p.ide, srgb(self.f["pelo"]["color"])), rugo=.5, alfa=True)

    # -------------------------------------------------------------- telas
    def tela(self, p, r):
        n, t = self.nom + "_" + p.ide, self.I["telas"].get(p.info["tex"], {})
        c = r.get("color")
        c = tinte(c) if c is not None else tinte(DE_FABRICA[p.ide]) if DE_FABRICA.get(p.ide) and not r.get("dibujo") else None
        rugo = .4 if p.ide in CUERO else .85
        if p.clase == "lentes":
            return self._lentes(n, p, t, c)
        if not t or (c is None and not t.get("t")):
            return material(n, None, c or (.4, .4, .4), rugo)
        arch = t["n"]
        T = leer(arch + "_t.jpg") if t.get("t") and (c is None or t.get("m") or not t.get("s") or r.get("dibujo")) else None
        if c is None:
            a = T
        else:
            if r.get("dibujo") and T is not None:                       # el dibujo de la tela, en el color pedido
                s = np.clip((T[..., :3] @ LUZ) / max(t.get("l", .4), .04), 0, 2.4)
            elif t.get("s"):
                s = 1 + (leer(arch + "_s.jpg")[..., 0] * 2 - 1) * .7
            elif p.ide.startswith("jean") or p.ide in ("bermuda", "short"):  # el jean conserva su desgaste
                s = np.clip((T[..., :3] @ LUZ) / max(t.get("l", .4), .04), .25, 1.9) ** .8
            else:
                s = np.ones(T.shape[:2] if T is not None else (8, 8), np.float32)
            a = np.empty((*s.shape, 4), np.float32)
            a[..., :3] = srgb(c) * s[..., None]
            if t.get("z"):
                z = np.round(leer(arch + "_z.png")[..., 0] * 255).astype(int)
                for k, de in ZONAS.get(p.ide, {}).items():
                    q = z == k
                    a[q, :3] = (srgb(tinte(r.get("zonas", {}).get(str(k)) or de)) * s[..., None])[q]
            if t.get("m") and T is not None:                            # la suela y los adornos quedan como son
                w = leer(arch + "_m.png")[..., :1]
                a[..., :3] = a[..., :3] * w + T[..., :3] * (1 - w)
        if t.get("a"):
            a[..., 3] = leer(arch + "_a.jpg")[..., 0]
        return material(n, guardar(n, a, bool(t.get("a"))), rugo=rugo, alfa=bool(t.get("a")))

    def _lentes(self, n, p, t, c):
        if not t:
            return material(n, None, c or (.02, .02, .022), .3)
        a = leer(t["n"] + "_t.jpg")
        a[..., 3] = leer(t["n"] + "_a.jpg")[..., 0]
        if p.ide == "lentes_sol":
            a[..., 3] = np.maximum(a[..., 3], .82)
        elif c is not None:
            k = a[..., 3] > .9
            a[k, :3] = srgb(c)
        return material(n, guardar(n, a, True), rugo=.2, alfa=True)
