# -*- coding: utf-8 -*-
"""Instagram: fotos, carruseles, reels y, con la sesión de la persona, historias y lo privado que sigue."""

import html
import json
import re
import urllib.error

from . import red

LETRAS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_"
CODIGO = re.compile(r"instagram\.com/(?:[A-Za-z0-9_.]+/)?(?:p|reel|reels|tv)/([A-Za-z0-9_-]+)")
APP = {"X-IG-App-ID": "936619743392459", "X-ASBD-ID": "129477", "X-Requested-With": "XMLHttpRequest",
       "Accept": "*/*", "User-Agent": red.CHROME}


def codigo(enlace):
    m = CODIGO.search(enlace or "")
    return m.group(1) if m else None


def numero(cod):
    n = 0
    for letra in cod[:11]:
        n = n * 64 + LETRAS.index(letra)
    return n


def incrustado(cod):
    """La vista para incrustar en otras páginas: no pide cuenta."""
    _, t = red.leer("https://www.instagram.com/p/%s/embed/captioned/" % cod,
                    {"User-Agent": red.IPHONE, "Accept-Language": "en-US,en;q=0.9"})
    m = re.search(r'"contextJSON":"((?:[^"\\]|\\.)*)"', t)
    if m:
        j = json.loads(json.loads('"%s"' % m.group(1)))
        medio = ((j or {}).get("gql_data") or {}).get("shortcode_media")
        if medio:
            return _de_gql(medio)
    foto = re.search(r'<img[^>]*class="EmbeddedMediaImage"[^>]*>', t)
    if not foto:
        return None
    mejor = (0, None)
    juego = re.search(r'srcset="([^"]+)"', foto.group(0))
    for parte in html.unescape(juego.group(1)).split(",") if juego else []:
        url, _, ancho = parte.strip().rpartition(" ")
        if url and ancho[:-1].isdigit():
            mejor = max(mejor, (int(ancho[:-1]), url))
    if not mejor[1]:
        fuente = re.search(r'src="([^"]+)"', foto.group(0))
        mejor = (0, html.unescape(fuente.group(1)) if fuente else None)
    if not mejor[1]:
        return None
    autor = re.search(r'class="UsernameText"[^>]*>([^<]+)<', t)
    pie = re.search(r'class="Caption"[^>]*>(.*?)<div class="CaptionComments"', t, re.S)
    pie = re.sub(r"<[^>]+>", " ", pie.group(1)) if pie else ""
    autor = html.unescape(autor.group(1)).strip() if autor else ""
    titulo = re.sub(r"\s+", " ", html.unescape(pie)).strip()
    if autor and titulo.startswith(autor):
        titulo = titulo[len(autor):].strip()
    # Si es un carrusel o un video, aquí solo viene la portada: `dudoso` hace probar otro camino antes.
    clase = re.search(r'data-media-type="([^"]+)"', t)
    return {"titulo": titulo, "autor": autor, "usuario": autor, "miniatura": mejor[1],
            "dudoso": not clase or clase.group(1) != "GraphImage",
            "elementos": [{"tipo": "foto", "url": mejor[1], "miniatura": mejor[1], "ancho": mejor[0]}]}


def _de_gql(m):
    pie = ((m.get("edge_media_to_caption") or {}).get("edges") or [{}])[0].get("node", {}).get("text", "")
    dueno = m.get("owner") or {}
    hijos = [e["node"] for e in ((m.get("edge_sidecar_to_children") or {}).get("edges") or [])] or [m]
    elementos = []
    for h in hijos:
        tam = h.get("dimensions") or {}
        e = {"tipo": "video" if h.get("is_video") else "foto", "miniatura": h.get("display_url"),
             "ancho": tam.get("width") or 0, "alto": tam.get("height") or 0}
        if e["tipo"] == "video":
            if not h.get("video_url"):
                return None
            e["url"], e["duracion"] = h["video_url"], h.get("video_duration") or 0
        else:
            copias = [(r.get("config_width") or 0, r.get("src")) for r in h.get("display_resources") or []]
            e["url"] = max(copias)[1] if copias else h.get("display_url")
        elementos.append(e)
    return {"titulo": pie, "autor": dueno.get("full_name") or dueno.get("username") or "",
            "usuario": dueno.get("username") or "", "miniatura": m.get("display_url"), "elementos": elementos,
            "duracion": m.get("video_duration") or 0}


