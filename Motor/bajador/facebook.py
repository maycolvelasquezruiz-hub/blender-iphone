# -*- coding: utf-8 -*-
"""Facebook: enlaces de Compartir y fotos de publicaciones públicas. Los videos los lee yt-dlp."""

import json
import re

from . import red


def resolver(enlace):
    """Los enlaces de Compartir llevan a la publicación; los reels, directo a la página del video."""
    if re.search(r"(facebook\.com/share/|fb\.watch/|fb\.me/)", enlace):
        final = red.destino_final(enlace)
        if final and "login" not in final:
            enlace = final
    m = re.search(r"facebook\.com/(?:reel|reels)/(\d+)", enlace)
    if m:
        enlace = "https://m.facebook.com/watch/?v=%s&_rdr" % m.group(1)
    return enlace


def parece_video(enlace):
    return bool(re.search(r"facebook\.com/(?:watch|reel|[^/?]+/videos/|video\.php|share/[vr]/)", enlace))


def _recorrer(o, camino=()):
    if isinstance(o, dict):
        yield camino, o
        for k, v in o.items():
            yield from _recorrer(v, camino + (k,))
    elif isinstance(o, list):
        for v in o:
            yield from _recorrer(v, camino)


OTRAS = {"recent_posts", "comments", "related_discussions_stories", "profile_logged_out_permalink_secondary_column_cards",
         "attached_story_feedback", "suggested", "top_level_comments", "ufi"}


def fotos(enlace, cookies=None, navegador=red.IPAD):
    """Las fotos de la publicación, sin las de comentarios ni las de otras publicaciones."""
    galletas = red.frasco(cookies) if cookies else None
    final, t = red.leer(enlace, dict(red.COMO_NAVEGADOR, **{"User-Agent": navegador}), cookies=galletas)
    if "/login" in final:
        raise red.Falla("Facebook pide iniciar sesión para ver esta publicación.", sesion="facebook.com")
    halladas, videos, cuantas, texto, autor = {}, 0, 0, "", ""
    for b in re.findall(r'<script type="application/json"[^>]*>(.*?)</script>', t, re.S):
        if '"Photo"' not in b and '"Video"' not in b and '"message"' not in b:
            continue
        try:
            j = json.loads(b)
        except ValueError:
            continue
        for camino, o in _recorrer(j):
            if OTRAS.intersection(camino):
                continue
            if not texto and isinstance(o.get("message"), dict) and isinstance(o["message"].get("text"), str):
                texto = o["message"]["text"]
            if not autor and isinstance(o.get("actors"), list) and o["actors"] and isinstance(o["actors"][0], dict):
                autor = o["actors"][0].get("name") or ""
            if isinstance(o.get("all_subattachments"), dict):
                cuantas = max(cuantas, o["all_subattachments"].get("count") or 0)
            if "attachments" not in camino and "currMedia" not in camino and "media" not in camino:
                continue
            if o.get("__typename") == "Video":
                videos += 1
            if o.get("__typename") != "Photo" or not o.get("id"):
                continue
            for k in ("viewer_image", "full_image", "photo_image", "image"):
                im = o.get(k)
                if isinstance(im, dict) and im.get("uri") and (im.get("width") or 0) >= 200:
                    lado = im["width"] * (im.get("height") or 1)
                    if lado > halladas.get(o["id"], {}).get("_lado", 0):
                        halladas[o["id"]] = {"tipo": "foto", "url": im["uri"], "miniatura": im["uri"],
                                             "ancho": im["width"], "alto": im.get("height") or 0, "_lado": lado}
    elementos = list(halladas.values())
    for e in elementos:
        e.pop("_lado", None)
    aviso = ""
    if cuantas > len(elementos) > 0:
        aviso = "La publicación tiene %d fotos. Sin iniciar sesión, Facebook solo muestra %d." % (cuantas, len(elementos))
    return {"titulo": texto, "autor": autor, "elementos": elementos, "aviso": aviso, "_videos": videos,
            "miniatura": elementos[0]["url"] if elementos else None}
