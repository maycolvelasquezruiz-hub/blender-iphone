# -*- coding: utf-8 -*-
"""De qué página es un enlace. El nombre es también el del álbum en Fotos."""

import re
import urllib.parse

SITIOS = (   # nombre, dominio de la sesión, cómo son sus enlaces
    ("TikTok", "tiktok.com", r"(^|\.)tiktok\.com$"),
    ("Facebook", "facebook.com", r"(^|\.)(facebook\.com|fb\.watch|fb\.com|fb\.me)$"),
    ("Instagram", "instagram.com", r"(^|\.)(instagram\.com|instagr\.am)$"),
    ("YouTube", "youtube.com", r"(^|\.)(youtube\.com|youtu\.be|youtube-nocookie\.com)$"),
    ("X", "x.com", r"(^|\.)(x\.com|twitter\.com)$"),
    ("Threads", "threads.com", r"(^|\.)threads\.(net|com)$"),
    ("Pinterest", "pinterest.com", r"(^|\.)(pinterest\.[a-z.]+|pin\.it)$"),
    ("Reddit", "reddit.com", r"(^|\.)(reddit\.com|redd\.it)$"),
    ("SoundCloud", "soundcloud.com", r"(^|\.)soundcloud\.com$"),
    ("Vimeo", "vimeo.com", r"(^|\.)vimeo\.com$"),
    ("Dailymotion", "dailymotion.com", r"(^|\.)(dailymotion\.com|dai\.ly)$"),
    ("Twitch", "twitch.tv", r"(^|\.)twitch\.tv$"),
    ("Tumblr", "tumblr.com", r"(^|\.)tumblr\.com$"),
)


def host(enlace):
    try:
        return (urllib.parse.urlsplit(enlace).hostname or "").lower()
    except ValueError:
        return ""


def de(enlace):
    """(nombre, dominio)"""
    h = host(enlace)
    for nombre, dominio, patron in SITIOS:
        if re.search(patron, h):
            return nombre, dominio
    partes = [p for p in h.split(".") if p not in ("www", "m", "mobile")]
    base = partes[-2] if len(partes) >= 2 else (partes[0] if partes else "Otros")
    return base.capitalize(), ".".join(partes[-2:])


def buscar_enlace(texto):
    """El primer enlace que haya en un texto cualquiera."""
    texto = (texto or "").strip()
    m = re.search(r"https?://[^\s\"'<>\\]+", texto)
    if m:
        return m.group(0).rstrip(".,;:!?)]}»”")
    m = re.match(r"(?:www\.|m\.|vt\.|vm\.)?[a-z0-9-]+(?:\.[a-z0-9-]+)*\.[a-z]{2,}/\S+$", texto, re.I)
    return "https://" + m.group(0) if m else None
