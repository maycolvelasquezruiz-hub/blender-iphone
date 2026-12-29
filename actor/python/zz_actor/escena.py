# SPDX-License-Identifier: GPL-2.0-or-later
"""Cámara, luces, poses y gestos con palabras simples: lo usan la IA y los botones."""
import math

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

from . import nucleo, vivo

VER_LUCES = True  # al cambiar la luz, la vista pasa a mostrarla (el iPhone simulado de las pruebas no puede)

PARTES = {
    "cabeza": "cabeza", "cuello": "cuello", "torso": "columna", "cadera": "pelvis",
    "hombro_izq": "clav_l", "hombro_der": "clav_r", "brazo_izq": "brazo_l", "brazo_der": "brazo_r",
    "antebrazo_izq": "ante_l", "antebrazo_der": "ante_r", "mano_izq": "mano_l", "mano_der": "mano_r",
    "muslo_izq": "muslo_l", "muslo_der": "muslo_r", "pierna_izq": "pierna_l", "pierna_der": "pierna_r",
    "pie_izq": "pie_l", "pie_der": "pie_r"}

_LR = lambda n, v: {n + "Left": v, n + "Right": v}
EMOCIONES = {
    "neutral": {},
    "feliz": {**_LR("mouthSmile", .85), **_LR("cheekSquint", .55), **_LR("eyeSquint", .35), "jawOpen": .12, **_LR("mouthUpperUp", .2)},
    "sonrisa_leve": {**_LR("mouthSmile", .4), **_LR("cheekSquint", .2)},
    "triste": {"browInnerUp": .85, **_LR("mouthFrown", .7), **_LR("eyeLookDown", .3), "mouthShrugLower": .35, **_LR("eyeSquint", .15)},
    "enojado": {**_LR("browDown", .95), **_LR("eyeSquint", .45), **_LR("noseSneer", .45), **_LR("mouthPress", .5), "jawForward": .2},
    "sorprendido": {"browInnerUp": .9, **_LR("browOuterUp", .9), **_LR("eyeWide", .85), "jawOpen": .45, "mouthFunnel": .15},
    "miedo": {"browInnerUp": 1.0, **_LR("browOuterUp", .3), **_LR("eyeWide", .9), **_LR("mouthStretch", .55), "jawOpen": .18},
    "asco": {**_LR("noseSneer", .9), **_LR("mouthUpperUp", .55), **_LR("browDown", .55), **_LR("mouthFrown", .3), **_LR("eyeSquint", .35)},
    "pensativo": {"browInnerUp": .25, "browDownLeft": .35, "mouthLeft": .3, **_LR("eyeLookUp", .35), "mouthPucker": .15},
    "seductor": {"mouthSmileLeft": .5, "mouthSmileRight": .15, **_LR("eyeBlink", .22), **_LR("eyeSquint", .25), "browOuterUpRight": .4},
    "llanto": {"browInnerUp": 1.0, **_LR("mouthFrown", .85), **_LR("eyeSquint", .75), **_LR("eyeBlink", .3), "jawOpen": .2, "mouthShrugLower": .5},
}

