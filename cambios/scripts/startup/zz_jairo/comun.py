"""Cosas compartidas del Blender del iPhone de Jairo: carpetas, ajustes y estado.

Los ajustes los escribe la app (el panel «iPhone» del engranaje) en
~/Library/Application Support/jairo/ajustes.json. Aquí solo se leen.
Lo que Python le cuenta a la app (estado del puente, imagen de la ventanita)
va a archivos de esa misma carpeta, que la app mira una vez por segundo.
"""
import json
import os
import time

CARPETA = os.path.join(os.path.expanduser("~"), "Library", "Application Support", "jairo")
AJUSTES = os.path.join(CARPETA, "ajustes.json")
ESTADO_PUENTE = os.path.join(CARPETA, "puente_estado.json")
VENTANITA_IMG = os.path.join(CARPETA, "ventanita.jpg")
VENTANITA_TXT = os.path.join(CARPETA, "ventanita.json")
EN_FONDO = os.path.join(CARPETA, "en_segundo_plano")
PEDIR_FOTO = os.path.join(CARPETA, "pedir_captura")  # la app abre la ventanita: foto de la vista
DOCUMENTOS = os.path.join(os.path.expanduser("~"), "Documents")

PREDETERMINADOS = {
    "version": 1,
    "fps": 40,
    "bajar_fps_calor": True,
    "nitidez": "normal",          # normal (2x) | maxima (3x)
    "bordes": "rapido",           # rapido (FXAA) | alta (8 pasadas)
    "dedos": "samsung",           # samsung (un dedo gira) | antes (un dedo mueve)
    "contador": True,
    "claude": True,
    "puente_url": "",
    "puente_clave": "",
    "ventanita": "boton",         # sola (al salir, minimiza) | boton (al salir, pausa)
    "ventanita_calidad": "rapida",  # rapida | mejor
    "copias_min": 5,              # 0 = apagadas
    "pantalla_encendida": False,
}

_cache = {"mtime": None, "datos": dict(PREDETERMINADOS)}


def asegurar_carpeta():
    try:
        os.makedirs(CARPETA, exist_ok=True)
    except OSError:
        pass


def ajustes():
    """Los ajustes actuales (se vuelven a leer solo si el archivo cambió)."""
    try:
        mtime = os.path.getmtime(AJUSTES)
    except OSError:
        mtime = None
    if mtime != _cache["mtime"]:
        datos = dict(PREDETERMINADOS)
        if mtime is not None:
            try:
                with open(AJUSTES, "r", encoding="utf-8") as f:
                    leidos = json.load(f)
                if isinstance(leidos, dict):
                    datos.update({k: v for k, v in leidos.items() if k in PREDETERMINADOS})
            except (OSError, ValueError):
                pass
        _cache["mtime"] = mtime
        _cache["datos"] = datos
    return _cache["datos"]


def en_segundo_plano():
    """La app está detrás de otra (la tarjeta gráfica no se puede usar)."""
    return os.path.exists(EN_FONDO)


def escribir_json(ruta, datos):
    """Escribe de una vez (archivo temporal y cambio de nombre): la app nunca lee medio archivo."""
    asegurar_carpeta()
    tmp = ruta + ".tmp"
    try:
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(datos, f, ensure_ascii=False)
        os.replace(tmp, ruta)
    except OSError:
        pass


def ahora():
    return time.time()
