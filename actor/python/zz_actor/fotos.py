# SPDX-License-Identifier: GPL-2.0-or-later
"""Imágenes de lo que se ve en Blender, sin rejilla ni flechas: una foto, o los cuadros de una toma."""
import os
import shutil
import time

import bpy

from . import lib, vivo

FORMATOS = {"16:9": (1280, 720), "9:16": (720, 1280), "1:1": (1024, 1024), "4:3": (1152, 864), "3:4": (864, 1152),
            "3:2": (1200, 800), "2:3": (800, 1200), "21:9": (1344, 576)}


def nombre_libre(sub, base, ext):
    """Una ruta nueva en Archivos → Blender → Modo Actor."""
    d = lib.carpeta_salida(sub)
    base = "%s %s" % (base, time.strftime("%Y-%m-%d %H.%M.%S"))
    p = os.path.join(d, base + ext)
    n = 2
    while os.path.exists(p):
        p = os.path.join(d, "%s (%d)%s" % (base, n, ext))
        n += 1
    return p


class Limpio:
    """La vista 3D sin adornos y con el tamaño pedido; al terminar deja todo como estaba."""

    def __init__(self, ancho, alto, calidad=92):
        self.ancho, self.alto, self.calidad = ancho, alto, calidad

    def __enter__(self):
        self.c = vivo.contexto_3d()
        if not self.c:
            raise RuntimeError("Abre una vista 3D para poder tomar la foto.")
        s, e = self.c["window"].scene, self.c["space_data"]
        r = s.render
        i = r.image_settings
        self.viejo = []
        for o, p, v in ((e.overlay, "show_overlays", False), (e, "show_gizmo", False), (e, "show_region_header", None),
                        (r, "resolution_x", self.ancho), (r, "resolution_y", self.alto), (r, "resolution_percentage", 100),
                        (r, "use_border", False), (r, "use_stamp", False), (r, "film_transparent", False),
                        (i, "media_type", "IMAGE"), (i, "file_format", "JPEG"), (i, "quality", self.calidad), (i, "color_mode", "RGB"), (r, "filepath", None)):
            if hasattr(o, p):
                self.viejo.append((o, p, getattr(o, p)))
                if v is not None:
                    setattr(o, p, v)
        self.s = s
        return self

    def tomar(self, ruta):
        self.s.render.filepath = ruta
        c = {k: v for k, v in self.c.items() if k != "space_data"}
        try:
            with bpy.context.temp_override(**c):
                bpy.ops.render.opengl(write_still=True, view_context=True)
        except RuntimeError as e:
            print("Modo Actor: vista:", e)
        if not os.path.exists(ruta) and os.path.exists(ruta + ".jpg"):
            os.replace(ruta + ".jpg", ruta)
        if not os.path.exists(ruta):  # el otro camino: un render normal desde donde estás mirando
            from zz_jairo import imagenes
            motor = "BLENDER_EEVEE" if self.c["space_data"].shading.type in {"RENDERED", "MATERIAL"} else "BLENDER_WORKBENCH"
            en_camara = self.c["space_data"].region_3d.view_perspective == "CAMERA"
            imagenes.render(ruta, self.ancho, self.alto, motor, desde_la_vista=not en_camara, calidad=self.calidad)
        if not os.path.exists(ruta):
            raise RuntimeError("Blender no pudo sacar la imagen de la vista.")
        return ruta

    def __exit__(self, *a):
        for o, p, v in reversed(self.viejo):
            try:
                setattr(o, p, v)
            except (TypeError, AttributeError):
                pass


def foto(ruta=None, formato="16:9", grande=1.0):
    w, h = FORMATOS.get(formato, FORMATOS["16:9"])
    ruta = ruta or os.path.join(bpy.app.tempdir, "actor_foto.jpg")
    with Limpio(int(w * grande) // 2 * 2, int(h * grande) // 2 * 2) as l:
        return l.tomar(ruta)


class Toma:
    """Saca los cuadros de una toma de a pocos (uno por vuelta), para que la pantalla no se trabe."""

    def __init__(self, desde, hasta, formato="16:9", fps=None):
        self.w, self.h = FORMATOS.get(formato, FORMATOS["16:9"])
        s = vivo.escena()
        real = s.render.fps / s.render.fps_base
        self.fps = int(round(fps or min(30, real)))
        n = max(2, int(round((hasta - desde) / real * self.fps)) + 1)
        self.cuadros = [desde + i * real / self.fps for i in range(n)]
        self.i, self.carpeta = 0, os.path.join(bpy.app.tempdir, "actor_toma")
        shutil.rmtree(self.carpeta, ignore_errors=True)
        os.makedirs(self.carpeta)
        self.antes = (s.frame_current, s.frame_subframe)
        vivo.reproducir(False)

    def siguiente(self):
        """Un cuadro más. True cuando ya están todos."""
        if self.i >= len(self.cuadros):
            return True
        f = self.cuadros[self.i]
        s = vivo.escena()
        s.frame_set(int(f), subframe=f - int(f))
        with Limpio(self.w, self.h, 90) as l:
            l.tomar(os.path.join(self.carpeta, "%04d.jpg" % (self.i + 1)))
        self.i += 1
        return self.i >= len(self.cuadros)

    def cerrar(self):
        vivo.escena().frame_set(self.antes[0], subframe=self.antes[1])

    def armar(self, ruta):
        """El MP4 (se puede llamar desde otro hilo)."""
        lib.video(self.carpeta, self.fps, ruta)
        shutil.rmtree(self.carpeta, ignore_errors=True)
        return ruta
