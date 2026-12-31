# SPDX-License-Identifier: GPL-2.0-or-later
"""Lo que la IA necesita para dirigir: poner y mover objetos, contar qué hay, mirar desde otro lado, guardar
escenas y acordarse de la novela."""
import json
import math
import os
import time

import bpy
import numpy as np
from mathutils import Matrix, Vector

from . import actuar, escena, ficha, gente, lib, lugares, nucleo, objetos, vivo
from .lugares import llano

COLECCION = "Objetos Actor"


def _coleccion():
    c = bpy.data.collections.get(COLECCION)
    if c is None:
        c = bpy.data.collections.new(COLECCION)
    s = vivo.escena()
    if c.name not in s.collection.children:
        s.collection.children.link(c)
    return c


def _giro_hacia(o, p):
    v = Vector(p) - o.matrix_world.translation
    if v.xy.length > .01:
        _girar(o, math.atan2(v.x, -v.y))


def _girar(o, ang):
    M = o.matrix_world
    o.matrix_world = Matrix.Translation(M.translation) @ Matrix.Rotation(ang, 4, "Z") @ Matrix.Diagonal((*M.to_scale(), 1))


def _tamano(o):
    lo, hi = lugares.limites(lugares.familia(o) or [o])
    return hi - lo


def ubicar(o, encima_de="", junto_a="", lado="", x=None, y=None, z=None, grados=None, mirando_a="", pared="", distancia=None):
    """Pone un objeto en su sitio con palabras: encima de algo, al lado de algo, en una pared, mirando a algo."""
    escena.actualizar()
    dicho = []
    if grados is not None:
        _girar(o, math.radians(float(grados)))
        escena.actualizar()
    if encima_de and llano(encima_de) not in ("piso", "suelo", "el piso"):
        m = lugares.buscar(encima_de)
        if m == o:
            raise ValueError("Un objeto no puede ir encima de sí mismo.")
        T = lugares.tapa(m)
        t = _tamano(o)
        c = actuar.centro_de(m)
        L = llano(lado)
        R = m.matrix_world.to_3x3().normalized()
        d = R @ Vector({"izq": (-1, 0, 0), "der": (1, 0, 0), "ade": (0, -1, 0), "fre": (0, -1, 0), "atr": (0, 1, 0), "fon": (0, 1, 0)}.get(L[:3], (0, 0, 0)))
        if x is not None or y is not None:
            c = Vector((float(x) if x is not None else c.x, float(y) if y is not None else c.y, 0))
        elif not L and o.get("actor_tipo") == "mano":         # cerca de quien se vaya a sentar ahí
            a = [actuar.centro_de(bpy.data.objects[n]) for n in vivo.personajes()] + [actuar.centro_de(q) for q in lugares.cosas() if q.get("actor_cosa") in ("silla", "taburete") or "silla" in llano(q.name)]
            a = [q for q in a if (q - c).xy.length < 1.5]
            if a:
                q = min(a, key=lambda v: (v - c).xy.length)
                c = q.lerp(c, .52)
        p = lugares.sitio(T, c + d * 3, max(t.x, t.y) / 2 * .8, [o])
        lugares.apoyar(o, p)
        dicho.append("encima de " + m.name)
    elif junto_a:
        per = actuar.quien_es(junto_a)
        m = per if per is not None else lugares.buscar(junto_a)
        if m == o:
            raise ValueError("Un objeto no puede ir junto a sí mismo.")
        if per is not None:
            c = actuar.centro_de(per)
            lo, hi = c - Vector((.25, .25, 0)), c + Vector((.25, .25, 0))
            f = escena.frente_de(per)
            R = Matrix.Rotation(math.atan2(f.x, -f.y), 3, "Z")
            z0 = min(v.z for v in escena.puntos(per).values()) - .07
        else:
            lo, hi = lugares.limites(lugares.familia(m))
            c, R, z0 = (lo + hi) / 2, m.matrix_world.to_3x3().normalized(), lo.z
        L = llano(lado)
        dirs = {"izq": (-1, 0, 0), "der": (1, 0, 0), "ade": (0, -1, 0), "fre": (0, -1, 0), "atr": (0, 1, 0), "det": (0, 1, 0), "fon": (0, 1, 0)}
        silla = o.get("actor_cosa") in ("silla", "taburete", "sillon", "sofa")
        mesa = m.get("actor_cosa") in ("mesa", "mesa_redonda", "escritorio") or (per is None and any(w in llano(m.name) for w in ("mesa", "escritorio")))
        orden = [L[:3]] if L[:3] in dirs else ["atr", "fre", "der", "izq"] if silla and mesa else ["der", "izq", "fre", "atr"]
        pone, t = None, _tamano(o)
        for k in orden:
            d = R @ Vector(dirs[k])
            d.z = 0
            d.normalize()
            ext = abs(d.x) * (hi.x - lo.x) / 2 + abs(d.y) * (hi.y - lo.y) / 2
            if silla and mesa:                                # la silla mira a la mesa y se mete un poco debajo
                _girar(o, math.atan2(-d.x, d.y))
                escena.actualizar()
                t = _tamano(o)
                propio = abs(d.x) * t.x / 2 + abs(d.y) * t.y / 2
                sep = float(distancia) if distancia is not None else (.10 if o.get("actor_cosa") in ("silla", "taburete") else .25)
            else:
                propio = abs(d.x) * t.x / 2 + abs(d.y) * t.y / 2
                sep = float(distancia) if distancia is not None else .06
            p = c + d * (ext + propio + sep)
            p.z = z0
            if pone is None:
                pone = (p, k)
            if _libre(p, t, [o, m]) or len(orden) == 1:
                pone = (p, k)
                break
        p, k = pone
        if silla and mesa:
            d = R @ Vector(dirs[k])
            _girar(o, math.atan2(-d.x, d.y))
            escena.actualizar()
        _al_piso(o, p)
        dicho.append("junto a " + m.name)
    elif pared:
        _en_pared(o, pared, x if x is not None else y, z)
        dicho.append("en la pared")
    elif x is not None or y is not None or z is not None:
        M = o.matrix_world.translation
        p = Vector((float(x) if x is not None else M.x, float(y) if y is not None else M.y, 0))
        p.z = float(z) if z is not None else lugares.piso(p + Vector((0, 0, .4)), [o] + lugares.familia(o), 0.0) if o.get("actor_tipo") != "pared" else M.z
        _al_piso(o, p)
        dicho.append("en x %.2f, y %.2f" % (p.x, p.y))
    escena.actualizar()
    if mirando_a:
        q = actuar.lugar_de(mirando_a)
        if q is not None:
            _giro_hacia(o, q)
            escena.actualizar()
            dicho.append("mirando a " + str(mirando_a))
    return dicho


