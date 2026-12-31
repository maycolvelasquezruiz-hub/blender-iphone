# SPDX-License-Identifier: GPL-2.0-or-later
"""Cámara, luces, poses y gestos con palabras simples: lo usan la IA y los botones."""
import math

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

from . import lib, nucleo, vivo
from .fotos import FORMATOS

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
    "serio": {**_LR("browDown", .22), "mouthPressLeft": .26, "mouthPressRight": .2, **_LR("eyeSquint", .1)},
    "preocupado": {"browInnerUp": .72, **_LR("browDown", .18), "mouthFrownLeft": .34, "mouthFrownRight": .26, **_LR("mouthPress", .2), **_LR("eyeWide", .14)},
    "nervioso": {"browInnerUp": .5, **_LR("eyeWide", .32), "mouthStretchLeft": .34, "mouthStretchRight": .2, "mouthPressRight": .3, "mouthRollLower": .22},
    "avergonzado": {"browInnerUp": .46, **_LR("eyeLookDown", .55), **_LR("eyeBlink", .16), "mouthSmileLeft": .24, "mouthSmileRight": .1, **_LR("mouthPress", .22), **_LR("cheekSquint", .2)},
    "timido": {"browInnerUp": .34, **_LR("eyeLookDown", .4), **_LR("eyeBlink", .12), "mouthSmileLeft": .26, "mouthSmileRight": .18, "mouthRollLower": .22},
    "coqueto": {"mouthSmileLeft": .46, "mouthSmileRight": .28, **_LR("eyeSquint", .28), **_LR("eyeBlink", .12), "browOuterUpLeft": .32, "browOuterUpRight": .16, "mouthPucker": .08},
    "tentado": {"mouthRollLower": .58, "mouthSmileLeft": .24, "mouthSmileRight": .14, **_LR("eyeSquint", .24), "browInnerUp": .3, **_LR("eyeBlink", .1)},
    "tierno": {"mouthSmileLeft": .36, "mouthSmileRight": .32, "browInnerUp": .5, **_LR("eyeSquint", .16), **_LR("cheekSquint", .2)},
    "malicioso": {"mouthSmileLeft": .62, "mouthSmileRight": .34, "browDownLeft": .42, "browDownRight": .5, **_LR("eyeSquint", .36)},
    "risa": {**_LR("mouthSmile", .95), "jawOpen": .48, **_LR("cheekSquint", .9), **_LR("eyeSquint", .72), **_LR("eyeBlink", .32), **_LR("mouthUpperUp", .4), "browInnerUp": .2},
    "orgulloso": {"mouthSmileLeft": .32, "mouthSmileRight": .26, **_LR("mouthPress", .2), **_LR("eyeBlink", .14), **_LR("browOuterUp", .2), "jawForward": .14},
    "decepcionado": {"browInnerUp": .42, "mouthFrownLeft": .42, "mouthFrownRight": .5, **_LR("eyeLookDown", .34), **_LR("eyeBlink", .16), **_LR("mouthPress", .26)},
    "cansado": {"eyeBlinkLeft": .42, "eyeBlinkRight": .46, "browInnerUp": .22, **_LR("mouthFrown", .2), "jawOpen": .05},
    "aburrido": {**_LR("eyeBlink", .34), "mouthLeft": .22, "mouthFrownLeft": .16, "mouthFrownRight": .28, **_LR("browDown", .1)},
    "confundido": {"browDownLeft": .52, "browOuterUpRight": .5, "browInnerUp": .2, "eyeSquintLeft": .32, "mouthFrownLeft": .22, "mouthPucker": .16, "mouthRight": .12},
    "desconfiado": {"browDownLeft": .5, "browDownRight": .4, "eyeSquintLeft": .6, "eyeSquintRight": .5, "mouthPressLeft": .32, "mouthFrownRight": .2},
    "concentrado": {**_LR("browDown", .4), **_LR("eyeSquint", .3), **_LR("mouthPress", .28), "mouthRollLower": .18},
    "desprecio": {"mouthSmileRight": .38, "mouthPressLeft": .24, "noseSneerRight": .42, "noseSneerLeft": .15, "browOuterUpLeft": .32, **_LR("eyeSquint", .3), **_LR("eyeBlink", .1)},
    "sorpresa_leve": {"browInnerUp": .46, **_LR("browOuterUp", .42), **_LR("eyeWide", .36), "jawOpen": .14},
    "shock": {**_LR("eyeWide", 1.0), "browInnerUp": .8, **_LR("browOuterUp", .7), "jawOpen": .62},
    "dolor": {**_LR("browDown", .7), "browInnerUp": .42, **_LR("eyeSquint", .85), **_LR("eyeBlink", .4), **_LR("mouthStretch", .58), "jawOpen": .14, **_LR("noseSneer", .4)},
    "gritando": {"jawOpen": .95, **_LR("browDown", .8), **_LR("noseSneer", .6), **_LR("eyeSquint", .5), **_LR("mouthUpperUp", .5), **_LR("mouthLowerDown", .6), **_LR("mouthStretch", .36)},
    "relajado": {**_LR("eyeBlink", .28), "mouthSmileLeft": .14, "mouthSmileRight": .1, "jawOpen": .03},
    "ojos_cerrados": {**_LR("eyeBlink", 1.0), "mouthSmileLeft": .06},
    "beso": {"mouthPucker": .72, **_LR("eyeBlink", .86), "browInnerUp": .15, "mouthFunnel": .08},
}
OTRAS_CARAS = {  # otras maneras de decir lo mismo
    "feliz": "alegre contento sonriendo sonrisa sonreir encantado euforico", "sonrisa_leve": "sonriente sonrisa_suave sonrisa_ligera amable satisfecho", "triste": "melancolico apenado desanimado afligido dolido",
    "enojado": "molesto furioso enfadado rabia ira colerico enojo indignado", "sorprendido": "asombrado sorpresa impresionado", "miedo": "asustado aterrado temor panico aterrorizado", "pensativo": "reflexivo pensando dudoso ensimismado",
    "seductor": "sexy sensual provocativo seduciendo insinuante", "coqueto": "coqueteando picaro jugueton", "tentado": "deseo deseoso excitado con_deseo", "llanto": "llorando lloroso llorar", "serio": "frio distante firme inexpresivo",
    "preocupado": "angustiado inquieto preocupacion", "nervioso": "ansioso tenso incomodo", "avergonzado": "verguenza apenada ruborizado", "tierno": "dulce carinoso enamorado ternura", "malicioso": "malvado maldad siniestro", "risa": "riendo carcajada riendose",
    "cansado": "agotado somnoliento sueno con_sueno", "confundido": "desconcertado perplejo", "desconfiado": "sospecha suspicaz receloso celoso", "desprecio": "despectivo burla burlon sarcastico ironico", "gritando": "gritar grito", "dolor": "adolorido sufriendo",
    "relajado": "tranquilo calmado sereno", "beso": "besando besar", "ojos_cerrados": "dormido durmiendo", "shock": "impactado en_shock", "neutral": "normal nada sin_expresion", "orgulloso": "arrogante altivo soberbio",
    "concentrado": "decidido determinado atento resuelto enfocado", "decepcionado": "resignado frustrado derrotado desilusionado arrepentido culpable", "sorpresa_leve": "curioso intrigado interesado extranado", "asco": "asqueado repugnancia",
    "aburrido": "indiferente fastidiado harto",
}