LUCES = {  # color del ambiente, fuerza del ambiente, [(lugar respecto al personaje, tamaño, fuerza, color)]
    "dia": ((.55, .72, 1.0), .9, [((-2.4, -2.6, 3.6), 1.2, 420, (1, .96, .88)), ((2.6, -1.6, 1.8), 2.6, 90, (.75, .86, 1))]),
    "atardecer": ((.62, .36, .28), .45, [((3.2, -1.2, 1.5), .8, 520, (1, .52, .22)), ((-2.4, -2.2, 2.2), 2.4, 70, (.55, .5, .95)), ((-1.2, 2.4, 2.3), .8, 180, (1, .55, .3))]),
    "noche": ((.03, .05, .12), .35, [((-2.2, 1.6, 3.2), 1.0, 260, (.45, .6, 1)), ((2.2, -2.4, 1.6), 1.4, 55, (1, .72, .45))]),
    "estudio": ((.35, .35, .36), .35, [((-1.9, -2.4, 2.7), 1.5, 260, (1, 1, 1)), ((2.4, -1.9, 1.9), 2.4, 95, (1, 1, 1)), ((.8, 2.2, 2.7), .9, 220, (1, 1, 1))]),
    "interior_calido": ((.3, .2, .13), .3, [((1.4, -1.6, 2.5), .7, 190, (1, .72, .42)), ((-2.3, -1.6, 1.6), 2.0, 55, (1, .82, .62)), ((-1.0, 2.1, 1.9), .6, 80, (1, .6, .32))]),
    "neon": ((.03, .02, .06), .4, [((-2.2, -1.5, 1.9), .9, 260, (1, .08, .55)), ((2.2, -1.3, 1.9), .9, 260, (.05, .5, 1)), ((0, 2.2, 2.5), .8, 160, (.6, .2, 1))]),
    "contraluz": ((.1, .11, .14), .3, [((.6, 2.8, 2.8), 1.0, 620, (1, .93, .82)), ((-2.0, -2.4, 1.6), 2.4, 45, (.8, .88, 1))]),
}


def rig_de(nombre=""):
    if nombre:
        o = bpy.data.objects.get(nombre)
        if o is None:
            n = nombre.lower()
            o = next((bpy.data.objects[x] for x in vivo.personajes() if n in x.lower() or x.lower() in n), None)
        if o is None or o.type != "ARMATURE":
            raise ValueError("No hay un personaje llamado «%s». Hay: %s" % (nombre, ", ".join(vivo.personajes()) or "ninguno"))
        return o
    o = vivo.objeto()
    if o is None:
        hay = vivo.personajes()
        if not hay:
            raise ValueError("No hay ningún personaje en la escena. Trae uno primero.")
        o = bpy.data.objects[hay[0]]
    return o


def actualizar():
    w = vivo.ventana()
    (w.view_layer if w is not None else bpy.context.view_layer).update()


def puntos(rig):
    """Dónde está cada parte ahora, en el mundo."""
    actualizar()
    m = nucleo.reconocer(rig)
    M, pb = rig.matrix_world, rig.pose.bones
    p = {k: M @ pb[n].head for k, n in m.items() if isinstance(n, str)}
    p["coronilla"] = M @ pb[m["cabeza"]].tail
    return p


def frente_de(rig):
    """Hacia dónde mira el cuerpo ahora (sin subir ni bajar)."""
    m = nucleo.reconocer(rig)
    b = rig.pose.bones[m["pelvis"]]
    R = rig.matrix_world.to_3x3().normalized() @ (b.matrix.to_3x3().normalized() @ b.bone.matrix_local.to_3x3().normalized().transposed())
    f = R @ Vector((0, -1, 0))
    f.z = 0
    return f.normalized() if f.length > .2 else (rig.matrix_world.to_3x3() @ Vector((0, -1, 0))).normalized()


