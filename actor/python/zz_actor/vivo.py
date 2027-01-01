# SPDX-License-Identifier: GPL-2.0-or-later
"""En vivo: lo que lee la cámara mueve al personaje, y se guardan poses y tomas.

Todo corre en el hilo principal de Blender, en un temporizador: atiende los botones, toma la lectura más
nueva, calcula los huesos y los escribe. Entre lectura y lectura el personaje se acerca suavemente a la
última, así el movimiento se ve continuo aunque la cámara lea menos veces por segundo que la pantalla.
"""
import collections
import math
import os
import time
import traceback

import bpy
import numpy as np
from mathutils import Vector

from . import lib, nucleo

INCLUIDOS = (("Damian", "Damián"), ("Sondra", "Sondra"))


class Vivo:
    def __init__(self):
        self.abierto = False
        self.modo = "vivo"            # vivo: te copia | quieto: congelado | grabando
        self.nombre = ""
        self.esq = None
        self.actor = nucleo.Actor()
        self.cuadro = 0
        self.historia = collections.deque(maxlen=48)
        self.toma = []
        self.por = ""                 # cómo se terminó la toma
        self.meta = self.q = self.loc = self.cara = None
        self.t = 0.0
        self.calibrando = False
        self.pendiente = None         # trabajo largo para la próxima vuelta (después de mostrar el aviso)
        self.suya = {}                # la animación que ya tenía el personaje, para devolvérsela
        self.fallas = 0
        self.cara_reves = False
        self.zona = "cuerpo"          # qué parte del personaje se ve al actuar
        self.vista = None             # cómo dejó la vista encuadrar(), para saber si la persona la movió
        self.chat = False             # el chat de la IA está abierto
        self.marco = None             # lo mismo con el cuadro de la cámara (acercamiento y corrimiento), y cómo estaba antes
        self.marco_antes = (0.0, 0.0, 0.0)
        self.adornos = None           # lo que se escondió de la vista mientras se actúa, para devolverlo
        self.por_volver = False


V = Vivo()


# ---------------------------------------------------------------- contexto
def ventana():
    for w in bpy.context.window_manager.windows:
        if w.screen is not None:
            return w
    return None


def escena():
    w = ventana()
    return w.scene if w is not None else bpy.context.scene


def contexto_3d():
    """Ventana, área y región de una vista 3D, para temp_override."""
    for w in bpy.context.window_manager.windows:
        for a in (w.screen.areas if w.screen else ()):
            if a.type == "VIEW_3D":
                r = next((r for r in a.regions if r.type == "WINDOW"), None)
                return {"window": w, "screen": w.screen, "area": a, "region": r, "space_data": a.spaces.active}
    return {}


def redibujar():
    for w in bpy.context.window_manager.windows:
        for a in (w.screen.areas if w.screen else ()):
            if a.type == "VIEW_3D":
                a.tag_redraw()


def deshacer_hasta_aqui(nombre):
    """Un paso nuevo en el historial de deshacer."""
    try:
        w = ventana()
        if w is None:
            return
        with bpy.context.temp_override(window=w):
            bpy.ops.ed.undo_push(message=nombre)
    except RuntimeError:
        pass


def reproduciendo():
    w = ventana()
    return w is not None and w.screen.is_animation_playing


def reproducir(si=True, desde=None):
    w = ventana()
    if w is None:
        return
    if desde is not None:
        escena().frame_set(desde)
    if w.screen.is_animation_playing != si:
        c = contexto_3d()
        c.pop("space_data", None)
        try:
            with bpy.context.temp_override(**(c or {"window": w})):
                bpy.ops.screen.animation_play() if si else bpy.ops.screen.animation_cancel(restore_frame=False)
        except RuntimeError as e:
            print("Modo Actor: reproducir:", e)


# ---------------------------------------------------------------- personajes
def personajes():
    s = escena()
    return [o.name for o in s.objects if o.type == "ARMATURE" and nucleo.sirve(o)] if s else []


def objeto(nombre=None):
    o = bpy.data.objects.get(nombre or V.nombre)
    return o if o is not None and o.type == "ARMATURE" else None