def cara_lista(nombre):
    """El nombre exacto de una emoción aunque la digan de otra forma: «pensativa», «llorando», «muy feliz»."""
    from .ficha import llano
    t = llano(nombre).strip().replace(" ", "_")
    for x in (t, t[:-1] + "o" if t.endswith("a") else t, t.replace("muy_", "").replace("un_poco_", "").replace("algo_", "")):
        x = x[:-1] + "o" if x.endswith("a") and x not in EMOCIONES and x[:-1] + "o" in EMOCIONES else x
        if x in EMOCIONES:
            return x
        for k, v in OTRAS_CARAS.items():
            if x in v.split() or x[:-1] + "o" in v.split():
                return k
    for k in EMOCIONES:                                   # «triste y cansada»: la primera que se reconozca
        if k in t or (k.endswith("o") and k[:-1] + "a" in t):
            return k
    raise ValueError("Emociones: %s. O usa «gestos» con los nombres de ARKit." % ", ".join(EMOCIONES))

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
ENCUADRES = {"cara": (70, 1.0), "primer_plano": (60, 1.04), "medio_cuerpo": (50, 1.05), "cuerpo_entero": (42, 1.08), "general": (32, 1.5)}  # lente, aire
_ultima = {"cam": "", "donde": None, "pedido": None}  # la cámara que se puso aquí, para acomodarla a otra forma de imagen


