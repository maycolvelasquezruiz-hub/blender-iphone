"""Copias automáticas del proyecto abierto, solo en el iPhone (nada en la nube).

Cada N minutos (ajuste «Copias», 5 por defecto; 0 = apagadas), y solo si hubo cambios, guarda
una copia en Documentos/Copias/<proyecto>/ (en Archivos: En mi iPhone › Blender › Copias).
Se quedan las 10 últimas de cada proyecto. El archivo abierto no cambia de nombre ni de lugar.
"""
import os
import time

import bpy

from . import comun

CUANTAS = 10
_estado = {"ultima": time.time(), "ultimo_error": ""}


def carpeta_copias():
    return os.path.join(comun.DOCUMENTOS, "Copias")


def _nombre_proyecto():
    ruta = bpy.data.filepath
    if not ruta:
        return "Sin nombre"
    nombre = os.path.splitext(os.path.basename(ruta))[0]
    limpio = "".join(c if (c.isalnum() or c in " ._-") else "_" for c in nombre).strip()
    return limpio or "Sin nombre"


def hacer_copia(motivo="automatica"):
    """Guarda una copia ahora. Devuelve la ruta, o None si no se pudo."""
    nombre = _nombre_proyecto()
    destino = os.path.join(carpeta_copias(), nombre)
    try:
        os.makedirs(destino, exist_ok=True)
    except OSError as error:
        _estado["ultimo_error"] = str(error)
        return None
    sello = time.strftime("%Y-%m-%d_%H-%M-%S")
    ruta = os.path.join(destino, "%s_%s.blend" % (nombre, sello))
    # Sin miniatura: hacerla usa la tarjeta gráfica (imposible en segundo plano) y no hace falta.
    rutas = bpy.context.preferences.filepaths
    miniatura = rutas.file_preview_type
    try:
        rutas.file_preview_type = 'NONE'
        bpy.ops.wm.save_as_mainfile(filepath=ruta, copy=True, compress=True)
    except Exception as error:
        _estado["ultimo_error"] = str(error)
        print("iPhone Jairo: copia no guardada:", error)
        return None
    finally:
        try:
            rutas.file_preview_type = miniatura
        except Exception:
            pass
    _limpiar(destino)
    print("iPhone Jairo: copia (%s): %s" % (motivo, ruta))
    return ruta


def _limpiar(destino):
    try:
        copias = sorted(
            (os.path.join(destino, f) for f in os.listdir(destino) if f.endswith(".blend")),
            key=os.path.getmtime,
        )
        for vieja in copias[:-CUANTAS]:
            os.remove(vieja)
    except OSError:
        pass


def _cada_rato():
    minutos = comun.ajustes().get("copias_min", 5)
    try:
        minutos = int(minutos)
    except (TypeError, ValueError):
        minutos = 5
    if minutos <= 0:
        _estado["ultima"] = time.time()
        return 30.0
    if time.time() - _estado["ultima"] >= minutos * 60:
        _estado["ultima"] = time.time()
        if bpy.data.is_dirty:
            hacer_copia()
    return 20.0


def register():
    bpy.app.timers.register(_cada_rato, first_interval=60.0, persistent=True)


def unregister():
    if bpy.app.timers.is_registered(_cada_rato):
        bpy.app.timers.unregister(_cada_rato)