# ---------------------------------------------------------------- cámara
def camara(encuadre="medio_cuerpo", lado=0.0, altura=0.0, lente=None, personaje="", desenfoque=False, ver=True):
    """Pone la cámara. lado: grados alrededor (0 de frente, 90 a su izquierda, 180 detrás). altura: grados
    hacia arriba (30 lo mira desde arriba, -20 desde abajo)."""
    rig = rig_de(personaje)
    s = vivo.escena()
    p = puntos(rig)
    esc = rig.matrix_world.to_scale().z
    cab, cor = p["cabeza"], p["coronilla"]
    ojos = cab.lerp(cor, .45)
    todos = list(p.values())
    piso, techo = min(v.z for v in todos) - .06 * esc, max(max(v.z for v in todos), cor.z) + .04 * esc
    arriba = cor.z + .07 * esc
    if encuadre == "cara":
        z0, z1, lente0 = ojos.z - .16 * esc, ojos.z + .16 * esc, 70
    elif encuadre == "primer_plano":
        z0, z1, lente0 = cab.z - .27 * esc, arriba, 60
    elif encuadre == "medio_cuerpo":
        z0, z1, lente0 = p["pelvis"].z - .05 * esc, max(arriba, techo if techo - arriba < .35 * esc else arriba), 50
    elif encuadre == "general":
        z0, z1, lente0 = piso - .25 * esc, techo + .55 * esc, 32
    else:
        z0, z1, lente0 = piso - .05 * esc, techo + .06 * esc, 42
    lente = float(lente or lente0)
    asp = s.render.resolution_x * s.render.pixel_aspect_x / max(1, s.render.resolution_y * s.render.pixel_aspect_y)
    tv = 18 / lente / (asp if asp > 1 else 1)          # tangente de medio ángulo, en vertical
    th = 18 / lente * (1 if asp > 1 else asp)
    f = frente_de(rig)
    a, h = math.radians(lado), math.radians(max(-60, min(80, altura)))
    d = Vector((f.x * math.cos(a) - f.y * math.sin(a), f.x * math.sin(a) + f.y * math.cos(a), 0))
    lat = Vector((-d.y, d.x, 0))
    usan = [v for v in todos if v.z >= z0 - .02] or todos
    if encuadre in ("cara", "primer_plano"):
        cen, ancho = ojos.copy(), .3 * esc
    else:
        xs = [v.dot(lat) for v in usan]
        medio = (min(xs) + max(xs)) / 2
        cen = sum(usan, Vector()) / len(usan)
        cen += lat * (medio - cen.dot(lat))
        ancho = max(xs) - min(xs) + .3 * esc
    cen.z = (z0 + z1) / 2
    dist = max((z1 - z0) / 2 / tv, ancho / 2 / th) * 1.04 + .12 * esc
    cam = s.camera
    if cam is None or cam.type != "CAMERA":
        cam = bpy.data.objects.new("Cámara Actor", bpy.data.cameras.new("Cámara Actor"))
        s.collection.objects.link(cam)
        s.camera = cam
    dd = (d * math.cos(h) + Vector((0, 0, math.sin(h)))).normalized()
    cam.location = cen + dd * dist
    cam.location.z = max(cam.location.z, piso + .08 * esc)
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (cam.location - cen).to_track_quat("Z", "Y").to_euler()
    c = cam.data
    c.type, c.lens, c.shift_x, c.shift_y = "PERSP", lente, 0, 0
    c.dof.use_dof = bool(desenfoque)
    if desenfoque:
        c.dof.focus_object, c.dof.focus_distance = None, (cam.location - ojos).length
        c.dof.aperture_fstop = 1.8
    if ver:
        k = vivo.contexto_3d()
        if k:
            k["space_data"].region_3d.view_perspective = "CAMERA"
            vivo.redibujar()
    return {"camara": cam.name, "distancia_m": round(dist, 2), "lente_mm": lente}