def _a_quienes(personaje):
    """Los personajes que tienen que salir: uno, varios nombrados juntos, o «todos»."""
    t = str(personaje or "").strip().lower()
    vis = [bpy.data.objects[n] for n in vivo.personajes() if not bpy.data.objects[n].hide_get()]
    if t in ("todos", "ambos", "los dos", "las dos", "*") and vis:
        return vis
    varios = [o for o in vis if o.name.lower() in t]
    return varios if len(varios) > 1 else [rig_de(personaje)]


def _momentos(rigs, toda_la_toma):
    """Dónde está el cuerpo de cada uno: ahora, o a lo largo de la animación que tienen puesta."""
    s = vivo.escena()
    acc = [r.animation_data.action.frame_range for r in rigs if r.animation_data is not None and r.animation_data.action is not None]
    f0, f1 = (min(a[0] for a in acc), max(a[1] for a in acc)) if acc else (0, 0)
    ahora = [puntos(r) for r in rigs]
    if not toda_la_toma or f1 - f0 < 3:
        return [ahora]
    antes = (s.frame_current, s.frame_subframe)
    n = int(max(8, min(24, (f1 - f0) / (s.render.fps / s.render.fps_base) * 2)))
    out = []
    for i in range(n + 1):
        s.frame_set(int(round(f0 + (f1 - f0) * i / n)))
        out.append([puntos(r) for r in rigs])
    s.frame_set(antes[0], subframe=antes[1])
    return [ahora] + out


def _debe_caber(p, encuadre, esc):
    """(punto, cuánto a los lados, cuánto arriba, cuánto abajo) de lo que no se puede cortar."""
    cab, cor = p["cabeza"], p["coronilla"]
    if encuadre == "cara":
        return [(cab.lerp(cor, .45), .15 * esc, .16 * esc, .16 * esc)]
    if encuadre == "primer_plano":
        return [(cab, .17 * esc, 0, .27 * esc), (cor, .14 * esc, .07 * esc, 0)]
    corte = p["pelvis"].z - .05 * esc if encuadre == "medio_cuerpo" else -1e9
    out = []
    for k, v in p.items():
        if v.z < corte or (corte > -1e9 and k[:4] in ("mano", "ante") and v.z > cor.z + .35 * esc):
            continue  # de medio cuerpo, un brazo muy en alto puede salirse
        r = (.2, .2, .2) if k[:4] == "mano" else (.15, .08, 0) if k == "coronilla" else (.14, .05, .14) if k[:3] == "pie" else (.12, .05, .05)
        out.append((v, r[0] * esc, r[1] * esc, min(r[2] * esc, max(0, v.z - corte))))
    return out


def _calzar(pts, dd, tv, th):
    """El centro y la distancia de la cámara (hacia dd) para que quepa todo, lo más cerca posible."""
    der = Vector((-dd.y, dd.x, 0)).normalized()
    arr = der.cross(-dd)
    ref = sum((p[0] for p in pts), Vector()) / len(pts)
    A = B = A2 = B2 = -1e9
    for v, lado, arriba, abajo in pts:
        x = v - ref
        a, b, z = x.dot(der), x.dot(arr), x.dot(dd)
        A, A2 = max(A, a + lado + z * th), max(A2, lado - a + z * th)
        B, B2 = max(B, b + arriba + z * tv), max(B2, abajo - b + z * tv)
    return ref + der * (A - A2) / 2 + arr * (B - B2) / 2, max((A + A2) / 2 / th, (B + B2) / 2 / tv)