def _al_piso(o, p):
    fam = lugares.familia(o) or [o]
    lo, hi = lugares.limites(fam)
    M = o.matrix_world.copy()
    c = (lo + hi) / 2
    if o.get("actor_cosa"):                                  # los que hice yo tienen su centro abajo
        c = M.translation.copy()
    M.translation += Vector((p.x - c.x, p.y - c.y, p.z - (M.translation.z if o.get("actor_cosa") else lo.z)))
    o.matrix_world = M


def _libre(p, t, sin):
    for o in lugares.cosas():
        if o in sin or o.get("actor_cosa") in ("alfombra", "cuarto"):
            continue
        for q in lugares.familia(o):
            lo, hi = lugares.limites([q])
            if hi.z > .12 and lo.z < 1.5 and max(hi.x - lo.x, hi.y - lo.y) < 7 and lo.x < p.x + t.x / 2 - .03 and hi.x > p.x - t.x / 2 + .03 \
                    and lo.y < p.y + t.y / 2 - .03 and hi.y > p.y - t.y / 2 + .03:
                return False
    return True


def _en_pared(o, pared, a_lo_largo=None, alto=None):
    """Cuelga algo en una pared del cuarto: fondo, izquierda, derecha o frente."""
    c = next((x for x in lugares.cosas() if x.get("actor_cosa") == "cuarto"), None)
    q = o.get("actor_cosa")
    z = float(alto) if alto is not None else {"puerta": 0.0, "ventana": .95, "cortina": .12, "cuadro": 1.35, "espejo": .15}.get(q, 1.2)
    n = llano(pared)
    d = Vector((-1, 0, 0)) if n.startswith("izq") else Vector((1, 0, 0)) if n.startswith("der") else Vector((0, -1, 0)) if n.startswith(("fre", "ade")) else Vector((0, 1, 0))
    _girar(o, math.atan2(-d.x, d.y))
    if c is None:
        r = lugares.rayo(Vector((0, 0, 1.2)), d, 12, [o])
        if r is None:
            raise ValueError("No hay paredes. Haz un cuarto primero.")
        p = r[0].copy()
    else:
        e = c.dimensions / 2 - Vector((.10, .10, 0))
        p = c.matrix_world.translation + Vector((d.x * e.x, d.y * e.y, 0))
    if a_lo_largo is not None:
        if abs(d.y) > .5:
            p.x = float(a_lo_largo)
        else:
            p.y = float(a_lo_largo)
    escena.actualizar()
    fondo = .0 if q == "ventana" else _tamano(o).y / 2 if abs(d.y) > .5 else _tamano(o).x / 2
    p -= d * (fondo + .003)
    p.z = z
    o.matrix_world.translation = p