def asegurar():
    """El esqueleto listo para moverse (después de «deshacer» hay que volver a tomarlo)."""
    rig = objeto()
    if rig is None:
        hay = personajes()
        if not hay:
            V.esq = None
            return False
        elegir(hay[0], avisar=False)
        rig = objeto()
    try:
        bien = V.esq is not None and V.esq.rig == rig and all(len(sk.key_blocks) == len(i) for sk, i in V.esq.claves)
    except ReferenceError:
        bien = False
    if not bien:
        V.esq = nucleo.Esqueleto(rig)
        V.actor.esq = V.esq
        V.q = None
    return True


def elegir(nombre, avisar=True):
    if nombre == V.nombre and V.esq is not None:
        return
    if V.modo == "grabando":
        terminar_toma()
    if V.abierto:
        devolver_animacion()
    V.nombre, V.esq, V.q, V.meta = nombre, None, None, None
    V.actor.reiniciar_suavizado()
    if V.abierto and asegurar():
        soltar_animacion()
    if avisar:
        mandar_estado()


def traer(cual):
    """Trae un personaje incluido a la escena abierta."""
    ruta = os.path.join(lib.AQUI, "personajes.blend")
    titulo = dict(INCLUIDOS).get(cual)
    if titulo is None or not os.path.exists(ruta):
        lib.decir(que="aviso", texto="No encontré a ese personaje.")
        return None
    otros = personajes()
    with bpy.data.libraries.load(ruta, link=False) as (de, a):
        a.collections = [c for c in de.collections if c == cual]
    col = a.collections[0]
    s = escena()
    s.collection.children.link(col)
    col.name = titulo
    rig = next(o for o in col.objects if o.type == "ARMATURE")
    rig.name = titulo
    if otros:  # al lado de los que ya están
        ys = [bpy.data.objects[n].matrix_world.translation for n in otros]
        rig.location.x = max(p.x for p in ys) + .9
        rig.location.y = ys[0].y
    esconder_cubo()
    vista_con_texturas()
    ventana().view_layer.update() if ventana() else None
    elegir(rig.name, avisar=False)
    encuadrar(rig, "cuerpo")
    deshacer_hasta_aqui("Modo Actor: traer a " + titulo)
    mandar_estado()
    lib.decir(que="aviso", texto="%s está listo. Toca Calibrar y párate derecho." % rig.name if titulo == "Damián" else
              "%s está lista. Toca Calibrar y párate derecho." % rig.name)
    return rig


def esconder_cubo():
    """El cubo con que Blender empieza tapa al personaje: se esconde (no se borra)."""
    o = bpy.data.objects.get("Cube") or bpy.data.objects.get("Cubo")
    if o is not None and o.type == "MESH" and len(o.data.vertices) == 8 and o.location.length < .01 and not o.modifiers:
        try:
            o.hide_set(True)
            o.hide_render = True
        except RuntimeError:
            pass


def vista_con_texturas():
    c = contexto_3d()
    if c and c["space_data"].shading.type == "SOLID":
        c["space_data"].shading.color_type = "TEXTURE"


# Dónde se para el personaje en la pantalla (a lo ancho, cabeza, pies; de 0 a 1): a la derecha de la ventanita de la
# cámara, con la cabeza en el hueco que dejan los botones de la app y los pies encima de la barra del Modo Actor.
SITIO = (.65, .105, .8)
SITIO_CHAT = (.32, .235, .8)  # con el chat de la IA abierto la ventanita se esconde: el centro de lo que queda libre
# Mirando por la cámara, en qué hueco entra su cuadro completo (izquierda, arriba, derecha, abajo).
HUECO = (.4, .115, .985, .8)
HUECO_CHAT = (.075, .235, .562, .8)
ZONAS = {"cuerpo": (0, 1.0), "medio": (.47, 1.0), "cara": (.79, 1.0)}


