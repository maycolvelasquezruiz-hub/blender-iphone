# SPDX-License-Identifier: GPL-2.0-or-later
"""El hilo entre Python y lo nativo (cámara, botones, chat): ModoActor.framework, abierto con ctypes."""
import ctypes as C
import json
import os
import sys

import numpy as np

HOGAR = os.path.expanduser("~")
CARPETA = os.path.join(HOGAR, "Library", "Application Support", "jairo", "actor")
DOCUMENTOS = os.path.join(HOGAR, "Documents")
SALIDAS = os.path.join(DOCUMENTOS, "Modo Actor")  # se ve en la app Archivos
AQUI = os.path.dirname(os.path.abspath(__file__))
VERSION = 1


class LecturaC(C.Structure):
    """Igual que ActorLectura en actor.h."""
    _fields_ = [("version", C.c_uint32), ("cuadro", C.c_uint32), ("t", C.c_double), ("ancho", C.c_int32), ("alto", C.c_int32),
                ("foco", C.c_float), ("hay_cuerpo", C.c_int32), ("hay_mano_i", C.c_int32), ("hay_mano_d", C.c_int32),
                ("hay_cara", C.c_int32), ("hay_cabeza", C.c_int32), ("hay_gravedad", C.c_int32), ("fuente", C.c_int32),
                ("cuerpo", C.c_float * 132), ("cuerpo2d", C.c_float * 66), ("mano_i", C.c_float * 63), ("mano_d", C.c_float * 63),
                ("cara", C.c_float * 52), ("cabeza", C.c_float * 9), ("gravedad", C.c_float * 3)]


_l = None
_buf = LecturaC()
error = ""


def ruta_del_modulo():
    d = AQUI
    for _ in range(8):
        d = os.path.dirname(d)
        p = os.path.join(d, "Frameworks", "ModoActor.framework", "ModoActor")
        if os.path.exists(p):
            return p
    return ""


def abrir():
    """Carga el módulo nativo. False si no está (por ejemplo, en una computadora)."""
    global _l, error
    if _l is not None:
        return True
    p = ruta_del_modulo()
    if not p:
        error = "no está ModoActor.framework"
        return False
    # Seguro: si la app se cerró dos veces seguidas justo al abrir el módulo, esta vez Blender abre sin él.
    marca = os.path.join(CARPETA, "abriendo")
    try:
        os.makedirs(CARPETA, exist_ok=True)
        n = os.path.getsize(marca) if os.path.exists(marca) else 0
        if n >= 2:
            os.remove(marca)
            error = "falló al abrir las dos veces anteriores"
            return False
        with open(marca, "a") as f:
            f.write("x")
    except OSError:
        pass
    try:
        x = C.CDLL(p)
        x.actor_version.restype = C.c_int
        x.actor_leer.argtypes, x.actor_leer.restype = [C.POINTER(LecturaC), C.c_uint32], C.c_int
        x.actor_orden.restype = C.c_char_p
        x.actor_decir.argtypes = [C.c_char_p]
        x.actor_clave.argtypes, x.actor_clave.restype = [C.c_char_p, C.c_char_p, C.c_int], C.c_int
        x.actor_video.argtypes, x.actor_video.restype = [C.c_char_p, C.c_int, C.c_char_p], C.c_int
        x.actor_a_fotos.argtypes = [C.c_char_p, C.c_int]
        if x.actor_version() != VERSION:
            error = "versión distinta del módulo"
            return False
    except OSError as e:
        error = str(e)
        print("Modo Actor: no se pudo abrir el módulo:", e)
        return False
    _l = x
    _marca["ruta"] = marca
    try:  # mantiene a Blender despierto mientras actúas (si no, baja a 20 cuadros por segundo)
        _despierta["f"] = C.CDLL(None).GHOST_iosPerfWake
        _despierta["f"].restype = None
    except (OSError, AttributeError):
        pass
    return True


_despierta = {"f": None}
_marca = {"ruta": ""}


def todo_bien():
    """La app ya lleva unos segundos abierta con el módulo: se quita la marca del seguro."""
    if _marca["ruta"]:
        try:
            os.remove(_marca["ruta"])
        except OSError:
            pass
        _marca["ruta"] = ""