def poner_objeto(que="", nombre="", color="", ancho=None, fondo=None, alto=None, cuantos=1, **donde):
    """Hace uno o varios objetos y los ubica."""
    q = llano(que).replace(" ", "_")
    ALIAS = {"taza_de_cafe": "taza", "cafe": "taza", "mug": "taza", "tele": "television", "tv": "television", "mesa_de_noche": "velador", "velador": "velador", "mesita": "mesa_de_centro",
             "mesa_centro": "mesa_de_centro", "comoda": "velador", "librero": "estante", "biblioteca": "estante", "armario": "ropero", "closet": "ropero", "guardarropa": "ropero",
             "banco": "taburete", "banca": "taburete", "butaca": "sillon", "mueble": "sofa", "refri": "refrigeradora", "refrigerador": "refrigeradora", "nevera": "refrigeradora",
             "lampara": "lampara_de_pie", "telefono": "celular", "movil": "celular", "computadora": "laptop", "control": "control_remoto", "cojin": "almohada", "tapete": "alfombra",
             "copa_de_vino": "copa", "vino": "copa", "botella_de_vino": "botella", "cerveza": "botella", "vaso_de_agua": "vaso", "agua": "vaso", "equipaje": "maleta", "bolso": "mochila",
             "florero": "planta", "maceta": "planta", "mostrador": "cocina", "encimera": "cocina", "silla_de_comedor": "silla", "comedor": "mesa"}
    q = ALIAS.get(q, q)
    if q not in objetos.COSAS:
        q = next((k for k in objetos.COSAS if q and (q.startswith(k) or k.startswith(q))), q)
    out, dichos = [], []
    for i in range(max(1, min(12, int(cuantos or 1)))):
        o = objetos.hacer(q, nombre if i == 0 else "", color, {"ancho": ancho, "fondo": fondo, "alto": alto})
        _coleccion().objects.link(o)
        escena.actualizar()
        try:
            if not any(v not in (None, "") for v in donde.values()):
                s = _tamano(o)
                p = Vector((0, 0, 0))
                for r in [0] + [.4 * k for k in range(1, 14)]:   # el primer hueco libre
                    c = [Vector((r * math.cos(a), r * math.sin(a), 0)) for a in np.linspace(0, 2 * math.pi, 9)[:-1]] if r else [p]
                    c = [v for v in c if _libre(v, s, [o]) and all((v - Vector((*actuar.centro_de(bpy.data.objects[n]).xy, 0))).length > .55 + max(s.x, s.y) / 2 for n in vivo.personajes())]
                    if c:
                        p = c[0]
                        break
                _al_piso(o, p)
            else:
                dichos += ubicar(o, **donde)
        except (ValueError, TypeError):
            me = o.data
            bpy.data.objects.remove(o)
            bpy.data.meshes.remove(me)
            raise
        escena.actualizar()
        out.append(o.name)
    t = _tamano(bpy.data.objects[out[0]])
    vivo.redibujar()
    return {"puse": out, "donde": dichos or ["en un lugar libre"], "medidas_m": [round(v, 2) for v in t], "lugar": [round(v, 2) for v in bpy.data.objects[out[0]].matrix_world.translation]}


