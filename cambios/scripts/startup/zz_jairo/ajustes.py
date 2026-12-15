"""Aplica en Blender los ajustes del panel «iPhone» que tocan a Blender mismo.

- Bordes suaves: Preferencias > Viewport > Anti-Aliasing (rápido = FXAA, alta = 8 pasadas).
- Dedos «como Samsung»: un dedo gira la vista (modo Pencil de -=S=-), menos donde se esculpe o
  pinta, donde un dedo esculpe o pinta (modo Fingers). «Como antes»: siempre modo Fingers.
"""
import bpy

from . import comun

# Donde un dedo tiene que dibujar, esculpir o pintar (sin Apple Pencil en el iPhone).
MODOS_DE_DIBUJO = {
    "SCULPT", "SCULPT_CURVES", "SCULPT_GREASE_PENCIL",
    "PAINT_TEXTURE", "PAINT_VERTEX", "PAINT_WEIGHT",
    "PAINT_GREASE_PENCIL", "PAINT_GPENCIL", "VERTEX_GREASE_PENCIL", "WEIGHT_GREASE_PENCIL",
    "SCULPT_GPENCIL", "VERTEX_GPENCIL", "WEIGHT_GPENCIL",
}

_ultimo = {"bordes": None, "dedos_modo": None}


def _modo_actual():
    try:
        return bpy.context.mode
    except Exception:
        return ""


def aplicar(forzar=False):
    a = comun.ajustes()
    prefs = bpy.context.preferences

    bordes = "FXAA" if a.get("bordes") == "rapido" else "8"
    if forzar or _ultimo["bordes"] != bordes:
        try:
            if prefs.system.viewport_aa != bordes:
                prefs.system.viewport_aa = bordes
            _ultimo["bordes"] = bordes
        except Exception as error:
            print("iPhone Jairo: bordes no cambiados:", error)

    inputs = prefs.inputs
    if hasattr(inputs, "work_with"):
        if a.get("dedos") == "samsung":
            querido = "FINGERS" if _modo_actual() in MODOS_DE_DIBUJO else "PENCIL"
        else:
            querido = "FINGERS"
        if forzar or _ultimo["dedos_modo"] != querido or inputs.work_with != querido:
            try:
                if inputs.work_with != querido:
                    inputs.work_with = querido
                _ultimo["dedos_modo"] = querido
            except Exception as error:
                print("iPhone Jairo: dedos no cambiados:", error)


def _cada_rato():
    try:
        aplicar()
    except Exception as error:
        print("iPhone Jairo: ajustes:", error)
    return 0.5


def register():
    bpy.app.timers.register(_cada_rato, first_interval=1.0, persistent=True)


def unregister():
    if bpy.app.timers.is_registered(_cada_rato):
        bpy.app.timers.unregister(_cada_rato)
