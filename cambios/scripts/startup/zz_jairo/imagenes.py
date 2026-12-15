"""Imágenes para Claude y para la ventanita: captura de la vista 3D y renders.

- Con la app delante: captura de la vista 3D tal como se ve (usa la tarjeta gráfica).
- Con la app detrás (segundo plano): iOS no deja usar la tarjeta gráfica, así que la imagen
  la hace el procesador con Cycles, pequeña y con pocas muestras.
Todo sale en JPEG para que pese poco.
"""
import os
import tempfile

import bpy

from . import comun

TMP = tempfile.gettempdir()


def contexto_3d():
    """Ventana, área y región de una vista 3D, para bpy.context.temp_override(**contexto_3d())."""
    wm = bpy.context.window_manager
    for win in wm.windows:
        screen = win.screen
        if screen is None:
            continue
        for area in screen.areas:
            if area.type == 'VIEW_3D':
                region = next((r for r in area.regions if r.type == 'WINDOW'), None)
                return {"window": win, "screen": screen, "area": area, "region": region,
                        "space_data": area.spaces.active}
    return {}


def _vista_3d():
    ctx = contexto_3d()
    if not ctx:
        return None, None
    space = ctx["space_data"]
    return space, getattr(space, "region_3d", None)


def a_jpeg(ruta_entrada, ruta_salida, ancho_max=1280, calidad=82):
    """Convierte una imagen a JPEG (achicándola si es muy ancha). Devuelve la ruta de salida."""
    img = bpy.data.images.load(ruta_entrada, check_existing=False)
    try:
        w, h = img.size[:]
        if w > ancho_max and w > 0:
            img.scale(ancho_max, max(1, round(h * ancho_max / w)))
        img.file_format = 'JPEG'
        img.save(filepath=ruta_salida, quality=calidad)
    finally:
        bpy.data.images.remove(img)
    return ruta_salida


def captura_pantalla():
    """Captura de la vista 3D como se ve (solo con la app delante). Devuelve la ruta JPEG."""
    ctx = contexto_3d()
    if not ctx:
        raise RuntimeError("No hay una vista 3D abierta.")
    png = os.path.join(TMP, "jairo_captura.png")
    jpg = os.path.join(TMP, "jairo_captura.jpg")
    with bpy.context.temp_override(**ctx):
        bpy.ops.screen.screenshot_area(filepath=png)
    return a_jpeg(png, jpg)


class _Guardar:
    """Guarda y devuelve ajustes de la escena (para dejar todo como estaba después de un render)."""

    def __init__(self):
        self.cambios = []

    def poner(self, obj, prop, valor):
        try:
            self.cambios.append((obj, prop, getattr(obj, prop)))
            setattr(obj, prop, valor)
        except Exception as error:
            print("iPhone Jairo: no se pudo poner %s: %s" % (prop, error))

    def restaurar(self):
        for obj, prop, valor in reversed(self.cambios):
            try:
                setattr(obj, prop, valor)
            except Exception:
                pass
        self.cambios.clear()