def encuadrar(rig=None, zona=None):
    """Pone la vista de frente al personaje, donde los botones no lo tapan."""
    rig = rig or objeto()
    c = contexto_3d()
    if rig is None or not c:
        return
    V.zona = zona or V.zona
    e, r = c["space_data"], c["region"]
    r3d = e.region_3d
    M = rig.matrix_world
    alto = max((b.tail_local.z for b in rig.data.bones), default=1.7) * M.to_scale().z
    z0, z1 = alto * ZONAS[V.zona][0], alto * (ZONAS[V.zona][1] + .012)
    ancho_p, alto_p = max(a.x + a.width for a in c["screen"].areas), max(a.y + a.height for a in c["screen"].areas)
    W, H = r.width, r.height
    x, y0, y1 = .5, .08, .9
    if ancho_p > alto_p and W > .85 * ancho_p and H > .85 * alto_p:  # la vista ocupa toda la pantalla, de lado
        x, y0, y1 = SITIO_CHAT if V.chat else SITIO
        if V.zona == "cara":
            y0 = SITIO_CHAT[1]
        x, y0, y1 = (x * ancho_p - r.x) / W, 1 - ((1 - y0) * alto_p - r.y) / H, 1 - ((1 - y1) * alto_p - r.y) / H
    se_ve = (z1 - z0) / (y1 - y0)                              # alto de lo que se ve, en metros
    dist = se_ve * (W / H if W > H else 1) * e.lens / 72       # la vista 3D usa el doble del sensor de 36 mm
    dx = (x - .5) * se_ve * W / H
    frente = M.to_3x3() @ Vector((0, -1, 0))
    frente.z = 0
    frente = frente.normalized() if frente.length > 1e-3 else Vector((0, -1, 0))
    a = math.atan2(dx, dist)  # aunque quede a un lado de la pantalla, se le mira de frente
    frente = Vector((frente.x * math.cos(a) - frente.y * math.sin(a), frente.x * math.sin(a) + frente.y * math.cos(a), .06)).normalized()
    if r3d.view_perspective != "PERSP":
        r3d.view_perspective = "PERSP"
    q = frente.to_track_quat("Z", "Y")
    r3d.view_rotation = q
    r3d.view_location = M.translation + Vector((0, 0, z1 - (.5 - y0) * se_ve)) - (q @ Vector((dx, 0, 0)))
    r3d.view_distance = dist
    V.vista = (r3d.view_rotation.copy(), r3d.view_location.copy(), r3d.view_distance)
    redibujar()


def _marco():
    v = contexto_3d()["space_data"].region_3d
    return v.view_camera_zoom, v.view_camera_offset[0], v.view_camera_offset[1]


def acomodar_camara(solo_si_es_mio=False):
    """Mirando por la cámara, deja su cuadro entero donde ni el chat ni los botones lo tapan. solo_si_es_mio: si la
    persona ya lo movió o lo acercó con los dedos, no se toca."""
    c, s = contexto_3d(), escena()
    if not c or s.camera is None or c["space_data"].region_3d.view_perspective != "CAMERA":
        return
    if solo_si_es_mio and (V.marco is None or max(abs(a - b) for a, b in zip(_marco(), V.marco)) > 1e-3):
        return
    r, v, e = c["region"], c["space_data"].region_3d, s.render
    W, H = r.width, r.height
    if min(W, H) < 50:                                          # todavía no hay pantalla
        return
    if V.marco is None:
        V.marco_antes = _marco()
    ancho_p, alto_p = max(a.x + a.width for a in c["screen"].areas), max(a.y + a.height for a in c["screen"].areas)
    x0, x1, y0, y1 = .04 * W, .96 * W, .06 * H, .94 * H         # en puntos de la vista, desde abajo
    if ancho_p > alto_p and W > .85 * ancho_p and H > .85 * alto_p:
        a, b, x, y = HUECO_CHAT if V.chat else HUECO
        x0, x1, y0, y1 = a * ancho_p - r.x, x * ancho_p - r.x, (1 - y) * alto_p - r.y, (1 - b) * alto_p - r.y
    asp = e.resolution_x * e.pixel_aspect_x / max(1, e.resolution_y * e.pixel_aspect_y)
    ancho = min(x1 - x0, (y1 - y0) * asp)
    f = max(ancho / W, ancho / asp / H)                         # cuánto ocupa el cuadro del lado que primero llega al borde
    v.view_camera_zoom = max(-30, min(600, 50 * (2 * math.sqrt(f) - math.sqrt(2))))
    v.view_camera_offset = [max(-1, min(1, (.5 - (a + b) / 2 / t) / (2 * f))) for a, b, t in ((x0, x1, W), (y0, y1, H))]
    V.marco = _marco()
    redibujar()


