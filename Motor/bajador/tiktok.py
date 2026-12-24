# -*- coding: utf-8 -*-
"""TikTok: videos sin marca de agua (también el original), fotos y fotos en movimiento.

Sale de bajar_tiktok.py, que ya funcionaba en el iPhone. Los datos se le piden a TikWM, un
servicio gratis que no es de TikTok y que solo recibe el enlace, nada de la cuenta de nadie.
"""

import re
import threading
import time
import urllib.parse

from . import red

API = "https://www.tikwm.com/api/"
ESPERA = 20            # segundos que se espera a que TikWM tenga listo el original
_llave = threading.Lock()
_ultima = [0.0]


def es(enlace):
    return bool(re.search(r"//([a-z0-9-]+\.)*tiktok\.com/", enlace or "", re.I))


def _pedir(camino, datos=None):
    """TikWM acepta una consulta por segundo: se respeta."""
    with _llave:
        falta = 1.1 - (time.time() - _ultima[0])
        if falta > 0:
            time.sleep(falta)
        try:
            return red.pedir(API + camino, datos=datos, tiempo=25)
        finally:
            _ultima[0] = time.time()


def datos(enlace):
    r = _pedir("", {"url": enlace, "hd": "1"})
    if r.get("code") != 0 or not r.get("data"):
        if "limit" in str(r.get("msg")).lower():   # muy seguido: se espera y se repite una vez
            time.sleep(1.3)
            r = _pedir("", {"url": enlace, "hd": "1"})
        if r.get("code") != 0 or not r.get("data"):
            raise red.Falla("TikTok no encontró esa publicación. Puede ser privada o ya no existe.",
                            detalle=str(r.get("msg")))
    return r["data"]


def analizar(enlace):
    x = datos(enlace)
    autor = x.get("author") or {}
    musica = x.get("music_info") or {}
    base = {
        "titulo": x.get("title") or "", "autor": autor.get("nickname") or autor.get("unique_id") or "",
        "usuario": autor.get("unique_id") or "", "miniatura": x.get("origin_cover") or x.get("cover"),
        "duracion": x.get("duration") or 0, "clave_corta": str(x.get("id") or ""),
    }
    sonido = musica.get("play") or x.get("music")
    if sonido:
        base["cancion"] = {"url": sonido, "titulo": musica.get("title") or "",
                           "autor": musica.get("author") or "", "miniatura": musica.get("cover")}
    fotos = x.get("images") or []
    if fotos:
        vivas = list(x.get("live_images") or [])
        vivas += [None] * (len(fotos) - len(vivas))
        base["elementos"] = [{"tipo": "viva" if v else "foto", "url": f, "miniatura": f, "movimiento": v}
                             for f, v in zip(fotos, vivas)]
        red.medir_fotos(base["elementos"])
        return base
    # Un video: la copia liviana en HD, la normal y, aparte, el archivo original del creador.
    copias = []
    for url in dict.fromkeys(u for u in (x.get("hdplay"), x.get("play")) if u):
        copias.append({"url": url})
    for c, m in zip(copias, red.a_la_vez(lambda c: red.sondear(c["url"]), copias)):
        if isinstance(m, dict):
            c.update(m)
    copias = [c for c in copias if c.get("video") or c.get("peso")]
    if not copias:
        raise red.Falla("TikTok no entregó el video. Prueba otra vez en un momento.")
    vistas, unicas = set(), []
    for c in copias:
        k = (min(c["ancho"], c["alto"]), c["peso"])
        if k not in vistas:
            vistas.add(k)
            unicas.append(c)
    base["copias"] = unicas
    base["enlace_original"] = enlace
    return base


def original(enlace, cancelado=lambda: False):
    """El archivo que subió el creador. A veces TikWM responde al toque y a veces hay que esperar."""
    limite = time.time() + ESPERA
    r = _pedir("video/task/submit", {"url": enlace, "web": "1"})
    d = r.get("data") or {}
    tarea = d.get("task_id")
    if not tarea:
        raise red.Falla("No encontré el original de este video.", detalle=str(r.get("msg")))
    while True:
        detalle = d.get("detail") or {}
        if detalle.get("play_url"):
            break
        if cancelado():
            raise red.Cancelado()
        if d.get("status") == 3 or time.time() > limite:
            raise red.Falla("El original de este video no está disponible.")
        try:
            d = _pedir("video/task/result?task_id=" + urllib.parse.quote(tarea)).get("data") or {}
        except (OSError, ValueError):
            d = {}
    if not str(detalle["play_url"]).startswith("https://"):
        raise red.Falla("El original de este video no está disponible.")
    return {"url": detalle["play_url"], "peso": int(detalle.get("size") or 0)}