# ---------------------------------------------------------------- luces
def luz(ambiente="estudio", fuerza=1.0, personaje=""):
    if ambiente not in LUCES:
        raise ValueError("Ambientes: " + ", ".join(LUCES))
    s = vivo.escena()
    try:
        rig = rig_de(personaje)
        cen, f = rig.matrix_world.translation.copy(), (rig.matrix_world.to_3x3() @ Vector((0, -1, 0))).normalized()
    except ValueError:
        cen, f = Vector((0, 0, 0)), Vector((0, -1, 0))
    fuerza = max(.1, min(4.0, float(fuerza)))
    col = bpy.data.collections.get("Luces Actor")
    if col is None:
        col = bpy.data.collections.new("Luces Actor")
        s.collection.children.link(col)
    for o in list(col.objects):
        d = o.data
        bpy.data.objects.remove(o)
        if d.users == 0:
            bpy.data.lights.remove(d)
    vieja = bpy.data.objects.get("Light")  # la luz con que Blender empieza
    if vieja is not None and vieja.type == "LIGHT":
        vieja.hide_render = True
        try:
            vieja.hide_set(True)
        except RuntimeError:
            pass
    color, amb, lista = LUCES[ambiente]
    R = Vector((0, -1, 0)).rotation_difference(f).to_matrix()
    for i, (pos, tam, w, c) in enumerate(lista):
        d = bpy.data.lights.new("Luz Actor %d" % (i + 1), "AREA")
        d.energy, d.size, d.color = w * fuerza, tam, c
        o = bpy.data.objects.new(d.name, d)
        col.objects.link(o)
        o.location = cen + R @ Vector(pos)
        o.rotation_euler = (o.location - (cen + Vector((0, 0, 1.1)))).to_track_quat("Z", "Y").to_euler()
    w = bpy.data.worlds.get("Mundo Actor")
    if w is None:
        w = bpy.data.worlds.new("Mundo Actor")
    if s.world is not None and s.world != w:
        s.world.use_fake_user = True
    s.world = w
    if w.node_tree is None:
        w.use_nodes = True
    n = next((x for x in w.node_tree.nodes if x.type == "BACKGROUND"), None)
    if n is not None:
        n.inputs[0].default_value, n.inputs[1].default_value = (*color, 1), amb * fuerza
    k = vivo.contexto_3d()
    if k and VER_LUCES:
        k["space_data"].shading.type = "RENDERED"
    return {"ambiente": ambiente, "luces": len(lista)}


# ---------------------------------------------------------------- poses y gestos
def _pose_lista(rig):
    """Deja al personaje quieto para poder tocarle la pose (y suelta su animación)."""
    V = vivo.V
    if V.abierto and V.nombre == rig.name and V.modo == "vivo":
        V.modo, V.meta = "quieto", None
        vivo.mandar_estado()
    for b in rig.pose.bones:
        if b.rotation_mode != "QUATERNION":
            b.rotation_mode = "QUATERNION"


def _recordar(rig):
    V = vivo.V
    if V.nombre == rig.name:
        V.q = None  # la próxima lectura parte de lo que hay ahora


def girar_parte(parte, adelante=0.0, lado=0.0, torsion=0.0, personaje=""):
    """Gira una parte del cuerpo desde como está. adelante: grados hacia el frente del personaje; lado: grados
    hacia su izquierda; torsion: sobre su propio eje."""
    rig = rig_de(personaje)
    if parte not in PARTES:
        raise ValueError("Partes: " + ", ".join(PARTES))
    m = nucleo.reconocer(rig)
    k = m.get(PARTES[parte])
    if not k:
        raise ValueError("Este personaje no tiene «%s»." % parte)
    nombres = k if isinstance(k, list) else [k]
    _pose_lista(rig)
    f = rig.matrix_world.to_3x3().normalized().transposed() @ frente_de(rig)
    izq = Vector((0, 0, 1)).cross(f)
    n = len(nombres)
    for nom in nombres:
        actualizar()
        b = rig.pose.bones[nom]
        M = b.matrix.copy()
        eje = (M.to_3x3() @ Vector((0, 1, 0))).normalized()
        # Adelante: el extremo libre va hacia el frente (para lo que cuelga y para lo que se levanta).
        sg = 1 if eje.z < 0 else -1
        R = Quaternion(izq, math.radians(-adelante * sg / n)) @ Quaternion(f, math.radians(lado * sg / n))
        R = R.to_matrix() @ Quaternion(eje, math.radians(torsion / n)).to_matrix()
        N = (R @ M.to_3x3()).to_4x4()
        N.translation = M.translation
        b.matrix = N
    actualizar()
    _recordar(rig)
    vivo.redibujar()


def reposo(personaje=""):
    rig = rig_de(personaje)
    _pose_lista(rig)
    for b in rig.pose.bones:
        b.matrix_basis = Matrix.Identity(4)
    nucleo.Esqueleto(rig).poner_gestos(np.zeros(52, np.float32))
    _recordar(rig)
    vivo.redibujar()


