# SPDX-License-Identifier: GPL-2.0-or-later
"""Modo Actor: tú actúas frente al iPhone y tu personaje te copia, dentro de Blender.

Lo nativo (cámara, botones, chat) vive en Frameworks/ModoActor.framework; aquí está lo que mueve a Blender.
Si el módulo no está o no abre, este paquete no hace nada: Blender funciona igual que siempre.
"""
import bpy

from . import lib

_vuelta = None


def register():
    global _vuelta
    if bpy.app.background or not lib.abrir():
        if lib.error and lib.en_iphone():
            print("Modo Actor apagado:", lib.error)
        return
    from . import agente, vivo

    def vuelta():
        return vivo.vuelta(agente.A)
    _vuelta = vuelta
    h = bpy.app.handlers
    for lista, f in ((h.save_pre, vivo.antes_de_guardar), (h.save_post, vivo.despues_de_guardar), (h.save_post_fail, vivo.despues_de_guardar),
                     (h.load_post, vivo.otro_archivo), (h.undo_post, vivo.tras_deshacer), (h.redo_post, vivo.tras_deshacer)):
        lista.append(f)
    lib.iniciar()
    bpy.app.timers.register(vuelta, first_interval=1.0, persistent=True)
    bpy.app.timers.register(lib.todo_bien, first_interval=5.0, persistent=True)

    def recuperar():
        agente.A.recuperar()
    bpy.app.timers.register(recuperar, first_interval=8.0, persistent=True)


def unregister():
    if _vuelta is not None and bpy.app.timers.is_registered(_vuelta):
        bpy.app.timers.unregister(_vuelta)
