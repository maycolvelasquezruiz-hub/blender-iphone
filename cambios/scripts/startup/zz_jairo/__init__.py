"""Blender del iPhone de Jairo: ajustes del panel «iPhone», copias automáticas y puente con Claude."""
from . import comun, ajustes, copias, puente


def register():
    comun.asegurar_carpeta()
    ajustes.register()
    copias.register()
    puente.register()


def unregister():
    puente.unregister()
    copias.unregister()
    ajustes.unregister()