def mover_objeto(objeto="", accion="mover", escala=None, color="", nombre="", **donde):
    o = lugares.buscar(objeto)
    a = llano(accion)
    if a.startswith(("borr", "quit", "elim")):
        n = o.name
        for r in vivo.personajes():
            actuar.soltar_estado(bpy.data.objects[r], o)
        for x in list(o.children_recursive) + [o]:
            bpy.data.objects.remove(x)
        vivo.redibujar()
        return {"borrado": n}
    if a.startswith(("escon", "ocul")) or a.startswith("mostr"):
        for x in [o] + list(o.children_recursive):
            x.hide_set(not a.startswith("mostr"))
            x.hide_render = not a.startswith("mostr")
        return {"objeto": o.name}
    if escala:
        o.scale = [v * max(.05, min(20, float(escala))) for v in o.scale]
    if color:
        for i, m in enumerate(o.data.materials if o.type == "MESH" else []):
            if m is not None and (i == 0 or len(o.data.materials) == 1):
                o.data.materials[i] = objetos.material(m.name.split(" ")[0], objetos.color(color), m.roughness, m.metallic)
    if nombre:
        o.name = nombre
    dicho = []
    if any(v not in (None, "") for v in donde.values()):
        actuar.soltar_animacion(o)
        actuar.desatar(o)
        for r in vivo.personajes():
            actuar.soltar_estado(bpy.data.objects[r], o)
        dicho = ubicar(o, **donde)
    vivo.redibujar()
    return {"objeto": o.name, "donde": dicho, "lugar": [round(v, 2) for v in o.matrix_world.translation]}


def cuarto(ancho=4.5, fondo=4.0, alto=2.5, color_pared="", color_piso="", ventana="", puerta="", cerrado=False):
    """Piso y paredes, con ventana y puerta si se piden. Si ya había uno hecho aquí, lo cambia."""
    viejo = [o for o in lugares.cosas() if o.get("actor_cosa") == "cuarto"]
    for o in viejo:
        bpy.data.objects.remove(o)
    o = objetos.cuarto(max(1.5, min(20, float(ancho or 4.5))), max(1.5, min(20, float(fondo or 4))), max(2, min(6, float(alto or 2.5))), color_pared, color_piso, not cerrado)
    _coleccion().objects.link(o)
    # Que quepa lo que ya está: el centro va al medio de la gente y los muebles.
    escena.actualizar()
    puse = [o.name]
    for q, lado in (("ventana", ventana), ("puerta", puerta)):
        if lado:
            x = objetos.hacer(q)
            _coleccion().objects.link(x)
            escena.actualizar()
            _en_pared(x, lado if isinstance(lado, str) and llano(lado)[:3] in ("izq", "der", "fre", "fon", "ade", "atr") else ("izquierda" if q == "ventana" else "derecha"))
            puse.append(x.name)
    vivo.esconder_cubo()
    vivo.redibujar()
    return {"puse": puse, "medidas_m": [ancho, fondo, alto], "nota": "El cuarto va de x %.1f a %.1f y de y %.1f (adelante, abierto a la cámara) a %.1f (fondo)." % (
        -float(ancho or 4.5) / 2, float(ancho or 4.5) / 2, -float(fondo or 4) / 2, float(fondo or 4) / 2)}