def camara(encuadre="medio_cuerpo", lado=0.0, altura=0.0, lente=None, personaje="", desenfoque=False, ver=True, formato="",
           toda_la_toma=True, recordar=True):
    """Pone la cámara. lado: grados alrededor (0 de frente, 90 a su izquierda, 180 detrás). altura: grados
    hacia arriba (30 lo mira desde arriba, -20 desde abajo). Si el personaje tiene una toma puesta, cabe todo
    lo que hace en ella."""
    if encuadre not in ENCUADRES:
        raise ValueError("Encuadres: " + ", ".join(ENCUADRES))
    pedido = dict(encuadre=encuadre, lado=lado, altura=altura, lente=lente, personaje=personaje, desenfoque=desenfoque)
    rigs = _a_quienes(personaje)
    s, V = vivo.escena(), vivo.V
    r = s.render
    if formato:
        if formato not in FORMATOS:
            raise ValueError("Formas: " + ", ".join(FORMATOS))
        w, h = FORMATOS[formato]
        r.resolution_x, r.resolution_y, r.resolution_percentage = int(w * 1.5), int(h * 1.5), 100
    lente, aire = float(lente or ENCUADRES[encuadre][0]), ENCUADRES[encuadre][1]
    asp = r.resolution_x * r.pixel_aspect_x / max(1, r.resolution_y * r.pixel_aspect_y)
    tv = 18 / lente / (asp if asp > 1 else 1)          # tangente de medio ángulo, en vertical
    th = 18 / lente * (1 if asp > 1 else asp)
    # De frente a él; entre varios que no miran al mismo lado, de costado a la línea que los une.
    f = sum((frente_de(o) for o in rigs), Vector())
    if len(rigs) > 1 and f.length < .9 * len(rigs):
        x = rigs[-1].matrix_world.translation - rigs[0].matrix_world.translation
        f = Vector((-x.y, x.x, 0))
        f = -f if f.y > 0 else f
    f = f.normalized() if f.length > 1e-3 else Vector((0, -1, 0))
    a, h = math.radians(lado), math.radians(max(-60, min(80, altura)))
    d = Vector((f.x * math.cos(a) - f.y * math.sin(a), f.x * math.sin(a) + f.y * math.cos(a), 0))
    dd = (d * math.cos(h) + Vector((0, 0, math.sin(h)))).normalized()
    escala = [o.matrix_world.to_scale().z for o in rigs]
    mom = _momentos(rigs, toda_la_toma)
    junta = lambda ms: [x for m in ms for p, e in zip(m, escala) for x in _debe_caber(p, encuadre, e)]
    pts = junta(mom)
    if toda_la_toma and V.abierto and V.modo in ("vivo", "grabando"):  # se está moviendo: sitio para que se estire
        for o, p, e in zip(rigs, mom[0], escala):
            if o.name == V.nombre and encuadre in ("cuerpo_entero", "general", "medio_cuerpo"):
                c, piso = p["pelvis"], min(v.z for v in p.values())
                alto = max(b.tail_local.z for b in o.data.bones) * e
                pts.append((Vector((c.x, c.y, piso + alto)), .5 * e, .08 * e, 0) if encuadre != "medio_cuerpo" else (c + Vector((0, 0, .3 * e)), .42 * e, 0, 0))
    cen, dist = _calzar(pts, dd, tv, th)
    if encuadre in ("cara", "primer_plano"):  # si camina mucho, manda lo cerca que se pidió
        dist = min(dist, 1.9 * _calzar(junta(mom[:1]), dd, tv, th)[1])
    dist *= aire
    cam = s.camera
    if cam is None or cam.type != "CAMERA":
        cam = bpy.data.objects.new("Cámara Actor", bpy.data.cameras.new("Cámara Actor"))
        s.collection.objects.link(cam)
        s.camera = cam
    piso = min(v.z for p in mom[0] for v in p.values())
    cam.location = cen + dd * dist
    cam.location.z = max(cam.location.z, piso + .05)
    cam.rotation_mode = "XYZ"
    cam.rotation_euler = (cam.location - cen).to_track_quat("Z", "Y").to_euler()
    c = cam.data
    c.type, c.lens, c.shift_x, c.shift_y, c.sensor_fit, c.sensor_width = "PERSP", lente, 0, 0, "AUTO", 36
    c.dof.use_dof = bool(desenfoque)
    if desenfoque:
        ojos = mom[0][0]["cabeza"].lerp(mom[0][0]["coronilla"], .45)
        c.dof.focus_object, c.dof.focus_distance = None, (cam.location - ojos).length
        c.dof.aperture_fstop = 1.8
    if recordar:
        _ultima.update(cam=cam.name, donde=(cam.location.copy(), cam.rotation_euler.copy(), lente), pedido=pedido)
    if ver:
        k = vivo.contexto_3d()
        if k:
            k["space_data"].region_3d.view_perspective = "CAMERA"
            vivo.acomodar_camara()
            vivo.redibujar()
    return {"camara": cam.name, "distancia_m": round(dist, 2), "lente_mm": lente}