def gesto(emocion="", gestos=None, fuerza=1.0, sumar=False, personaje=""):
    """Una emoción lista o gestos sueltos (los 52 nombres de ARKit, de 0 a 1)."""
    rig = rig_de(personaje)
    esq = nucleo.Esqueleto(rig)
    if not esq.claves:
        raise ValueError("Este personaje no tiene gestos en la cara.")
    v = np.zeros(52, np.float32)
    if sumar:
        sk, idx = esq.claves[0]
        for j, g in enumerate(idx):
            if g >= 0:
                v[g] = sk.key_blocks[j].value
    if emocion:
        if emocion not in EMOCIONES:
            raise ValueError("Emociones: " + ", ".join(EMOCIONES))
        for k, x in EMOCIONES[emocion].items():
            v[nucleo.N_GESTOS[k]] = x * fuerza
    malos = []
    for k, x in (gestos or {}).items():
        if k in nucleo.N_GESTOS:
            v[nucleo.N_GESTOS[k]] = float(x)
        else:
            malos.append(k)
    V = vivo.V
    if V.abierto and V.nombre == rig.name and V.modo == "vivo":
        _pose_lista(rig)
    for sk, _ in esq.claves:
        if sk.animation_data is not None and sk.animation_data.action is not None:
            sk.animation_data.action.use_fake_user = True
            sk.animation_data.action = None
    esq.poner_gestos(np.clip(v, 0, 1))
    _recordar(rig)
    vivo.redibujar()
    return {"no_existen": malos} if malos else {}


def mirar_a(personaje, otro="", camara_=False):
    """Gira al personaje (de pie, sobre su sitio) hacia otro personaje o hacia la cámara."""
    rig = rig_de(personaje)
    s = vivo.escena()
    if camara_ or not otro:
        if s.camera is None:
            raise ValueError("No hay cámara.")
        meta = s.camera.matrix_world.translation
    else:
        meta = rig_de(otro).matrix_world.translation
    d = meta - rig.matrix_world.translation
    if Vector((d.x, d.y)).length > .01:
        girar_hacia(rig, math.atan2(d.x, -d.y))


def girar_hacia(rig, ang):
    rig.rotation_mode = "XYZ"
    rig.rotation_euler = (0, 0, ang)
    vivo.redibujar()


# ---------------------------------------------------------------- qué hay
def describir():
    s = vivo.escena()
    V = vivo.V
    per = []
    for n in vivo.personajes():
        o = bpy.data.objects[n]
        ad = o.animation_data
        per.append({"nombre": n, "lugar": [round(x, 2) for x in o.matrix_world.translation], "giro": round(math.degrees(o.rotation_euler.z)),
                    "toma_puesta": ad.action.name if ad is not None and ad.action is not None else None, "escondido": o.hide_get()})
    otros = [{"nombre": o.name, "tipo": o.type, "lugar": [round(x, 2) for x in o.matrix_world.translation]} for o in s.objects
             if o.type in {"MESH", "LIGHT", "CAMERA", "EMPTY", "CURVE", "FONT"} and o.parent is None and not o.hide_get()]
    return {
        "personajes": per, "actuando": V.nombre if V.abierto else None, "modo": V.modo if V.abierto else "cerrado",
        "poses": [a.name for a in vivo.guardadas("pose")], "tomas": [
            {"nombre": a.name, "segundos": round((a.frame_range[1] - a.frame_range[0]) / (s.render.fps / s.render.fps_base), 1)} for a in vivo.guardadas("toma")],
        "camara": s.camera.name if s.camera else None, "cuadro": s.frame_current, "cuadros": [s.frame_start, s.frame_end],
        "cuadros_por_segundo": round(s.render.fps / s.render.fps_base, 2), "tamano": [s.render.resolution_x, s.render.resolution_y],
        "otros_objetos": otros[:40]}