def soltar_camara():
    """Al salir, el cuadro de la cámara vuelve a como lo tenía la persona."""
    c = contexto_3d()
    if c and V.marco is not None and max(abs(a - b) for a, b in zip(_marco(), V.marco)) < 1e-3:
        v = c["space_data"].region_3d
        v.view_camera_zoom, v.view_camera_offset = V.marco_antes[0], V.marco_antes[1:]
    V.marco = None


ADORNOS = ("show_bones", "show_outline_selected", "show_object_origins", "show_cursor", "show_relationship_lines", "show_extras")


def vista_limpia(si=True):
    """Mientras actúas no se ven los huesos, las rayas de las luces ni el borde naranja de lo elegido; al salir vuelve todo."""
    c = contexto_3d()
    if si == (V.adornos is not None) or not c:
        return
    o = c["space_data"].overlay  # se busca cada vez: la vista guardada podría ya no existir
    if si:
        V.adornos = {k: getattr(o, k) for k in ADORNOS if hasattr(o, k)}
    antes, V.adornos = V.adornos, V.adornos if si else None
    for k, v in antes.items():
        setattr(o, k, False if si else v)


@bpy.app.handlers.persistent
def antes_de_guardar(*_):
    """El archivo se guarda con la vista normal, no con la limpia."""
    V.por_volver = V.adornos is not None
    vista_limpia(False)


@bpy.app.handlers.persistent
def despues_de_guardar(*_):
    if V.por_volver and V.abierto:
        vista_limpia()
    V.por_volver = False


@bpy.app.handlers.persistent
def tras_deshacer(*_):
    """Deshacer puede cambiar por dentro todos los objetos: se vuelven a buscar en la próxima vuelta."""
    V.esq = V.actor.esq = V.q = None


@bpy.app.handlers.persistent
def otro_archivo(*_):
    """Se abrió otro proyecto: nada de lo de antes sirve."""
    V.esq = V.q = V.meta = V.vista = V.marco = V.adornos = V.pendiente = None
    V.suya, V.toma = {}, []
    if V.abierto:
        V.modo = "vivo"
        abrir()


def vista_mia():
    """La vista sigue como la dejó encuadrar(): la persona no la movió."""
    c = contexto_3d()
    if not c or V.vista is None:
        return False
    r = c["space_data"].region_3d
    q, l, d = V.vista
    return r.view_perspective == "PERSP" and abs(r.view_rotation.dot(q)) > 1 - 1e-5 and (r.view_location - l).length < 2e-3 and abs(r.view_distance - d) < 2e-3


# ---------------------------------------------------------------- animaciones guardadas
def _datos_animables(esq):
    return [esq.rig] + [sk for sk, _ in esq.claves]


def soltar_animacion():
    """Mientras actúas, la animación que tenía el personaje no debe pelear con la cámara."""
    if V.esq is None:
        return
    V.suya = {}
    for d in _datos_animables(V.esq):
        ad = d.animation_data
        if ad is not None and ad.action is not None:
            ad.action.use_fake_user = True
            V.suya[d.name] = (ad.action.name, ad.action_slot.identifier if ad.action_slot else "")
            ad.action = None


def devolver_animacion():
    """Al salir sin haber grabado nada nuevo, el personaje recupera la animación que tenía."""
    try:
        if V.esq is None or not V.suya:
            return
        for d in _datos_animables(V.esq):
            if d.name in V.suya and (d.animation_data is None or d.animation_data.action is None):
                a = bpy.data.actions.get(V.suya[d.name][0])
                if a is not None:
                    asignar(a, d)
    except ReferenceError:
        pass
    V.suya = {}


def asignar(accion, dato):
    ad = dato.animation_data_create()
    ad.action = accion
    if ad.action_slot is None:
        for s in ad.action_suitable_slots:
            ad.action_slot = s
            break


def guardadas(tipo=None, personaje=None):
    return [a for a in bpy.data.actions if a.get("modo_actor") and (tipo is None or a["modo_actor"] == tipo)
            and (personaje is None or a.get("personaje") == personaje)]