def formato_actual():
    """La forma de imagen más parecida a la que tiene la escena."""
    r = vivo.escena().render
    a = r.resolution_x * r.pixel_aspect_x / max(1, r.resolution_y * r.pixel_aspect_y)
    return min(FORMATOS, key=lambda k: abs(math.log(a * FORMATOS[k][1] / FORMATOS[k][0])))


def para_formato(formato):
    """Si la cámara sigue donde se puso aquí y se pide una imagen de otra forma, se acomoda a esa forma."""
    s, U = vivo.escena(), _ultima
    cam = s.camera
    if formato == formato_actual() or cam is None or U["pedido"] is None or cam.name != U["cam"]:
        return
    l, e, lente = U["donde"]
    if (cam.location - l).length < 1e-3 and abs(cam.data.lens - lente) < .01 and max(abs(x - y) for x, y in zip(cam.rotation_euler, e)) < 1e-3:
        en_camara = vivo.contexto_3d()["space_data"].region_3d.view_perspective == "CAMERA"
        camara(formato=formato, ver=en_camara, **U["pedido"])


class Encuadrada:
    """Mientras sale una foto o una toma. Desde la vista de actuar, donde el personaje queda a un lado para dejar
    sitio a los botones, se mira por una cámara de paso que lo centra. Si la cámara la puso la IA, se acomoda a la
    forma pedida. Si la persona movió la vista a su gusto, sale tal como la dejó."""

    def __init__(self, formato="", toma=False):
        self.formato, self.toma, self.antes = formato or formato_actual(), toma, None

    def __enter__(self):
        if not vivo.vista_mia() or not vivo.personajes():
            para_formato(self.formato)
            return self
        s = vivo.escena()
        v = vivo.contexto_3d()["space_data"].region_3d
        r = s.render
        cam = bpy.data.objects.new("Cámara de paso", bpy.data.cameras.new("Cámara de paso"))
        # Solo nombres: entre cuadro y cuadro de una toma los objetos pueden cambiar por dentro.
        self.antes = (cam.name, s.camera.name if s.camera else "", (r.resolution_x, r.resolution_y, r.resolution_percentage),
                      (v.view_rotation.copy(), v.view_location.copy(), v.view_distance))
        s.collection.objects.link(cam)
        s.camera = cam
        try:
            camara({"cuerpo": "cuerpo_entero", "medio": "medio_cuerpo", "cara": "primer_plano"}[vivo.V.zona], formato=self.formato,
                   personaje="todos" if self.juntos() else "", toda_la_toma=self.toma, recordar=False)
        except Exception:
            self.__exit__()
            raise
        return self

    @staticmethod
    def juntos():
        """Hay más de un personaje a la vista y están cerca: salen todos."""
        p = [bpy.data.objects[n].matrix_world.translation for n in vivo.personajes() if not bpy.data.objects[n].hide_get()]
        return len(p) > 1 and max((a - b).length for a in p for b in p) < 3

    def __exit__(self, *_):
        if self.antes is None:
            return
        (paso, cam, (x, y, p), (q, l, d)), self.antes = self.antes, None
        s, o = vivo.escena(), bpy.data.objects
        s.camera = o.get(cam) if cam else None
        s.render.resolution_x, s.render.resolution_y, s.render.resolution_percentage = x, y, p
        if o.get(paso) is not None:
            datos = o[paso].data
            o.remove(o[paso])
            bpy.data.cameras.remove(datos)
        c = vivo.contexto_3d()
        if c:
            v = c["space_data"].region_3d
            v.view_perspective = "PERSP"
            v.view_rotation, v.view_location, v.view_distance = q, l, d
        vivo.redibujar()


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
    d = {"ambiente": ambiente, "luces": len(lista)}
    if not ver_luces():
        d["nota"] = "La vista de este iPhone no muestra las luces. Dilo, y describe la luz al pedir la foto realista."
    return d


def ver_luces():
    """La vista pasa a mostrar las luces. En algún iPhone eso podría cerrar Blender: por eso se deja una nota
    mientras se prueba, y si se cerró, la próxima vez la opción aparece apagada (se puede volver a prender)."""
    k = vivo.contexto_3d()
    if not k or not VER_LUCES or not lib.ajustes().get("ver_luces", True):
        return False
    if k["space_data"].shading.type != "RENDERED":
        lib.probando("luces")
        k["space_data"].shading.type = "RENDERED"
    return True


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
        for k, x in EMOCIONES[cara_lista(emocion)].items():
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