# ------------------------------------------------------------------ qué hay
def describir():
    """La escena contada para la IA: quién está, cómo está, qué tiene, y dónde están las cosas."""
    d = escena.describir()
    for p in d["personajes"]:
        rig = bpy.data.objects[p["nombre"]]
        e = actuar.estado(rig)
        c = actuar.centro_de(rig)
        f = escena.frente_de(rig)
        p["lugar"] = [round(c.x, 2), round(c.y, 2)]
        p["mira_hacia_grados"] = round(math.degrees(math.atan2(f.x, -f.y)))
        p.pop("giro", None)
        p["mide_m"] = round(max(b.tail_local.z for b in rig.data.bones) * rig.matrix_world.to_scale().z, 2)
        if e.get("postura"):
            p["postura"] = {"de_pie": "de pie"}.get(e["postura"], e["postura"]) + (" en " + e["mueble"] if e.get("mueble") else "")
        t = {("mano izquierda" if s == "l" else "mano derecha"): n for s, n in e.get("tiene", {}).items() if n in bpy.data.objects}
        if t:
            p["tiene"] = t
        if e.get("mira"):
            p["mira_a"] = e["mira"]
        fi = gente.ficha_de(rig)
        if fi:
            p["es"] = ficha.resumen(fi)
        if not p["toma_puesta"]:
            p.pop("toma_puesta")
        if not p["escondido"]:
            p.pop("escondido")
    yo = [Vector((*p["lugar"], 0)) for p in d["personajes"]] or [Vector((0, 0, 0))]
    cosas = []
    for o in lugares.cosas():
        fam = lugares.familia(o)
        if not fam:
            continue
        lo, hi = lugares.limites(fam)
        c = (lo + hi) / 2
        cosas.append((min((Vector((c.x, c.y, 0)) - y).length for y in yo), {"nombre": o.name, "centro": [round(c.x, 2), round(c.y, 2)], "base_z": round(lo.z, 2),
                                                                          "medidas": [round(v, 2) for v in (hi - lo)]}))
    cosas.sort(key=lambda x: x[0])
    d["objetos"] = [x[1] for x in cosas[:45]]
    if len(cosas) > 45:
        d["y_mas_objetos"] = [x[1]["nombre"] for x in cosas[45:120]]
    d.pop("otros_objetos", None)
    d["luces"] = [o.name for o in vivo.escena().objects if o.type == "LIGHT" and not o.hide_get()][:8]
    g = escenas_guardadas()
    if g:
        d["escenas_guardadas"] = list(g)
    return {k: v for k, v in d.items() if v not in (None, [], {})}


# ------------------------------------------------------------------ mirar desde otro lado
class Paso:
    """Una cámara de paso alrededor de los personajes; al salir deja todo como estaba."""

    def __init__(self, desde="", quien=""):
        self.desde, self.quien = llano(desde), quien

    def __enter__(self):
        s, k = vivo.escena(), vivo.contexto_3d()
        v = k["space_data"].region_3d if k else None
        r = s.render
        self.antes = (s.camera.name if s.camera else "", (r.resolution_x, r.resolution_y, r.resolution_percentage),
                      (v.view_perspective, v.view_rotation.copy(), v.view_location.copy(), v.view_distance) if v else None)
        cam = bpy.data.objects.new("Cámara de control", bpy.data.cameras.new("Cámara de control"))
        s.collection.objects.link(cam)
        self.cam, s.camera = cam.name, cam
        lado, altura = {"frente": (0, 6), "derecha": (-75, 8), "izquierda": (75, 8), "atras": (180, 12), "arriba": (20, 62), "cara": (12, 2)}.get(self.desde, (38, 14))
        try:
            escena.camara("primer_plano" if self.desde == "cara" else "cuerpo_entero", lado, altura, 32 if self.desde != "cara" else 60, self.quien, toda_la_toma=False, recordar=False, formato="1:1")
        except Exception:
            self.__exit__()
            raise
        return self

    def __exit__(self, *_):
        cam, (x, y, p), v = self.antes
        s, o = vivo.escena(), bpy.data.objects
        s.camera = o.get(cam) if cam else None
        s.render.resolution_x, s.render.resolution_y, s.render.resolution_percentage = x, y, p
        c = o.get(self.cam)
        if c is not None:
            d = c.data
            o.remove(c)
            bpy.data.cameras.remove(d)
        k = vivo.contexto_3d()
        if k and v:
            r = k["space_data"].region_3d
            r.view_perspective, r.view_rotation, r.view_location, r.view_distance = v
        vivo.redibujar()