def nueva_accion(tipo, rig, nombre=""):
    """tipo: «pose» o «toma»."""
    if not nombre:
        n = 1 + max([int(a.get("numero", 0)) for a in guardadas(tipo, rig.name)], default=0)
        nombre = "%s %d" % (tipo.capitalize(), n)
    else:
        n = 0
    a = bpy.data.actions.new("%s · %s" % (nombre, rig.name))
    a.use_fake_user = True
    a["modo_actor"], a["personaje"], a["numero"] = tipo, rig.name, n
    return a


def llenar_accion(a, esq, Q, L, F, inicio=1):
    """Escribe los cuadros en la acción: giro de cada hueso, lugar de la cadera y gestos.
    La acción queda puesta en el personaje (Blender lo pide para poder escribirla)."""
    for d in _datos_animables(esq):
        ad = d.animation_data_create()
        ad.action = a
    n = len(Q)
    co = np.empty(n * 2, np.float32)
    co[0::2] = np.arange(n) + inicio
    recta = np.full(n, 1, np.int32)  # de punto a punto, sin inventar curvas

    def curva(dato, ruta, i, v, grupo):
        f = a.fcurve_ensure_for_datablock(dato, ruta, index=i, group_name=grupo)
        f.keyframe_points.add(n)
        co[1::2] = v
        f.keyframe_points.foreach_set("co", co)
        if n > 1:
            f.keyframe_points.foreach_set("interpolation", recta)
        f.update()
    ip = esq.indice[esq.m["pelvis"]]
    for i, h in enumerate(esq.huesos):
        ruta = 'pose.bones["%s"].' % bpy.utils.escape_identifier(h)
        for j in range(4):
            curva(esq.rig, ruta + "rotation_quaternion", j, Q[:, i * 4 + j], h)
        if i == ip:
            for j in range(3):
                curva(esq.rig, ruta + "location", j, L[:, i * 3 + j], h)
    for sk, idx in esq.claves:
        for j, g in enumerate(idx):
            if g >= 0:
                k = sk.key_blocks[j]
                curva(sk, 'key_blocks["%s"].value' % bpy.utils.escape_identifier(k.name), 0, F[:, g], "Cara")
    return a


def aplicar_pose(accion, rig=None):
    """Pone una pose guardada (o el primer cuadro de una toma) en cualquier personaje con los mismos huesos."""
    rig = rig or objeto()
    esq = V.esq if V.esq is not None and rig is not None and V.nombre == rig.name and asegurar() else nucleo.Esqueleto(rig)
    q = np.tile(np.array([1, 0, 0, 0], np.float32), len(esq.huesos))
    loc = np.zeros(len(esq.huesos) * 3, np.float32)
    cara = np.zeros(len(nucleo.GESTOS), np.float32)
    for f in curvas(accion):
        v = f.evaluate(accion.frame_range[0])
        p = f.data_path
        if p.startswith("pose.bones["):
            h, prop = p[12:].split('"].', 1)
            i = esq.indice.get(h)
            if i is None:
                continue
            if prop == "rotation_quaternion":
                q[i * 4 + f.array_index] = v
            elif prop == "location":
                loc[i * 3 + f.array_index] = v
        elif p.startswith("key_blocks["):
            g = nucleo.N_GESTOS.get(p[12:].split('"]', 1)[0].replace("!ex-", ""))
            if g is not None:
                cara[g] = v
    for d in _datos_animables(esq):
        if d.animation_data is not None and d.animation_data.action is not None:
            d.animation_data.action.use_fake_user = True
            d.animation_data.action = None
    esq.escribir(q, loc)
    esq.poner_gestos(cara)
    if rig.name == V.nombre:
        V.q, V.loc, V.cara, V.meta = q.copy(), loc.copy(), cara.copy(), None
        if V.abierto:
            V.modo = "quieto"
            mandar_estado()
    redibujar()


def curvas(accion):
    for capa in accion.layers:
        for tira in capa.strips:
            for bolsa in tira.channelbags:
                yield from bolsa.fcurves


def aplicar_toma(accion, rig=None):
    """Asigna una toma guardada a su personaje y la reproduce."""
    rig = rig or objeto(accion.get("personaje"))
    if rig is None:
        raise ValueError("Ese personaje no está en la escena.")
    esq = nucleo.Esqueleto(rig)
    for d in _datos_animables(esq):
        asignar(accion, d)
    if rig.name == V.nombre and V.abierto:
        V.modo, V.meta, V.suya = "quieto", None, {}
        mandar_estado()
    ajustar_tiempo()
    reproducir(True, desde=escena().frame_start)


