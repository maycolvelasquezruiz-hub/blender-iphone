# -*- coding: utf-8 -*-
"""Fotos de X, Pinterest, Reddit, Tumblr y muchas más con gallery-dl, de código abierto."""

import logging
import os
import threading
import urllib.parse

from . import red

_llave = threading.Lock()
_listo = [False]


def _preparar():
    with _llave:
        if not _listo[0]:
            from gallery_dl import config, extractor
            logging.getLogger("gallery-dl").setLevel(logging.CRITICAL)
            for k, v in (("timeout", 20), ("retries", 1), ("sleep-request", 0), ("sleep-429", 1), ("sleep-retries", 1),
                         ("cookies-update", False)):
                config.set(("extractor",), k, v)
            config.set(("cache",), "file", None)
            list(extractor.extractors())   # se cargan de una vez: no aguanta dos a la vez
            _listo[0] = True


def conoce(enlace):
    _preparar()
    from gallery_dl import extractor
    e = extractor.find(enlace)
    return e is not None and e.category not in ("generic", "directlink", "recursive", "ytdl")


def analizar(enlace, cookies=None, tope=60):
    """Lista de elementos; [] si no hay nada."""
    _preparar()
    from gallery_dl import config, exception, job

    class Mirar(job.Job):
        def __init__(self, url):
            super().__init__(url)
            self.halladas, self.datos = [], {}

        def handle_directory(self, kw):
            self.datos = self.datos or dict(kw)

        def handle_url(self, url, kw):
            self.halladas.append((url, dict(kw)))
            if len(self.halladas) >= tope:
                raise exception.StopExtraction()

        def handle_queue(self, url, kw):
            pass

    if cookies:
        categoria = "facebook" if "facebook" in enlace else "instagram" if "instagram" in enlace else None
        config.set(("extractor", categoria) if categoria else ("extractor",), "cookies", cookies)
    m = Mirar(enlace)
    codigo = m.run()
    if not m.halladas:
        if codigo & 16:
            raise red.Falla("Esta página pide iniciar sesión para ver esto.", sesion="")
        return [], {}
    elementos = []
    for url, kw in m.halladas:
        if url.startswith(("ytdl:", "text:")):
            continue
        ext = (kw.get("extension") or os.path.splitext(urllib.parse.urlsplit(url).path)[1][1:]).lower()
        tipo = "video" if ext in ("mp4", "mov", "webm", "m4v", "m3u8") else "foto"
        elementos.append({"tipo": tipo, "url": url, "ancho": kw.get("width") or 0, "alto": kw.get("height") or 0,
                          "miniatura": url if tipo == "foto" else kw.get("preview") or kw.get("thumbnail"),
                          "cabeceras": kw.get("_http_headers") or {}, "duracion": kw.get("duration") or 0})
    d = m.datos
    autor = d.get("author") or d.get("user") or d.get("username") or d.get("uploader") or ""
    if isinstance(autor, dict):
        autor = autor.get("nick") or autor.get("name") or autor.get("username") or ""
    texto = d.get("content") or d.get("title") or d.get("description") or d.get("caption") or ""
    return elementos, {"titulo": texto if isinstance(texto, str) else "", "autor": autor if isinstance(autor, str) else ""}
