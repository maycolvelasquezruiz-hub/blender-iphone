# SPDX-License-Identifier: GPL-2.0-or-later
"""Deja que la IA programe en Blender con cinturón: sin archivos, sin internet, sin cambiar la app, con tope
de tiempo y siempre con un paso de «deshacer» antes."""
import ast
import contextlib
import io
import sys
import time

LIBRERIAS = {"bpy", "bmesh", "math", "mathutils", "random", "numpy", "colorsys", "itertools", "functools", "collections", "re", "json"}
NOMBRES_NO = {"open", "exec", "eval", "compile", "__import__", "input", "globals", "locals", "vars", "breakpoint", "exit", "quit", "memoryview"}
ATRIBUTOS_NO = {
    # archivos
    "save", "savez", "savetxt", "save_render", "load", "loadtxt", "fromfile", "tofile", "memmap", "genfromtxt", "write_still", "open",
    # código que queda corriendo o que se esconde en la escena
    "driver_add", "expression", "handlers", "timers", "register_class", "register_module", "execfile", "as_module",
    # la app
    "utils", "libraries", "texts", "preferences", "ctypeslib", "lib", "f2py", "testing", "driver_namespace",
    # lo que hay detrás de las librerías permitidas
    "sys", "os", "modules", "builtins", "importlib", "ctypes", "socket", "subprocess", "shutil", "codecs", "distutils"}
ATRIBUTO_POR_NOMBRE = ("getattr", "setattr", "delattr", "hasattr")
OPS_NO = {"wm", "file", "preferences", "script", "extensions", "text", "export_scene", "import_scene", "export_anim", "import_anim", "render", "sound", "image",
          "console", "ed", "screen", "info", "asset", "outliner"}


class NoSePuede(Exception):
    pass


def revisar(texto):
    """Lee el código sin correrlo y dice si algo no está permitido."""
    try:
        arbol = ast.parse(texto)
    except SyntaxError as e:
        raise NoSePuede("Error de escritura en la línea %s: %s" % (e.lineno, e.msg))
    llamados = {id(n.func) for n in ast.walk(arbol) if isinstance(n, ast.Call)}
    for n in ast.walk(arbol):
        if isinstance(n, (ast.Import, ast.ImportFrom)):
            mods = [a.name for a in n.names] if isinstance(n, ast.Import) else [n.module or ""]
            for m in mods:
                if m.split(".")[0] not in LIBRERIAS or m in ("bpy.utils",) or m.startswith(("numpy.lib", "numpy.f2py", "numpy.ctypeslib", "numpy.testing")):
                    raise NoSePuede("No se puede usar la librería «%s»." % m)
            if isinstance(n, ast.ImportFrom) and any(a.name in ATRIBUTOS_NO or a.name[0] in "*_" for a in n.names):
                raise NoSePuede("Esa forma de importar no está permitida.")
        elif isinstance(n, ast.Name) and (n.id in NOMBRES_NO or n.id.startswith("__")):
            raise NoSePuede("No se puede usar «%s»." % n.id)
        elif isinstance(n, ast.Name) and n.id in ATRIBUTO_POR_NOMBRE and id(n) not in llamados:
            raise NoSePuede("«%s» solo se puede usar llamándola directamente." % n.id)
        elif isinstance(n, ast.Attribute):
            if n.attr.startswith("_") or n.attr in ATRIBUTOS_NO:
                raise NoSePuede("No se puede usar «.%s»." % n.attr)
            v = n.value
            if n.attr in OPS_NO and isinstance(v, ast.Attribute) and v.attr == "ops":
                raise NoSePuede("No se puede usar bpy.ops.%s." % n.attr)
        elif isinstance(n, ast.Call) and isinstance(n.func, ast.Name) and n.func.id in ATRIBUTO_POR_NOMBRE:
            a = n.args[1] if len(n.args) > 1 else None
            if not isinstance(a, ast.Constant) or not isinstance(a.value, str) or a.value.startswith("_") or a.value in ATRIBUTOS_NO or a.value in OPS_NO:
                raise NoSePuede("%s solo se puede usar con un nombre escrito y permitido." % n.func.id)
    return compile(arbol, "<IA>", "exec")


def correr(texto, segundos=20, contexto=None):
    """Corre el código ya revisado (en el hilo principal) y devuelve lo que imprimió."""
    import bmesh
    import bpy
    import math
    import mathutils
    import numpy
    c = revisar(texto)
    fin = time.time() + segundos

    def reloj(cuadro, evento, arg):
        if time.time() > fin:
            raise NoSePuede("Tardó más de %d segundos y se cortó." % segundos)
        return reloj
    sal = io.StringIO()
    antes = sys.gettrace()
    amb = {"__name__": "__ia__", "bpy": bpy, "bmesh": bmesh, "math": math, "mathutils": mathutils, "Vector": mathutils.Vector,
           "Matrix": mathutils.Matrix, "Euler": mathutils.Euler, "Quaternion": mathutils.Quaternion, "np": numpy}
    with contextlib.redirect_stdout(sal):
        sys.settrace(reloj)
        try:
            if contexto:
                with bpy.context.temp_override(**contexto):
                    exec(c, amb)
            else:
                exec(c, amb)
        finally:
            sys.settrace(antes)
    return sal.getvalue()[:3000]