# ------------------------------------------------------------------ escenas guardadas
TEXTO = "Escenas guardadas (IA)"


def escenas_guardadas():
    t = bpy.data.texts.get(TEXTO)
    try:
        return json.loads(t.as_string()) if t else {}
    except ValueError:
        return {}


def _guardar_escenas(d):
    t = bpy.data.texts.get(TEXTO) or bpy.data.texts.new(TEXTO)
    t.clear()
    t.write(json.dumps(d, ensure_ascii=False))
    t.use_fake_user = True


def guardar_escena(nombre):
    """Guarda cómo está todo: poses, caras, objetos, cámara y luces."""
    s = vivo.escena()
    escena.actualizar()
    R = lambda v: [round(float(x), 5) for x in v]
    M = lambda m: [R(f) for f in m]
    d = {"personajes": {}, "objetos": {}, "luces": {}, "cuando": time.strftime("%d/%m/%Y %H:%M")}
    for n in vivo.personajes():
        rig = bpy.data.objects[n]
        e = nucleo.Esqueleto(rig)
        q, l = np.empty(len(e.huesos) * 4, np.float32), np.empty(len(e.huesos) * 3, np.float32)
        rig.pose.bones.foreach_get("rotation_quaternion", q)
        rig.pose.bones.foreach_get("location", l)
        cara = {}
        for sk, idx in e.claves[:1]:
            cara = {nucleo.GESTOS[g]: round(sk.key_blocks[j].value, 4) for j, g in enumerate(idx) if g >= 0 and sk.key_blocks[j].value > .001}
        d["personajes"][n] = {"m": M(rig.matrix_world), "q": R(q), "l": R(l), "cara": cara, "estado": rig.get("actor_estado", "{}"), "oculto": rig.hide_get()}
    for o in lugares.cosas():
        d["objetos"][o.name] = M(o.matrix_world)
    for o in s.objects:
        if o.type == "LIGHT":
            d["luces"][o.name] = {"m": M(o.matrix_world), "w": o.data.energy, "c": R(o.data.color), "t": o.data.type, "s": getattr(o.data, "size", 0)}
    if s.camera is not None:
        c = s.camera
        d["camara"] = {"n": c.name, "m": M(c.matrix_world), "lente": c.data.lens, "dof": c.data.dof.use_dof, "foco": c.data.dof.focus_distance, "f": c.data.dof.aperture_fstop,
                       "tam": [s.render.resolution_x, s.render.resolution_y]}
    g = escenas_guardadas()
    g[nombre] = d
    _guardar_escenas(g)
    return {"guardada": nombre, "hay": list(g)}