def probando(que, segundos=20):
    """Una nota mientras se prueba algo que en algún iPhone podría cerrar la app. Si la cierra, la nota sigue ahí al
    volver a abrirla y el panel apaga esa opción (mira «cuidarPruebas» en panel.mm)."""
    p = os.path.join(CARPETA, "probando_" + que)
    if _l is None:
        return
    import bpy
    try:
        if not os.path.exists(os.path.join(CARPETA, "bien_" + que)) and bpy.data.is_dirty:
            from zz_jairo import copias  # la primera vez, antes se guarda una copia del proyecto
            copias.hacer_copia("antes de probar " + que)
    except Exception as e:
        print("Modo Actor: copia:", e)
    try:
        open(p, "w").close()
    except OSError:
        return

    def salio_bien():
        try:
            if os.path.exists(p):
                os.replace(p, os.path.join(CARPETA, "bien_" + que))
        except OSError:
            pass
    bpy.app.timers.register(salio_bien, first_interval=segundos, persistent=True)


def despertar():
    if _despierta["f"] is not None:
        _despierta["f"]()


def iniciar():
    if _l is not None:
        _l.actor_iniciar()


def leer(ultimo):
    """La lectura más nueva como arreglos de numpy, o None si no hay otra desde «ultimo»."""
    if _l is None or not _l.actor_leer(C.byref(_buf), ultimo):
        return None
    return a_dic(_buf)


def a_dic(b):
    f = lambda x, *s: np.frombuffer(x, np.float32).reshape(*s).astype(np.float64)
    d = {"cuadro": b.cuadro, "t": b.t, "ancho": b.ancho, "alto": b.alto, "foco": b.foco, "fuente": b.fuente, "manos": {},
         "cuerpo": None, "cuerpo2d": None, "cara": None, "cabeza": None, "gravedad": None}
    if b.hay_cuerpo:
        d["cuerpo"], d["cuerpo2d"] = f(b.cuerpo, 33, 4), f(b.cuerpo2d, 33, 2)
    if b.hay_mano_i:
        d["manos"]["l"] = f(b.mano_i, 21, 3)
    if b.hay_mano_d:
        d["manos"]["r"] = f(b.mano_d, 21, 3)
    if b.hay_cara:
        d["cara"] = f(b.cara, 52)
    if b.hay_cabeza:
        d["cabeza"] = f(b.cabeza, 3, 3)
    if b.hay_gravedad:
        d["gravedad"] = f(b.gravedad, 3)
    return d


def ordenes():
    """Lo que se tocó en los botones desde la última vez."""
    out = []
    while _l is not None and len(out) < 50:
        s = _l.actor_orden()
        if not s:
            break
        try:
            out.append(json.loads(s.decode("utf-8")))
        except ValueError:
            pass
    return out


def decir(**aviso):
    """Un aviso para la pantalla. Se puede llamar desde cualquier hilo."""
    if _l is not None:
        _l.actor_decir(json.dumps(aviso, ensure_ascii=False).encode("utf-8"))
    else:
        print("aviso:", aviso)


def clave(nombre):
    if _l is None:
        return ""
    b = C.create_string_buffer(4096)
    n = _l.actor_clave(nombre.encode(), b, len(b))
    return b.value.decode("utf-8") if n else ""


def video(carpeta, fps, salida):
    """Junta las fotos de una carpeta en un MP4."""
    if _l is None:
        raise RuntimeError("Aquí no hay con qué armar el video.")
    n = _l.actor_video(carpeta.encode("utf-8"), int(fps), salida.encode("utf-8"))
    if n:
        raise RuntimeError("No se pudo armar el video (%d)." % n)
    return salida


def a_fotos(ruta, es_video=False):
    if _l is not None:
        _l.actor_a_fotos(ruta.encode("utf-8"), int(es_video))


PREDETERMINADOS = {"espejo": True, "manos": True, "cara": True, "caminar": True, "cara_reves": False, "gestos": 1.0, "modelo": "",
                   "programar": True, "tamano": "2K", "ver_luces": True}


def ajustes():
    d = dict(PREDETERMINADOS)
    try:
        with open(os.path.join(CARPETA, "ajustes.json"), encoding="utf-8") as f:
            d.update(json.load(f))
    except (OSError, ValueError):
        pass
    return d


def carpeta_salida(sub=""):
    p = os.path.join(SALIDAS, sub) if sub else SALIDAS
    os.makedirs(p, exist_ok=True)
    return p


def en_iphone():
    return sys.platform == "ios"