def ajustar_tiempo():
    """La línea de tiempo cubre la toma más larga que esté puesta."""
    s = escena()
    fin = 0
    for n in personajes():
        ad = bpy.data.objects[n].animation_data
        if ad is not None and ad.action is not None:
            fin = max(fin, int(math.ceil(ad.action.frame_range[1])))
    if fin > 1:
        s.frame_start, s.frame_end = 1, fin


# ---------------------------------------------------------------- lo que hacen los botones
def mandar_estado():
    hay = personajes()
    if V.nombre not in hay:
        V.nombre = hay[0] if hay else ""
    lib.decir(que="estado", personajes=hay, personaje=V.nombre or None, modo=V.modo if V.abierto else "cerrado",
              traer=[{"id": i, "titulo": t} for i, t in INCLUIDOS])


def poner_ajustes(a=None):
    a = a or lib.ajustes()
    x = V.actor
    x.espejo, x.usar_manos, x.usar_cara, x.caminar = bool(a["espejo"]), bool(a["manos"]), bool(a["cara"]), bool(a["caminar"])
    x.fuerza_gestos = float(a["gestos"])
    V.cara_reves = bool(a["cara_reves"])
    if a.get("atras") and "atras" in a:
        x.espejo = False  # con la cámara de atrás no hay espejo: se ve como lo filma otra persona


def abrir():
    V.abierto, V.modo, V.fallas = True, "vivo", 0
    V.cuadro, V.meta, V.q = 0, None, None
    V.chat = False
    V.historia.clear()
    poner_ajustes()
    hay = personajes()
    if V.nombre not in hay:
        activo = getattr(getattr(ventana(), "view_layer", None), "objects", None)
        activo = activo.active.name if activo is not None and activo.active is not None else ""
        V.nombre, V.esq = (activo if activo in hay else (hay[0] if hay else "")), None
    if V.nombre and asegurar():
        reproducir(False)
        soltar_animacion()
    vista_limpia()
    mandar_estado()


def cerrar():
    if V.modo == "grabando":
        terminar_toma(ya=True)
    if V.modo == "vivo":
        devolver_animacion()
        deshacer_hasta_aqui("Modo Actor")
    V.abierto = False
    V.meta = None
    soltar_camara()
    vista_limpia(False)
    redibujar()
    mandar_estado()


def calibrar():
    if not asegurar():
        lib.decir(que="aviso", texto="Primero elige un personaje.")
        return
    if V.modo != "vivo":
        seguir()
    V.actor.calibrar(1.5)
    V.calibrando = True


def tomar_pose(nombre=""):
    """Congela al personaje en tu pose y la guarda."""
    if not asegurar():
        lib.decir(que="aviso", texto="Primero elige un personaje.")
        return None
    r = None
    if V.historia:
        r = nucleo.resolver_pose(V.actor, V.esq, [l for l in V.historia if l.t > V.historia[-1].t - .5])
    if r is None:
        lib.decir(que="aviso", texto="No te vi. Ponte frente a la cámara y prueba otra vez.", voz="No te vi")
        return None
    q, loc, cara = r
    if not V.actor.usar_cara:
        cara = V.cara if V.cara is not None else np.zeros(len(nucleo.GESTOS), np.float32)
    V.modo, V.meta = "quieto", None
    V.q, V.loc, V.cara = np.array(q), np.array(loc), np.array(cara, np.float32)
    V.esq.escribir(V.q, V.loc)
    V.esq.poner_gestos(V.cara)
    a = llenar_accion(nueva_accion("pose", V.esq.rig, nombre), V.esq, V.q[None], V.loc[None], V.cara[None])
    for d in _datos_animables(V.esq):  # una pose no es animación: el personaje queda libre para retocarlo
        d.animation_data.action = None
    V.esq.escribir(V.q, V.loc)
    V.esq.poner_gestos(V.cara)
    V.suya = {}
    redibujar()
    deshacer_hasta_aqui("Modo Actor: " + a.name)
    mandar_estado()
    lib.decir(que="aviso", texto="%s guardada. Toca Seguir para volver a actuar." % a.name.split(" · ")[0], voz="Pose guardada")
    return a


