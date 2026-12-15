# -=S=- para iPhone (adaptación para Jairo).
#
# Solo en un iPhone, y una sola vez: pone la interfaz de Blender más pequeña
# (Preferencias > Interfaz > Escala de resolución 0.7, como en su Samsung) y en
# español. Después, lo que se cambie en Preferencias se queda: esto no lo vuelve
# a tocar. Para que lo haga otra vez, borrar el archivo "jairo_iphone_1" de la
# carpeta de configuración de Blender.

import os

import bpy

MARCA = "jairo_iphone_1"
ESCALA = 0.7
_intentos = [0]


def es_iphone():
    modelo = ""
    try:
        modelo = os.uname().machine          # p. ej. "iPhone14,3"
    except Exception:
        pass
    if "iphone" not in modelo.lower():
        try:
            import platform
            modelo += " " + platform.ios_ver().model  # "iPhone" o "iPad"
        except Exception:
            pass
    return "iphone" in modelo.lower()


def _ruta_marca():
    carpeta = bpy.utils.user_resource('CONFIG', create=True)
    return os.path.join(carpeta, MARCA)


def _aplicar():
    _intentos[0] += 1
    try:
        marca = _ruta_marca()
        if os.path.exists(marca):
            return None
        vista = bpy.context.preferences.view
        vista.ui_scale = ESCALA
        idioma = "en inglés"
        try:
            vista.language = 'es'
            vista.use_translate_interface = True
            vista.use_translate_tooltips = True
            vista.use_translate_reports = True
            # Los nombres de objetos y espacios de trabajo siguen en inglés
            # ("Cube", "Layout"): así los scripts y la interfaz táctil los encuentran.
            vista.use_translate_new_dataname = False
            idioma = "en español"
        except Exception as error:  # sin traducciones: se queda en inglés
            print("iPhone Jairo: idioma no cambiado:", error)
        # iOS cierra la app sin avisar: las preferencias se guardan ya.
        bpy.ops.wm.save_userpref()
        with open(marca, "w", encoding="utf-8") as f:
            f.write("Escala %.2f y %s, puestos una vez para iPhone.\n" % (ESCALA, idioma))
        print("iPhone Jairo: interfaz al %.0f%% y %s." % (ESCALA * 100, idioma))
    except Exception as error:
        print("iPhone Jairo: se reintenta:", error)
        return 2.0 if _intentos[0] < 10 else None
    return None


def register():
    if es_iphone():
        # Cuando la ventana ya está lista (después de que -=S=- ponga su 0.85).
        bpy.app.timers.register(_aplicar, first_interval=1.5, persistent=True)


def unregister():
    if bpy.app.timers.is_registered(_aplicar):
        bpy.app.timers.unregister(_aplicar)