def _de_api(it):
    elementos = []
    for h in it.get("carousel_media") or [it]:
        fotos = (h.get("image_versions2") or {}).get("candidates") or []
        videos = h.get("video_versions") or []
        foto = max(fotos, key=lambda c: (c.get("width") or 0) * (c.get("height") or 0), default={})
        e = {"miniatura": foto.get("url"), "ancho": h.get("original_width") or foto.get("width") or 0,
             "alto": h.get("original_height") or foto.get("height") or 0}
        if videos:
            v = max(videos, key=lambda c: (c.get("width") or 0) * (c.get("height") or 0))
            e.update(tipo="video", url=v.get("url"), ancho=v.get("width") or e["ancho"],
                     alto=v.get("height") or e["alto"], duracion=h.get("video_duration") or 0)
        else:
            e.update(tipo="foto", url=foto.get("url"), ancho=foto.get("width") or e["ancho"],
                     alto=foto.get("height") or e["alto"])
        if e.get("url"):
            elementos.append(e)
    dueno = it.get("user") or {}
    return {"titulo": ((it.get("caption") or {}).get("text")) or "", "elementos": elementos,
            "autor": dueno.get("full_name") or dueno.get("username") or "", "usuario": dueno.get("username") or "",
            "miniatura": elementos[0]["miniatura"] if elementos else None, "duracion": it.get("video_duration") or 0}


def con_sesion(enlace, cookies):
    """Con la cuenta que la persona inició en el navegador de la app."""
    galletas = red.frasco(cookies)
    ficha = next((c.value for c in galletas if c.name == "csrftoken"), "")
    if not any(c.name == "sessionid" and c.value for c in galletas):
        return None
    cab = dict(APP, **{"X-CSRFToken": ficha, "Referer": "https://www.instagram.com/"})
    try:
        cod = codigo(enlace)
        if cod:
            r = red.pedir("https://www.instagram.com/api/v1/media/%d/info/" % numero(cod), cab, cookies=galletas)
            return _de_api(r["items"][0]) if r.get("items") else None
        m = re.search(r"instagram\.com/stories/(?!highlights)([A-Za-z0-9_.]+)(?:/(\d+))?", enlace)
        d = re.search(r"instagram\.com/stories/highlights/(\d+)", enlace)
        if d:
            quien = "highlight:" + d.group(1)
        elif m:
            u = red.pedir("https://www.instagram.com/api/v1/users/web_profile_info/?username=" + m.group(1),
                          cab, cookies=galletas)
            quien = str(u["data"]["user"]["id"])
        else:
            return None
        r = red.pedir("https://www.instagram.com/api/v1/feed/reels_media/?reel_ids=" + quien, cab, cookies=galletas)
        carrete = (r.get("reels") or {}).get(quien) or {}
        cosas = carrete.get("items") or []
        if m and m.group(2):
            cosas = [i for i in cosas if str(i.get("pk")) == m.group(2)] or cosas
        if not cosas:
            raise red.Falla("Esa historia ya no está. Las historias duran 24 horas.")
        todo = _de_api({"carousel_media": cosas, "user": carrete.get("user")})
        todo["titulo"] = "Historias de " + (todo["usuario"] or "Instagram")
        return todo
    except urllib.error.HTTPError as e:
        if e.code in (400, 401, 403, 404, 429):
            return None
        raise


def analizar(enlace, cookies=None):
    """Devuelve los datos, o None si hay que probar con otro camino."""
    cod = codigo(enlace)
    primero = None
    if cod:
        try:
            primero = incrustado(cod)
        except red.Falla:
            raise
        except Exception as e:  # noqa: BLE001
            if red.sin_internet(e):
                raise
        if primero and not primero.pop("dudoso", False):
            return primero
    if cookies:
        r = con_sesion(enlace, cookies)
        if r and r["elementos"]:
            return r
    return None