def empezar_toma():
    if not asegurar():
        lib.decir(que="aviso", texto="Primero elige un personaje.")
        return
    if V.modo == "quieto":
        seguir()
    V.toma, V.modo = [], "grabando"
    # Si otro personaje ya tiene su toma, la repite mientras grabas a este: así actúas las dos partes.
    otros = [n for n in personajes() if n != V.nombre and bpy.data.objects[n].animation_data is not None
             and bpy.data.objects[n].animation_data.action is not None]
    if otros:
        s = escena()
        s.frame_start, s.frame_end = 1, max(s.frame_end, 60000)
        reproducir(True, desde=1)
    mandar_estado()


def terminar_toma(ya=False, por=""):
    """por: «boton», «voz» o nada (se acabó el tiempo): según eso sobra o no el final."""
    if V.modo != "grabando":
        return
    V.por = por
    reproducir(False)
    V.modo, V.meta = "quieto", None
    if len(V.toma) < 6 or V.toma[-1].t - V.toma[0].t < .5:
        V.modo, V.toma = "vivo", []
        ajustar_tiempo()
        mandar_estado()
        lib.decir(que="aviso", texto="La toma salió muy corta. Prueba otra vez.")
        return
    if ya:
        procesar_toma()
    else:
        mandar_estado()
        lib.decir(que="aviso", texto="Puliendo tu toma…")
        V.pendiente = procesar_toma


def procesar_toma():
    """Vuelve a calcular la toma entera, más fina que en vivo, y la guarda como animación."""
    entera, V.toma = V.toma, []
    if not entera or not asegurar():
        return
    toma = nucleo.sin_el_final(entera, V.por)
    quito = entera[-1].t - toma[-1].t
    s = escena()
    fps = s.render.fps / s.render.fps_base
    r = nucleo.resolver_toma(V.actor, V.esq, toma, fps)
    if r is None:
        V.modo = "vivo"
        mandar_estado()
        lib.decir(que="aviso", texto="No te vi en esa toma. Prueba otra vez.")
        return
    Q, L, F = r
    a = llenar_accion(nueva_accion("toma", V.esq.rig), V.esq, Q, L, F)
    V.suya = {}
    ajustar_tiempo()
    deshacer_hasta_aqui("Modo Actor: " + a.name)
    reproducir(True, desde=1)
    mandar_estado()
    lib.decir(que="aviso", texto="%s guardada: %.1f segundos%s. Toca Seguir para volver a actuar." % (
        a.name.split(" · ")[0], len(Q) / fps, " (sin el final, cuando viniste a parar)" if quito > .9 else ""), voz="Toma guardada")


def seguir():
    """Vuelve a copiarte después de una pose o una toma."""
    if V.modo == "grabando":
        return
    reproducir(False)
    V.modo, V.meta, V.q = "vivo", None, None
    V.historia.clear()
    if asegurar():
        soltar_animacion()
        V.suya = {}  # la que soltó ya quedó guardada en la lista de tomas
    mandar_estado()


# ---------------------------------------------------------------- cada vuelta
def _lectura(d):
    if V.cara_reves and d["fuente"] == 0:  # solo lo que da Face ID
        if d["cara"] is not None:
            d["cara"] = d["cara"][nucleo.ESPEJO_GESTOS]
        if d["cabeza"] is not None:
            d["cabeza"] = d["cabeza"] * np.array([[1, -1, -1], [-1, 1, 1], [-1, 1, 1]])
    return nucleo.Lectura(d["t"], d["ancho"], d["alto"], d["foco"], d["cuerpo"], d["cuerpo2d"], d["manos"], d["cara"], d["cabeza"],
                          d["gravedad"])