def render(ruta_jpg, ancho=1280, alto=720, motor="BLENDER_EEVEE", camara="", muestras=None,
           desde_la_vista=False, calidad=82):
    """Renderiza y guarda un JPEG. En segundo plano siempre Cycles con el procesador.

    desde_la_vista: usa el punto de vista de la vista 3D (una cámara temporal) en vez de la
    cámara de la escena. Devuelve (ruta, nota)."""
    scene = bpy.context.scene
    nota = ""
    fondo = comun.en_segundo_plano()
    motor = (motor or "BLENDER_EEVEE").upper()
    if motor in {"EEVEE", "BLENDER_EEVEE_NEXT"}:
        motor = "BLENDER_EEVEE"
    if motor not in {"BLENDER_EEVEE", "BLENDER_WORKBENCH", "CYCLES"}:
        motor = "BLENDER_EEVEE"
    if fondo and motor != "CYCLES":
        nota = "En segundo plano el iPhone no deja usar la tarjeta grafica: se uso Cycles con el procesador."
        motor = "CYCLES"

    g = _Guardar()
    cam_tmp = None
    try:
        r = scene.render
        g.poner(r, "engine", motor)
        g.poner(r, "resolution_x", int(ancho))
        g.poner(r, "resolution_y", int(alto))
        g.poner(r, "resolution_percentage", 100)
        g.poner(r, "use_border", False)
        if motor == "CYCLES":
            g.poner(scene.cycles, "device", "CPU")
            g.poner(scene.cycles, "samples", int(muestras or (8 if fondo else 32)))
            g.poner(scene.cycles, "use_denoising", True)
            g.poner(scene.cycles, "use_adaptive_sampling", True)
            if fondo:
                # Menos calor en segundo plano: menos rebotes de luz.
                g.poner(scene.cycles, "max_bounces", 4)
                # El quitarruido también con el procesador (la tarjeta gráfica no se puede usar).
                if hasattr(scene.cycles, "denoising_use_gpu"):
                    g.poner(scene.cycles, "denoising_use_gpu", False)
        if desde_la_vista:
            space, rv3d = _vista_3d()
            if rv3d is not None and rv3d.view_perspective != 'CAMERA':
                datos = bpy.data.cameras.new("_jairo_vista")
                cam_tmp = bpy.data.objects.new("_jairo_vista", datos)
                scene.collection.objects.link(cam_tmp)
                cam_tmp.matrix_world = rv3d.view_matrix.inverted()
                if rv3d.view_perspective == 'ORTHO':
                    datos.type = 'ORTHO'
                    datos.ortho_scale = rv3d.view_distance * 2.0
                else:
                    datos.lens = space.lens
                    datos.sensor_width = 72.0  # la vista 3D usa el doble del sensor de 36 mm
                datos.clip_start = space.clip_start
                datos.clip_end = space.clip_end
                g.poner(scene, "camera", cam_tmp)
        elif camara:
            obj = bpy.data.objects.get(camara)
            if obj is None or obj.type != 'CAMERA':
                raise RuntimeError("No existe la camara '%s'." % camara)
            g.poner(scene, "camera", obj)
        if scene.camera is None:
            raise RuntimeError("La escena no tiene camara activa.")
        bpy.ops.render.render(write_still=False)
        res = bpy.data.images.get("Render Result")
        if res is None:
            raise RuntimeError("El render no dejo imagen.")
        ajustes_img = r.image_settings
        g.poner(ajustes_img, "file_format", "JPEG")
        g.poner(ajustes_img, "quality", int(calidad))
        g.poner(ajustes_img, "color_mode", "RGB")
        res.save_render(filepath=ruta_jpg, scene=scene)
    finally:
        g.restaurar()
        if cam_tmp is not None:
            datos = cam_tmp.data
            bpy.data.objects.remove(cam_tmp)
            bpy.data.cameras.remove(datos)
    return ruta_jpg, nota


def captura(para_claude=True):
    """La imagen de «blender_captura»: pantalla con la app delante, render chico si está detrás.

    Devuelve (ruta_jpg, nota)."""
    if not comun.en_segundo_plano():
        try:
            return captura_pantalla(), ""
        except Exception as error:
            nota = "Captura de pantalla no disponible (%s); se uso un render." % error
            ruta, nota2 = render(os.path.join(TMP, "jairo_captura.jpg"), 960, 540, "BLENDER_WORKBENCH",
                                 desde_la_vista=True)
            return ruta, (nota + " " + nota2).strip()
    calidad = comun.ajustes().get("ventanita_calidad", "rapida")
    ancho, alto, muestras = (960, 540, 16) if calidad == "mejor" else (640, 360, 6)
    ruta, nota = render(os.path.join(TMP, "jairo_captura.jpg"), ancho, alto, "CYCLES",
                        muestras=muestras, desde_la_vista=True)
    return ruta, nota or "Imagen hecha con el procesador (la app esta en segundo plano)."


def tamano_valido(ancho, alto):
    """Ancho y alto válidos (múltiplos de 2, entre 16 y 4096)."""
    def ajustar(v, por_defecto):
        try:
            v = int(v)
        except (TypeError, ValueError):
            v = por_defecto
        v = max(16, min(4096, v))
        return v - (v % 2)
    return ajustar(ancho, 1280), ajustar(alto, 720)