def poner_escena(nombre):
    g = escenas_guardadas()
    n = llano(nombre)
    k = next((x for x in g if llano(x) == n), None) or next((x for x in g if n and n in llano(x)), None)
    if k is None:
        raise ValueError("No hay una escena guardada «%s». Hay: %s" % (nombre, ", ".join(g) or "ninguna"))
    d, s, faltan = g[k], vivo.escena(), []
    vivo.reproducir(False)
    for n, m in d["objetos"].items():
        o = bpy.data.objects.get(n)
        if o is None:
            faltan.append(n)
            continue
        actuar.soltar_animacion(o)
        actuar.desatar(o)
        o.matrix_world = Matrix(m)
    for n, p in d["personajes"].items():
        rig = bpy.data.objects.get(n)
        if rig is None:
            faltan.append(n)
            continue
        e = nucleo.Esqueleto(rig)
        escena._pose_lista(rig)
        for x in vivo._datos_animables(e):
            actuar.soltar_animacion(x)
        rig.matrix_world = Matrix(p["m"])
        if len(p["q"]) == len(e.huesos) * 4:
            e.escribir(np.array(p["q"], np.float32), np.array(p["l"], np.float32))
        v = np.zeros(len(nucleo.GESTOS), np.float32)
        for a, x in p["cara"].items():
            v[nucleo.N_GESTOS[a]] = x
        e.poner_gestos(v)
        rig["actor_estado"] = p["estado"]
        escena.actualizar()
        for l, x in actuar.estado(rig).get("tiene", {}).items():
            o = bpy.data.objects.get(x)
            if o is not None:
                actuar.atar(o, rig, e.m["mano_" + l], o.matrix_world.copy())
        escena._recordar(rig)
    for n, x in d.get("luces", {}).items():
        o = bpy.data.objects.get(n)
        if o is None or o.type != "LIGHT":
            o = bpy.data.objects.new(n, bpy.data.lights.new(n, x["t"]))
            _coleccion().objects.link(o)
        o.matrix_world, o.data.energy, o.data.color = Matrix(x["m"]), x["w"], x["c"]
        if hasattr(o.data, "size") and x.get("s"):
            o.data.size = x["s"]
    c = d.get("camara")
    if c:
        o = bpy.data.objects.get(c["n"])
        if o is None or o.type != "CAMERA":
            o = bpy.data.objects.new(c["n"], bpy.data.cameras.new(c["n"]))
            s.collection.objects.link(o)
        s.camera = o
        o.matrix_world, o.data.lens = Matrix(c["m"]), c["lente"]
        o.data.dof.use_dof, o.data.dof.focus_distance, o.data.dof.aperture_fstop = c["dof"], c["foco"], c["f"]
        s.render.resolution_x, s.render.resolution_y = c["tam"]
    escena.actualizar()
    vivo.redibujar()
    return {"puesta": k, **({"ya_no_estan": faltan[:12]} if faltan else {})}


def borrar_escena(nombre):
    g = escenas_guardadas()
    k = next((x for x in g if llano(x) == llano(nombre)), None)
    if k is None:
        raise ValueError("No hay una escena guardada «%s»." % nombre)
    g.pop(k)
    _guardar_escenas(g)
    return {"borrada": k, "hay": list(g)}


# ------------------------------------------------------------------ la memoria de la novela
def _archivo():
    return os.path.join(lib.carpeta_salida(), "Mi novela.txt")


def leer_memoria(tope=9000):
    try:
        with open(_archivo(), encoding="utf-8") as f:
            t = f.read().strip()
    except (OSError, UnicodeDecodeError):
        return ""
    return t if len(t) <= tope else t[:tope] + "\n(… sigue; está muy largo, hay que resumirlo)"


def memoria(accion="anotar", texto="", antes=""):
    """anotar: agrega una línea. cambiar: reemplaza «antes» por «texto». borrar: quita la línea que contiene «antes». leer."""
    a, t = llano(accion), leer_memoria(200000)
    if a.startswith("leer"):
        return {"notas": t[:9000] or "(vacío)"}
    if a.startswith("anot"):
        if not texto.strip():
            raise ValueError("Falta qué anotar.")
        if llano(texto) in llano(t):
            return {"ya_estaba": True}
        t = (t + "\n" if t else "MI NOVELA — lo que la IA debe saber siempre\n\n") + "- " + texto.strip()
    else:
        lineas = t.split("\n")
        i = next((i for i, x in enumerate(lineas) if antes and llano(antes) in llano(x)), None)
        if i is None:
            raise ValueError("No encontré esa nota.")
        if a.startswith("borr"):
            lineas.pop(i)
        else:
            lineas[i] = "- " + texto.strip().lstrip("- ")
        t = "\n".join(lineas)
    p = _archivo()
    with open(p + ".tmp", "w", encoding="utf-8") as f:
        f.write(t.strip() + "\n")
    os.replace(p + ".tmp", p)
    return {"bien": True, "letras": len(t)}
