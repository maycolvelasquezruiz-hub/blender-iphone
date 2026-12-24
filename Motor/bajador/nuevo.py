# -*- coding: utf-8 -*-
"""Pone al día las piezas que leen las páginas, sin volver a instalar la app.

Bajan de PyPI, el repositorio oficial de Python, y se comprueba su huella (sha256).
Si la versión nueva no carga, la app vuelve sola a la que trae.
"""

import hashlib
import json
import os
import sys

from . import red

PIEZAS = ("yt-dlp", "yt-dlp-ejs", "gallery-dl")
LISTA = "piezas.json"


def _num(v):
    return tuple(int(x) for x in str(v).replace("-", ".").split(".") if x.isdigit())


def activar(carpeta):
    """Se llama antes de cargar nada: pone primero las piezas nuevas que ya se probaron."""
    lista = os.path.join(carpeta, LISTA)
    try:
        with open(lista, encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        return []
    if d.get("probando"):   # la última vez no llegó a cargar: se descartan
        os.remove(lista)
        return []
    puestas = []
    for n, x in d.get("piezas", {}).items():
        ruta = os.path.join(carpeta, x["archivo"])
        if os.path.exists(ruta):
            sys.path.insert(0, ruta)
            puestas.append("%s %s" % (n, x["version"]))
    if puestas:
        d["probando"] = True
        _guardar(lista, d)
    return puestas


def confirmar(carpeta):
    """Las piezas nuevas cargaron bien."""
    lista = os.path.join(carpeta, LISTA)
    try:
        with open(lista, encoding="utf-8") as f:
            d = json.load(f)
        if d.pop("probando", None):
            _guardar(lista, d)
    except (OSError, ValueError):
        pass


def _guardar(ruta, d):
    with open(ruta + ".nuevo", "w", encoding="utf-8") as f:
        json.dump(d, f)
    os.replace(ruta + ".nuevo", ruta)


def _instalada(nombre):
    import importlib.metadata as m
    try:
        return m.version(nombre)
    except m.PackageNotFoundError:
        return "0"


def actualizar(p):
    carpeta = p["carpeta"]
    os.makedirs(carpeta, exist_ok=True)
    lista = os.path.join(carpeta, LISTA)
    try:
        with open(lista, encoding="utf-8") as f:
            d = json.load(f)
    except (OSError, ValueError):
        d = {}
    piezas, cambios = d.get("piezas", {}), []
    ejs = None
    for n in PIEZAS:
        camino = n if n != "yt-dlp-ejs" or not ejs else "%s/%s" % (n, ejs)
        j = red.pedir("https://pypi.org/pypi/%s/json" % camino)
        v = j["info"]["version"]
        if n == "yt-dlp":   # la pieza de YouTube tiene que ser la que esta versión pide
            import re
            m = re.search(r"yt-dlp-ejs==([0-9.]+)", " ".join(j["info"].get("requires_dist") or []))
            ejs = m.group(1) if m else None
        actual = (piezas.get(n) or {}).get("version") or _instalada(n)
        if _num(v) <= _num(actual) and not (n == "yt-dlp-ejs" and ejs and v != actual):
            continue
        a = next((u for u in j["urls"] if u["filename"].endswith("-none-any.whl")), None)
        if not a or not a["url"].startswith("https://files.pythonhosted.org/"):
            continue
        with red.abrir(a["url"], tiempo=60) as r:
            b = r.read()
        if hashlib.sha256(b).hexdigest() != a["digests"]["sha256"]:
            raise red.Falla("La actualización llegó dañada. No se cambió nada.")
        with open(os.path.join(carpeta, a["filename"]), "wb") as f:
            f.write(b)
        piezas[n] = {"version": v, "archivo": a["filename"]}
        cambios.append({"pieza": n, "antes": actual, "ahora": v})
    if cambios:
        usados = {x["archivo"] for x in piezas.values()}
        for viejo in os.listdir(carpeta):
            if viejo.endswith(".whl") and viejo not in usados:
                os.remove(os.path.join(carpeta, viejo))
        _guardar(lista, {"piezas": piezas})
    return {"cambios": cambios}