def paso():
    """Una vuelta con el Modo Actor abierto. Devuelve en cuántos segundos quiere la próxima."""
    if V.pendiente is not None:
        f, V.pendiente = V.pendiente, None
        f()
        return .02
    d = lib.leer(V.cuadro)
    if d is not None:
        V.cuadro = d["cuadro"]
        l = _lectura(d)
        if V.historia and l.t < V.historia[-1].t:
            V.historia.clear()
        V.historia.append(l)
    if V.modo == "quieto":
        return .04
    if not V.nombre and not personajes():
        return .2
    if d is not None and asegurar():
        if V.modo == "grabando":
            V.toma.append(l)
        V.actor.leer(l)
        r = V.actor.poner(V.esq, escribir=False)
        if r is not None and (V.actor.estado["cuerpo"] or V.actor.estado["cara"]):
            V.meta = (r[0], r[1], V.actor.cara.astype(np.float32))
        if V.calibrando and V.actor.muestras is None:
            V.calibrando = False
            if vista_mia():  # de cerca se te ve medio cuerpo: el personaje también se acerca
                encuadrar(zona=V.actor.se_ve)
            lib.decir(que="aviso", texto="Listo, ya te tengo. Muévete.", voz="Listo. Muévete")
    acercar()
    lib.despertar()
    return 0.0


def acercar():
    """El personaje va hacia la última lectura sin saltos."""
    ahora = time.perf_counter()
    dt, V.t = min(.2, ahora - V.t), ahora
    if V.meta is None or V.esq is None:
        return
    q, loc, cara = V.meta
    if V.q is None:
        V.q, V.loc, V.cara = np.array(q), np.array(loc), np.array(cara)
    else:
        k = 1 - math.exp(-dt / .026)
        a, b = q.reshape(-1, 4), V.q.reshape(-1, 4)
        a = np.where((a * b).sum(1, keepdims=True) < 0, -a, a)
        salto = np.abs(a - b).max() + np.abs(loc - V.loc).max() + np.abs(cara - V.cara).max()
        if salto < 4e-4:
            return
        b = b + k * (a - b)
        V.q = (b / np.maximum(1e-9, np.linalg.norm(b, axis=1, keepdims=True))).ravel().astype(np.float32)
        V.loc = V.loc + k * (loc - V.loc)
        V.cara = V.cara + k * (cara - V.cara)
    V.esq.escribir(V.q, V.loc)
    if V.actor.usar_cara:
        V.esq.poner_gestos(V.cara)
    redibujar()


def atender(o):
    """Una orden de los botones."""
    que = o.get("que")
    if que == "abrir":
        abrir()
    elif que == "cerrar":
        cerrar()
    elif que == "ajuste":
        if o.get("clave") in ("espejo", "manos", "cara", "caminar", "gestos", "atras", "cara_reves"):
            poner_ajustes()
            if o["clave"] in ("espejo", "atras"):
                V.actor.reiniciar_suavizado()
    elif que == "calibrar":
        calibrar()
    elif que == "pose":
        tomar_pose()
    elif que == "grabar":
        empezar_toma()
    elif que == "parar":
        terminar_toma(por=o.get("por", ""))
    elif que == "seguir":
        seguir()
    elif que == "personaje":
        elegir(o.get("nombre", ""))
        c = contexto_3d()
        if c and c["space_data"].region_3d.view_perspective != "CAMERA":  # si ya hay una cámara puesta, se respeta
            encuadrar()
    elif que == "de_frente":
        encuadrar()
    elif que == "panel_ia":
        V.chat = bool(o.get("abierto"))
        if vista_mia():
            encuadrar()
        acomodar_camara(True)
    elif que == "traer":
        traer(o.get("cual", ""))
    else:
        return False
    return True


def vuelta(extra=None):
    """El temporizador. extra: lo de la IA (también atiende órdenes y usa el hilo principal)."""
    espera = .25
    try:
        for o in lib.ordenes():
            if not atender(o) and extra is not None:
                extra.atender(o)
        if extra is not None and extra.trabajar():
            espera = .03
        if V.abierto:
            espera = min(espera, paso())
        V.fallas = 0
    except ReferenceError:  # se borró o se deshizo algo: se vuelve a tomar en la próxima
        V.esq, V.q = None, None
    except Exception as e:
        traceback.print_exc()
        V.fallas += 1
        V.modo = "vivo" if V.modo == "grabando" else V.modo
        if V.fallas in (1, 30):
            lib.decir(que="aviso", texto="Algo falló: %s" % e)
        espera = .5 if V.fallas > 5 else .1
    return espera
